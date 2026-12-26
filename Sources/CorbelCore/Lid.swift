import CoreGraphics
import Foundation
import IOKit
import IOKit.hid

/// Whether closing the lid puts the Mac to sleep. The switch is the one macOS uses itself for a closed Mac on an external
/// display. It needs no root, but it outlives whoever set it, so see `CorbelLid` for how it is put back.
public enum Clamshell {
    private static let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
    private static let connection: io_connect_t = {
        var connection = io_connect_t(0)
        return IOServiceOpen(root, mach_task_self_, 0, &connection) == KERN_SUCCESS ? connection : 0
    }()

    /// nil on a Mac without a lid.
    public static var isClosed: Bool? {
        IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString, nil, 0)?.takeRetainedValue() as? Bool
    }

    @discardableResult public static func setSleeps(_ sleeps: Bool) -> Bool {
        guard connection != 0 else { return false }
        var disabled: UInt64 = sleeps ? 0 : 1
        // kPMSetClamshellSleepState
        return IOConnectCallScalarMethod(connection, 12, &disabled, 1, nil, nil) == KERN_SUCCESS
    }

    /// With one attached the switch belongs to macOS.
    public static var hasExternalDisplay: Bool { Brightness.displays().contains { CGDisplayIsBuiltin($0) == 0 } }
}

/// How far the lid is open, in whole degrees. 0 is closed. MacBooks have had the sensor since 2019, not all of them share it.
public final class LidSensor {
    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, 0)
    private let device: IOHIDDevice

    public init?() {
        // Sensor page, device orientation.
        IOHIDManagerSetDeviceMatching(manager, [kIOHIDPrimaryUsagePageKey: 0x20, kIOHIDPrimaryUsageKey: 0x8A] as CFDictionary)
        guard let device = (IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>)?.first,
              IOHIDDeviceOpen(device, 0) == kIOReturnSuccess else { return nil }
        self.device = device
        guard read() != nil else { return nil }
    }

    deinit { IOHIDDeviceClose(device, 0) }

    public func read() -> Int? {
        var report = [UInt8](repeating: 0, count: 8), length = report.count
        guard IOHIDDeviceGetReport(device, kIOHIDReportTypeFeature, 1, &report, &length) == kIOReturnSuccess, length >= 3 else { return nil }
        let angle = Int(report[1]) | Int(report[2]) << 8
        return angle <= 360 ? angle : nil
    }
}

/// Decides when the screen goes dark while the lid comes down.
public struct LidDimmer: Equatable, Sendable {
    public static let angles = 10...90
    /// The lid has to go up this much further before the screen is back, so it doesn't flicker around the angle.
    public static let margin = 5

    public var angle: Int
    public private(set) var isDark = false

    public init(angle: Int) { self.angle = angle }

    /// Without a reading the screen stays as it is.
    public mutating func update(lid: Int?) {
        guard let lid else { return }
        isDark = isDark ? lid < angle + Self.margin : lid < angle
    }
}

/// Built-in display brightness. There is no public API, so the symbols are looked up at run time and
/// everything degrades to "not handled" if they ever go away.
public enum Brightness {
    private typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private static let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
    private static let get = dlsym(handle, "DisplayServicesGetBrightness").map { unsafeBitCast($0, to: Get.self) }
    private static let set = dlsym(handle, "DisplayServicesSetBrightness").map { unsafeBitCast($0, to: Set.self) }

    static func displays() -> [CGDirectDisplayID] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 8), count: UInt32 = 0
        CGGetOnlineDisplayList(8, &ids, &count)
        return Array(ids.prefix(Int(count)))
    }

    private static var builtIn: CGDirectDisplayID? { displays().first { CGDisplayIsBuiltin($0) != 0 } }

    /// nil while the lid is closed.
    public static func read() -> Double? {
        guard let get, let display = builtIn else { return nil }
        var value: Float = 0
        return get(display, &value) == 0 ? Double(value) : nil
    }

    /// 0 turns the backlight off.
    @discardableResult public static func write(_ value: Double) -> Bool {
        guard let set, let display = builtIn else { return false }
        return set(display, Float(min(1, max(0, value)))) == 0
    }

    public static func change(by step: Double) -> Double? {
        guard let value = read() else { return nil }
        let next = min(1, max(0, value + step))
        return write(next) ? next : nil
    }
}
