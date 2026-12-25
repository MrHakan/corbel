import AppKit
import CorbelCore
import IOKit
import Observation

/// Keeps the battery young: holds charging back while the battery is hot, and sets the charge limit macOS has itself.
@MainActor @Observable
final class BatteryCare {
    /// °C
    private(set) var temperature: Double?
    private(set) var health: Int?
    private(set) var cycles: Int?
    /// Where macOS stops charging, and the choices it offers. Empty where macOS has no such limit.
    private(set) var chargeLimit: Int?
    private(set) var chargeLimits: [Int] = []
    private(set) var isPaused = false
    /// Wanted to pause, but it is still charging.
    private(set) var isIgnored = false

    /// Pausing takes a helper that runs as root, see `ChargePauser`.
    private(set) var canPause = ChargePauser.isInstalled
    private(set) var offersPause = ChargePauser.isSupported
    private(set) var isInstalling = false

    /// This hot is worth a word even when nothing is charging.
    static let hot = 42.0

    @ObservationIgnored var onPause: (_ temperature: Double) -> Void = { _ in }
    @ObservationIgnored var onHot: (_ temperature: Double) -> Void = { _ in }
    @ObservationIgnored private var guardian = HeatGuard()
    @ObservationIgnored private var limit: Double?
    @ObservationIgnored private var power: PowerService.State?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var held: (held: Int, limit: Int)?
    @ObservationIgnored private var isAsking = false
    @ObservationIgnored private var pausedAt = Date.distantPast
    @ObservationIgnored private var toldHot = false
    @ObservationIgnored private var isAsleep = false
    @ObservationIgnored private var isPreview = false
    @ObservationIgnored private var sleep: [NSObjectProtocol] = []
    @ObservationIgnored private lazy var thermometer = BatteryThermometer()
    @ObservationIgnored private let pauser: ChargePausing
    @ObservationIgnored private let reading: (() -> Double?)?

    init(pauser: ChargePausing? = nil, reading: (() -> Double?)? = nil) {
        (self.pauser, self.reading) = (pauser ?? ChargePauser(), reading)
    }

    // MARK: Heat

    /// `limit` in °C, nil to leave charging alone.
    func start(limit: Double?) {
        guard !isPreview else { return }
        self.limit = limit
        if limit != nil, sleep.isEmpty {
            // Asleep nobody would let charging go on again, and a sleeping Mac cools down by itself.
            let center = NSWorkspace.shared.notificationCenter
            sleep = [center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.isAsleep = true; self?.check() }
            }, center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.isAsleep = false; self?.check() }
            }]
        }
        check()
    }

    func stop() {
        limit = nil
        sleep.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        (sleep, isAsleep) = ([], false)
        check()
    }

    func powerChanged(_ state: PowerService.State?) {
        power = state
        check()
    }

    func readTemperature() { if !isPreview { temperature = reading?() ?? thermometer.read() } }

    private func check() {
        guard let limit, let power, power.isPluggedIn, !isAsleep else {
            timer?.invalidate()
            timer = nil
            toldHot = false
            return resume()
        }
        if timer == nil {
            let timer = Timer(timeInterval: 20, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.check() } }
            timer.tolerance = 5
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
        readTemperature()
        guardian.update(temperature: temperature, limit: limit, percent: power.percent, isPluggedIn: true, isCharging: power.isCharging)
        guardian.isPaused ? pause() : resume()
        // macOS takes a moment to stop, and up to a minute more to say so.
        if isPaused { isIgnored = power.isCharging && Date().timeIntervalSince(pausedAt) > 180 }
        guard let temperature else { return }
        if temperature < Self.hot - HeatGuard.margin { toldHot = false }
        if temperature >= Self.hot, !toldHot {
            toldHot = true
            onHot(temperature)
        }
    }

    private func pause() {
        guard !isPaused, !isAsking else { return }
        isAsking = true
        Task { [self] in
            let result = await pauser.hold { [weak self] in
                self?.resume()
                self?.check()
            }
            isAsking = false
            // It may have cooled down or been unplugged while the helper was starting.
            guard guardian.isPaused else { return pauser.letGo() }
            guard let result else {
                // Tried again with the next reading.
                guardian.reset()
                return isIgnored = true
            }
            (held, isPaused, isIgnored, pausedAt) = (result, true, false, Date())
            if chargeLimit != nil { chargeLimit = result.limit }
            if let temperature { onPause(temperature) }
        }
    }

    private func resume() {
        guardian.reset()
        isIgnored = false
        if isPaused || isAsking { pauser.letGo() }
        (held, isPaused) = (nil, false)
    }

    func installHelper() async -> Bool {
        guard !isInstalling else { return false }
        isInstalling = true
        canPause = await ChargePauser.install()
        isInstalling = false
        return canPause
    }

    func removeHelper() async {
        resume()
        _ = await ChargePauser.uninstall()
        canPause = ChargePauser.isInstalled
    }

    // MARK: Charge limit and health

    /// For the settings: both take a moment, so nothing asks for them before someone looks.
    func loadDetails() async {
        guard !isPreview else { return }
        async let limit = try? blocking { ChargeLimiter.shared.read() }
        async let report = try? blocking { try Self.report() }
        apply(await limit)
        if let report = await report { (health, cycles) = report }
    }

    func setChargeLimit(_ percent: Int) {
        chargeLimit = percent
        guard !isPreview else { return }
        // Whatever macOS made of it is what the settings show.
        Task {
            let state = try? await blocking { ChargeLimiter.shared.set(percent) }
            // The new limit replaced the pause, so ask for another one.
            if isPaused { resume() }
            apply(state)
            check()
        }
    }

    private func apply(_ state: ChargeLimiter.State?) {
        // During a pause macOS reports where charging stays, not the limit someone picked.
        chargeLimit = held.flatMap { $0.held == state?.limit ? $0.limit : nil } ?? state?.limit
        chargeLimits = state?.choices ?? []
    }

    private nonisolated static func report() throws -> (health: Int?, cycles: Int?) {
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPPowerDataType", "-json"]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return BatteryReport.parse(data)
    }

    func preview(temperature: Double, health: Int, cycles: Int, chargeLimit: Int, isPaused: Bool = false) {
        (self.temperature, self.health, self.cycles, self.isPaused) = (temperature, health, cycles, isPaused)
        (self.chargeLimit, isPreview, chargeLimits) = (chargeLimit, true, [80, 85, 90, 95, 100])
        (offersPause, canPause) = (true, true)
    }
}

