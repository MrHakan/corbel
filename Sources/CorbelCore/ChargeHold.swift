import Foundation

/// What Corbel may ask its helper for. The helper runs as root, so there is nothing to pass to it: no path, no number.
/// A hold lasts as long as the connection. Quit, crash or let go, and the old limit is back.
@objc(CorbelChargeHelperProtocol) public protocol ChargeHelperProtocol {
    /// Charge no further than now. Replies with the percentage it stays at and the limit from before, or 0 and 0.
    func hold(_ reply: @escaping (_ held: Int, _ limit: Int) -> Void)
    func uninstall(_ reply: @escaping (Bool) -> Void)
}

public enum ChargeHelper {
    public static let id = "io.github.mrhakan.corbel.charge"
    public static let tool = "/Library/PrivilegedHelperTools/\(id)"
    public static let job = "/Library/LaunchDaemons/\(id).plist"
}

/// The charge limit the way macOS stores it.
public struct ChargeTarget: Equatable, Sendable {
    /// 0 off, 1 on, 2 on but charging to full once.
    public var state: Int
    public var limit: Int

    public init(state: Int, limit: Int) { (self.state, self.limit) = (state, limit) }
}

/// What a hold replaced, kept on disk so that even a power cut can't leave the lower limit behind.
public struct SavedTarget: Equatable, Sendable {
    public var target: ChargeTarget
    public var held: Int

    public init(target: ChargeTarget, held: Int) { (self.target, self.held) = (target, held) }
}

public protocol ChargeStore: AnyObject {
    /// nil when the settings don't look the way they are known to.
    func read() -> ChargeTarget?
    func write(_ target: ChargeTarget)
    func setEnabled(_ isOn: Bool) -> Bool
    var saved: SavedTarget? { get set }
}

/// Lowers the charge limit to the current charge and puts the old one back. Lower than that and the Mac would run from the
/// battery although it is plugged in.
public final class ChargeHold {
    private let store: ChargeStore

    public init(store: ChargeStore) { self.store = store }

    public func hold(percent: Int) -> (held: Int, limit: Int)? {
        if let saved = store.saved { return (saved.held, saved.target.limit) }
        guard (HeatGuard.reserve...100).contains(percent), let old = store.read(), old.state != 2 else { return nil }
        let isOn = old.state == 1, limit = isOn ? old.limit : 100, held = min(percent, 99)
        // Charging ends here anyway.
        if limit <= held { return (limit, limit) }
        store.saved = SavedTarget(target: ChargeTarget(state: old.state, limit: limit), held: held)
        if isOn || store.setEnabled(true) {
            store.write(ChargeTarget(state: 1, limit: held))
            if store.read() == ChargeTarget(state: 1, limit: held) { return (held, limit) }
        }
        restore()
        return nil
    }

    /// Someone may have picked another limit in the meantime. That one stays.
    public func restore() {
        guard let saved = store.saved else { return }
        if store.read() == ChargeTarget(state: 1, limit: saved.held) {
            if saved.target.state == 1 { store.write(saved.target) } else { _ = store.setEnabled(false) }
        }
        store.saved = nil
    }
}
