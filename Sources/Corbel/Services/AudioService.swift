import AudioToolbox
import CoreAudio
import Foundation

/// Watches the default output through CoreAudio listeners: no polling, no permission.
@MainActor
final class AudioService {
    var onLevel: (Double, Bool) -> Void = { _, _ in }
    var onDevice: (String, String) -> Void = { _, _ in }

    private var device = AudioObjectID(kAudioObjectUnknown)
    private var last: (value: Double, muted: Bool)?
    private var deviceListener: AudioObjectPropertyListenerBlock?
    private var levelListener: AudioObjectPropertyListenerBlock?

    private static let levelSelectors = [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyMute]

    func start() {
        guard deviceListener == nil else { return }
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.followDefaultDevice(announce: true) }
        }
        deviceListener = listener
        var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice, scope: kAudioObjectPropertyScopeGlobal)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, listener)
        followDefaultDevice(announce: false)
    }

    private func followDefaultDevice(announce: Bool) {
        let next: AudioObjectID = Self.read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice,
                                            scope: kAudioObjectPropertyScopeGlobal) ?? AudioObjectID(kAudioObjectUnknown)
        guard next != device else { return }
        if let levelListener {
            for selector in Self.levelSelectors {
                var address = Self.address(selector)
                AudioObjectRemovePropertyListenerBlock(device, &address, .main, levelListener)
            }
        }
        device = next
        guard next != kAudioObjectUnknown else { return }
        last = (volume ?? 0, isMuted)
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.levelChanged() }
        }
        levelListener = listener
        for selector in Self.levelSelectors {
            var address = Self.address(selector)
            if AudioObjectHasProperty(next, &address) { AudioObjectAddPropertyListenerBlock(next, &address, .main, listener) }
        }
        if announce, let name = Self.name(of: next) { onDevice(name, Self.symbol(for: next, name: name)) }
    }

    private func levelChanged(force: Bool = false) {
        guard let value = volume else { return }
        let muted = isMuted
        if !force, let last, abs(last.value - value) < 0.001, last.muted == muted { return }
        last = (value, muted)
        onLevel(value, muted)
    }

    // MARK: Control

    private var volume: Double? {
        let value: Float32? = Self.read(device, kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        return value.map(Double.init)
    }

    private var isMuted: Bool {
        let value: UInt32? = Self.read(device, kAudioDevicePropertyMute)
        return value == 1
    }

    /// False when the output has no software volume (HDMI, some interfaces); the key press then goes to macOS.
    func changeVolume(by step: Double) -> Bool {
        guard let current = volume, isSettable(kAudioHardwareServiceDeviceProperty_VirtualMainVolume) else { return false }
        if step > 0, isMuted { _ = write(kAudioDevicePropertyMute, UInt32(0)) }
        guard write(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, Float32(min(1, max(0, current + step)))) else { return false }
        levelChanged(force: true)
        return true
    }

    func toggleMute() -> Bool {
        guard isSettable(kAudioDevicePropertyMute), write(kAudioDevicePropertyMute, UInt32(isMuted ? 0 : 1)) else { return false }
        levelChanged(force: true)
        return true
    }

    private func isSettable(_ selector: AudioObjectPropertySelector) -> Bool {
        var address = Self.address(selector), settable = DarwinBoolean(false)
        guard AudioObjectHasProperty(device, &address) else { return false }
        return AudioObjectIsPropertySettable(device, &address, &settable) == noErr && settable.boolValue
    }

    private func write<T: BitwiseCopyable>(_ selector: AudioObjectPropertySelector, _ value: T) -> Bool {
        var address = Self.address(selector), value = value
        return AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<T>.size), &value) == noErr
    }

    // MARK: CoreAudio plumbing

    private static func address(_ selector: AudioObjectPropertySelector,
                                scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeOutput) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func read<T: Numeric & BitwiseCopyable>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                                         scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeOutput) -> T? {
        var address = address(selector, scope: scope), value: T = 0, size = UInt32(MemoryLayout<T>.size)
        guard AudioObjectHasProperty(object, &address),
              AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    private static func name(of device: AudioObjectID) -> String? {
        var address = address(kAudioObjectPropertyName, scope: kAudioObjectPropertyScopeGlobal)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &name) == noErr else { return nil }
        return name?.takeRetainedValue() as String?
    }

    private static func symbol(for device: AudioObjectID, name: String) -> String {
        let lower = name.lowercased()
        if lower.contains("airpods max") { return "airpods.max" }
        if lower.contains("airpods pro") { return "airpods.pro" }
        if lower.contains("airpods") { return "airpods" }
        if lower.contains("beats") { return "beats.headphones" }
        let transport: UInt32? = read(device, kAudioDevicePropertyTransportType, scope: kAudioObjectPropertyScopeGlobal)
        switch transport {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return "headphones"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: return "display"
        case kAudioDeviceTransportTypeAirPlay: return "airplayaudio"
        case kAudioDeviceTransportTypeBuiltIn: return lower.contains("headphone") ? "headphones" : "laptopcomputer"
        default: return "hifispeaker.fill"
        }
    }
}