// MARK: Temperature

@_silgen_name("IOHIDEventSystemClientCreate") private func hidCreate(_ allocator: CFAllocator?) -> Unmanaged<CFTypeRef>?
@_silgen_name("IOHIDEventSystemClientSetMatching") private func hidMatch(_ client: CFTypeRef, _ matching: CFDictionary) -> Int32
@_silgen_name("IOHIDEventSystemClientCopyServices") private func hidServices(_ client: CFTypeRef) -> Unmanaged<CFArray>?
@_silgen_name("IOHIDServiceClientCopyProperty") private func hidProperty(_ service: CFTypeRef, _ key: CFString) -> Unmanaged<CFTypeRef>?
@_silgen_name("IOHIDServiceClientCopyEvent") private func hidEvent(_ service: CFTypeRef, _ type: Int64, _ options: Int32, _ time: Int64) -> Unmanaged<CFTypeRef>?
@_silgen_name("IOHIDEventGetFloatValue") private func hidFloat(_ event: CFTypeRef, _ field: Int32) -> Double

/// The sensors inside the battery. No permission needed, about a millisecond per reading.
@MainActor
private final class BatteryThermometer {
    private static let temperatureEvent: Int64 = 15
    private let client: CFTypeRef?
    private let sensors: [CFTypeRef]

    init() {
        client = hidCreate(nil)?.takeRetainedValue()
        guard let client else { sensors = []; return }
        _ = hidMatch(client, ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5] as CFDictionary)
        sensors = (hidServices(client)?.takeRetainedValue() as? [CFTypeRef] ?? []).filter {
            (hidProperty($0, "Product" as CFString)?.takeRetainedValue() as? String)?.localizedCaseInsensitiveContains("battery") == true
        }
    }

    /// The warmest sensor in °C. Older Macs only have the battery's own value.
    func read() -> Double? {
        let values = sensors.compactMap { hidEvent($0, Self.temperatureEvent, 0, 0)?.takeRetainedValue() }
            .map { hidFloat($0, Int32(Self.temperatureEvent << 16)) }
        return (values + [registry()].compactMap { $0 }).filter { (1..<90).contains($0) }.max()
    }

    private func registry() -> Double? {
        let battery = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard battery != 0 else { return nil }
        defer { IOObjectRelease(battery) }
        let value = IORegistryEntryCreateCFProperty(battery, "Temperature" as CFString, nil, 0)?.takeRetainedValue() as? Int
        return value.map { Double($0) / 100 }
    }
}
