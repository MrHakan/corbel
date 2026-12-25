import CorbelCore
import Foundation
import IOKit.ps
import SystemConfiguration
import notify

// Corbel's only part that runs as root: macOS lets nobody else set a charge limit below 80%. launchd starts it when Corbel
// asks for a pause and it quits soon after the last one.

/// The settings of macOS's own charge limit. They belong to root, like the agent that reads them.
final class SystemChargeStore: ChargeStore {
    private let limits = "com.apple.smartcharging.topoffprotection" as CFString
    private let own = ChargeHelper.id as CFString

    func read() -> ChargeTarget? {
        guard sync(limits) else { return nil }
        let state = value("MCLFeatureState", limits), limit = value("mclLimitValue", limits)
        if state == nil, limit == nil { return ChargeTarget(state: 0, limit: 100) }
        guard let state = state as? Int, (0...2).contains(state) else { return nil }
        guard let limit = limit as? Int, (1...100).contains(limit) else { return state == 0 ? ChargeTarget(state: 0, limit: 100) : nil }
        return ChargeTarget(state: state, limit: limit)
    }

    func write(_ target: ChargeTarget) {
        set("MCLFeatureState", target.state, limits)
        set("mclLimitValue", target.limit, limits)
        if sync(limits) { notify_post("com.apple.smartcharging.defaultschanged") }
    }

    func setEnabled(_ isOn: Bool) -> Bool { ChargeLimiter.shared.setEnabled(isOn) }

    var saved: SavedTarget? {
        get {
            _ = sync(own)
            guard let state = value("state", own) as? Int, let limit = value("limit", own) as? Int, let held = value("held", own) as? Int else { return nil }
            return SavedTarget(target: ChargeTarget(state: state, limit: limit), held: held)
        }
        set {
            set("state", newValue?.target.state, own)
            set("limit", newValue?.target.limit, own)
            set("held", newValue?.held, own)
            _ = sync(own)
        }
    }

    private func sync(_ domain: CFString) -> Bool { CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) }
    private func value(_ key: String, _ domain: CFString) -> Any? {
        CFPreferencesCopyValue(key as CFString, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    }
    private func set(_ key: String, _ value: Int?, _ domain: CFString) {
        CFPreferencesSetValue(key as CFString, value.map { $0 as CFNumber }, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    }
}

/// Everything happens on the main queue.
final class Service: NSObject, NSXPCListenerDelegate {
    private let charge = ChargeHold(store: SystemChargeStore())
    private let listener = NSXPCListener(machServiceName: ChargeHelper.id)
    private var clients = 0
    private var holding = Set<ObjectIdentifier>()

    func start() {
        // Left over from a crash or a power cut.
        charge.restore()
        listener.delegate = self
        listener.resume()
        quitWhenIdle()
    }

    func stop() -> Never {
        charge.restore()
        exit(0)
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        // Only whoever sits in front of this Mac.
        var user = uid_t(0)
        guard SCDynamicStoreCopyConsoleUser(nil, &user, nil) != nil, connection.effectiveUserIdentifier == user else { return false }
        let session = Session(service: self), id = ObjectIdentifier(session)
        connection.exportedInterface = NSXPCInterface(with: ChargeHelperProtocol.self)
        connection.exportedObject = session
        connection.invalidationHandler = { [self] in DispatchQueue.main.async { self.left(id) } }
        DispatchQueue.main.async { self.clients += 1 }
        connection.resume()
        return true
    }

    func hold(_ id: ObjectIdentifier) -> (held: Int, limit: Int)? {
        guard let percent = Self.percent(), let result = charge.hold(percent: percent) else { return nil }
        holding.insert(id)
        return result
    }

    func uninstall() -> Bool {
        charge.restore()
        let files = FileManager.default
        for path in [ChargeHelper.job, ChargeHelper.tool] { try? files.removeItem(atPath: path) }
        // Ends this process as well.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            _ = try? Process.run(URL(fileURLWithPath: "/bin/launchctl"), arguments: ["bootout", "system/\(ChargeHelper.id)"])
        }
        return !files.fileExists(atPath: ChargeHelper.job) && !files.fileExists(atPath: ChargeHelper.tool)
    }

    private func left(_ id: ObjectIdentifier) {
        clients -= 1
        if holding.remove(id) != nil, holding.isEmpty { charge.restore() }
        quitWhenIdle()
    }

    private func quitWhenIdle() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { if self.clients == 0 { self.stop() } }
    }

    private static func percent() -> Int? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        return list.lazy.compactMap { IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any] }
            .first { $0[kIOPSTypeKey] as? String == kIOPSInternalBatteryType }?[kIOPSCurrentCapacityKey] as? Int
    }
}

/// One connection.
final class Session: NSObject, ChargeHelperProtocol {
    private let service: Service

    init(service: Service) { self.service = service }

    func hold(_ reply: @escaping (Int, Int) -> Void) {
        DispatchQueue.main.async {
            let result = self.service.hold(ObjectIdentifier(self))
            reply(result?.held ?? 0, result?.limit ?? 0)
        }
    }

    func uninstall(_ reply: @escaping (Bool) -> Void) { DispatchQueue.main.async { reply(self.service.uninstall()) } }
}

let service = Service()
signal(SIGTERM, SIG_IGN)
let termination = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
termination.setEventHandler { service.stop() }
termination.resume()
service.start()
dispatchMain()
