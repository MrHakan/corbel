import AppKit
import CorbelCore
import ApplicationServices

/// Optional: takes over the volume and brightness keys so macOS doesn't draw its own overlay as well.
/// Needs the Accessibility permission, which is only requested when the setting is switched on.
@MainActor
final class MediaKeyTap {
    /// Each returns false to let macOS handle the key after all.
    var onVolume: (Double) -> Bool = { _ in false }
    var onMute: () -> Bool = { false }
    var onBrightness: (Double) -> Bool = { _ in false }

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var retry: Timer?

    static var isTrusted: Bool { AXIsProcessTrusted() }

    static func requestTrust() {
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }

    func start() {
        guard tap == nil else { return }
        guard Self.isTrusted else {
            // The permission can arrive at any time; there is no notification for it.
            if retry == nil {
                retry = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated { if Self.isTrusted { self?.start() } }
                }
                retry?.tolerance = 1
            }
            return
        }
        retry?.invalidate()
        retry = nil
        let mask = CGEventMask(1 << 14) // NX_SYSDEFINED
        tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
                                callback: { _, type, event, info in
            guard let info else { return Unmanaged.passUnretained(event) }
            let me = Unmanaged<MediaKeyTap>.fromOpaque(info).takeUnretainedValue()
            let swallowed = MainActor.assumeIsolated { me.handle(type, event) }
            return swallowed ? nil : Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        guard let tap else { return }
        source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    func stop() {
        retry?.invalidate()
        retry = nil
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        guard let key = NSEvent(cgEvent: event), key.type == .systemDefined, key.subtype.rawValue == 8 else { return false }
        let code = (key.data1 & 0xFFFF_0000) >> 16
        let isDown = (key.data1 & 0xFF00) >> 8 == 0x0A
        guard [0, 1, 2, 3, 7].contains(code) else { return false }
        // Option alone opens the matching System Settings pane: leave that to macOS.
        if key.modifierFlags.contains(.option), !key.modifierFlags.contains(.shift) { return false }
        guard isDown else { return true }
        let step = key.modifierFlags.contains([.option, .shift]) ? 1.0 / 64 : 1.0 / 16
        switch code {
        case 0: return onVolume(step)
        case 1: return onVolume(-step)
        case 2: return onBrightness(step)
        case 3: return onBrightness(-step)
        default: return onMute()
        }
    }
}
