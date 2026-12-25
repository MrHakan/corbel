import Foundation
import IOKit.ps
import IOKit.pwr_mgt
import Observation
import SwiftUI

@MainActor @Observable
final class PowerService {
    struct State: Equatable {
        var percent: Int
        var isPluggedIn: Bool
        var isCharging: Bool
    }

    private(set) var state: State? { didSet { if state != oldValue { onState(state) } } }
    @ObservationIgnored var onState: (State?) -> Void = { _ in }
    @ObservationIgnored var onChange: (Notice) -> Void = { _ in }
    @ObservationIgnored private var source: CFRunLoopSource?

    func start() {
        guard source == nil else { return }
        state = Self.read()
        source = IOPSNotificationCreateRunLoopSource({ info in
            guard let info else { return }
            let me = Unmanaged<PowerService>.fromOpaque(info).takeUnretainedValue()
            MainActor.assumeIsolated { me.update() }
        }, Unmanaged.passUnretained(self).toOpaque()).takeRetainedValue()
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
    }

    private func update() {
        let old = state
        let new = Self.read()
        guard new != old else { return }
        state = new
        guard let old, let new else { return }
        if new.isPluggedIn != old.isPluggedIn {
            onChange(new.isPluggedIn
                ? Notice(symbol: "bolt.fill", tint: .green, title: "Power connected", detail: "\(new.percent)%")
                : Notice(symbol: Self.symbol(new), title: "On battery", detail: "\(new.percent)%"))
        } else if !new.isPluggedIn, let mark = [20, 10, 5].first(where: { old.percent > $0 && new.percent <= $0 }) {
            onChange(Notice(symbol: "battery.25percent", tint: mark == 20 ? .orange : .red, title: "Battery low",
                            detail: "\(new.percent)% left"))
        }
    }

    static func symbol(_ state: State) -> String {
        if state.isPluggedIn { return "battery.100percent.bolt" }
        return switch state.percent {
        case ..<13: "battery.0percent"
        case ..<38: "battery.25percent"
        case ..<63: "battery.50percent"
        case ..<88: "battery.75percent"
        default: "battery.100percent"
        }
    }

    private static func read() -> State? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for item in list {
            guard let info = IOPSGetPowerSourceDescription(blob, item)?.takeUnretainedValue() as? [String: Any],
                  info[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let now = info[kIOPSCurrentCapacityKey] as? Int, let full = info[kIOPSMaxCapacityKey] as? Int, full > 0 else { continue }
            return State(percent: now * 100 / full, isPluggedIn: info[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue,
                         isCharging: info[kIOPSIsChargingKey] as? Bool ?? false)
        }
        return nil
    }

    func preview(_ state: State) { self.state = state }
}

/// Keeps the display and the Mac awake with a regular power assertion, visible in `pmset -g assertions`.
@MainActor @Observable
final class KeepAwake {
    private(set) var isOn = false
    private(set) var until: Date?
    @ObservationIgnored private var assertion = IOPMAssertionID(0)
    @ObservationIgnored private var end: DispatchWorkItem?

    func toggle() { isOn ? stop() : start() }

    func start(minutes: Double? = nil) {
        stop()
        guard IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                          "Corbel: Keep Awake" as CFString, &assertion) == kIOReturnSuccess else { return }
        isOn = true
        guard let minutes else { return }
        until = Date().addingTimeInterval(minutes * 60)
        let work = DispatchWorkItem { [weak self] in self?.stop() }
        end = work
        DispatchQueue.main.asyncAfter(wallDeadline: .now() + minutes * 60, execute: work)
    }

    func stop() {
        end?.cancel()
        until = nil
        guard isOn else { return }
        IOPMAssertionRelease(assertion)
        isOn = false
    }
}
