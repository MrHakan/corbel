import AppKit
import CorbelCore
import IOKit.pwr_mgt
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
    /// Asked macOS to pause a while ago, and it is still charging.
    private(set) var isIgnored = false

    /// This hot is worth a word even when nothing is charging.
    static let hot = 42.0

    @ObservationIgnored var onPause: (_ temperature: Double) -> Void = { _ in }
    @ObservationIgnored var onHot: (_ temperature: Double) -> Void = { _ in }
    @ObservationIgnored private var guardian = HeatGuard()
    @ObservationIgnored private var limit: Double?
    @ObservationIgnored private var power: PowerService.State?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var assertion: IOPMAssertionID?
    @ObservationIgnored private var pausedAt = Date.distantPast
    @ObservationIgnored private var toldHot = false
    @ObservationIgnored private var isAsleep = false
    @ObservationIgnored private var isPreview = false
    @ObservationIgnored private var sleep: [NSObjectProtocol] = []
    @ObservationIgnored private lazy var thermometer = BatteryThermometer()

    // MARK: Heat

    /// `limit` in °C, nil to leave charging alone.
    func start(limit: Double?) {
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

    func readTemperature() { if !isPreview { temperature = thermometer.read() } }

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
        // macOS takes a moment to stop and to say so.
        isIgnored = isPaused && power.isCharging && Date().timeIntervalSince(pausedAt) > 90
        guard let temperature else { return }
        if temperature < Self.hot - HeatGuard.margin { toldHot = false }
        if temperature >= Self.hot, !toldHot {
            toldHot = true
            onHot(temperature)
        }
    }

    /// A power assertion, visible in `pmset -g assertions`. macOS drops it by itself should Corbel ever crash.
    private func pause() {
        guard assertion == nil else { return }
        var id = IOPMAssertionID(0)
        guard IOPMAssertionCreateWithName("ChargeInhibit" as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                          "Corbel: battery is hot" as CFString, &id) == kIOReturnSuccess else { return guardian.reset() }
        assertion = id
        pausedAt = Date()
        isPaused = true
        if let temperature { onPause(temperature) }
    }

    private func resume() {
        guardian.reset()
        isIgnored = false
        guard let assertion else { return }
        IOPMAssertionRelease(assertion)
        self.assertion = nil
        isPaused = false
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
        Task { apply(try? await blocking { ChargeLimiter.shared.set(percent) }) }
    }

    private func apply(_ state: ChargeLimiter.State?) { (chargeLimit, chargeLimits) = (state?.limit, state?.choices ?? []) }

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

// MARK: Charge limit

/// The limit from System Settings > Battery. macOS keeps to it by itself, also asleep and without Corbel. There is no public
/// API, so everything is checked before it is called and a macOS without it simply has no choices.
private final class ChargeLimiter: @unchecked Sendable {
    struct State: Sendable { var limit: Int; var choices: [Int] }

    static let shared = ChargeLimiter()

    private typealias Create = @convention(c) (AnyObject, Selector, NSString) -> Unmanaged<AnyObject>?
    private typealias Flag = @convention(c) (AnyObject, Selector) -> Bool
    private typealias Get = @convention(c) (AnyObject, Selector, UnsafeMutablePointer<NSError?>) -> UInt8
    private typealias GetList = @convention(c) (AnyObject, Selector, UnsafeMutablePointer<NSError?>) -> Unmanaged<AnyObject>?
    private typealias Set = @convention(c) (AnyObject, Selector, UInt8, UnsafeMutablePointer<NSError?>) -> Bool

    private let lock = NSLock()
    private let client: AnyObject?

    private init() {
        let needed = ["isMCLSupported", "getMCLLimitWithError:", "availableChargeLimitsWithError:", "setMCLLimit:error:"]
        guard dlopen("/System/Library/PrivateFrameworks/PowerUI.framework/PowerUI", RTLD_LAZY) != nil,
              let type = NSClassFromString("PowerUISmartChargeClient"),
              needed.allSatisfy({ class_getInstanceMethod(type, NSSelectorFromString($0)) != nil }),
              let create = Self.method(type, "initWithClientName:", Create.self),
              let blank = (type as AnyObject).perform(NSSelectorFromString("alloc"))?.takeUnretainedValue() else { client = nil; return }
        client = create(blank, NSSelectorFromString("initWithClientName:"), "Corbel")?.takeUnretainedValue()
    }

    func read() -> State? { lock.withLock { current() } }

    func set(_ percent: Int) -> State? {
        lock.withLock {
            guard let client, let value = UInt8(exactly: percent), let set = Self.method(Swift.type(of: client), "setMCLLimit:error:", Set.self) else { return nil }
            var error: NSError?
            _ = set(client, NSSelectorFromString("setMCLLimit:error:"), value, &error)
            return current()
        }
    }

    private func current() -> State? {
        guard let client else { return nil }
        let type: AnyClass = Swift.type(of: client)
        var error: NSError?
        guard let isSupported = Self.method(type, "isMCLSupported", Flag.self), isSupported(client, NSSelectorFromString("isMCLSupported")),
              let limit = Self.method(type, "getMCLLimitWithError:", Get.self)?(client, NSSelectorFromString("getMCLLimitWithError:"), &error), error == nil,
              let list = Self.method(type, "availableChargeLimitsWithError:", GetList.self)?(client, NSSelectorFromString("availableChargeLimitsWithError:"), &error)?
                .takeUnretainedValue() as? [NSNumber], error == nil, !list.isEmpty else { return nil }
        return State(limit: Int(limit), choices: list.map(\.intValue).sorted())
    }

    private static func method<T>(_ type: AnyClass, _ name: String, _ signature: T.Type) -> T? {
        let selector = NSSelectorFromString(name)
        guard class_getInstanceMethod(type, selector) != nil, let code = class_getMethodImplementation(type, selector) else { return nil }
        return unsafeBitCast(code, to: signature)
    }
}
