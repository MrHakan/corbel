import Foundation

/// The limit from System Settings > Battery. macOS keeps to it by itself, also asleep and without Corbel. There is no public
/// API, so everything is checked before it is called and a macOS without it simply has no choices.
public final class ChargeLimiter: @unchecked Sendable {
    public struct State: Sendable { public var limit: Int; public var choices: [Int] }

    public static let shared = ChargeLimiter()

    private typealias Create = @convention(c) (AnyObject, Selector, NSString) -> Unmanaged<AnyObject>?
    private typealias Flag = @convention(c) (AnyObject, Selector) -> Bool
    private typealias Get = @convention(c) (AnyObject, Selector, UnsafeMutablePointer<NSError?>) -> UInt8
    private typealias GetList = @convention(c) (AnyObject, Selector, UnsafeMutablePointer<NSError?>) -> Unmanaged<AnyObject>?
    private typealias Switch = @convention(c) (AnyObject, Selector, UnsafeMutablePointer<NSError?>) -> Bool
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

    public func read() -> State? { lock.withLock { current() } }

    /// Switches the limit itself on or off.
    public func setEnabled(_ isOn: Bool) -> Bool {
        lock.withLock {
            let name = isOn ? "enableMCL:" : "disableMCL:"
            guard let client, let call = Self.method(Swift.type(of: client), name, Switch.self) else { return false }
            var error: NSError?
            return call(client, NSSelectorFromString(name), &error) && error == nil
        }
    }

    public func set(_ percent: Int) -> State? {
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
