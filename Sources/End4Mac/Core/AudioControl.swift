import AudioToolbox
import Foundation

/// Lightweight CoreAudio helpers so the bar can read/change system volume and
/// mute without spawning `osascript` every second.
enum AudioControl {
    private static let outputScope = kAudioDevicePropertyScopeOutput
    private static let inputScope = kAudioDevicePropertyScopeInput

    static func defaultOutputDevice() -> AudioDeviceID? {
        defaultDevice(selector: kAudioHardwarePropertyDefaultOutputDevice)
    }

    static func defaultInputDevice() -> AudioDeviceID? {
        defaultDevice(selector: kAudioHardwarePropertyDefaultInputDevice)
    }

    private static func defaultDevice(selector: AudioObjectPropertySelector) -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device
        )
        return status == noErr && device != 0 ? device : nil
    }

    private static func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func readFloat(_ device: AudioDeviceID, _ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> Float? {
        var addr = address(selector, scope)
        guard AudioObjectHasProperty(device, &addr) else { return nil }
        var value: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        let status = AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &value)
        return status == noErr ? value : nil
    }

    private static func readUInt32(_ device: AudioDeviceID, _ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> UInt32? {
        var addr = address(selector, scope)
        guard AudioObjectHasProperty(device, &addr) else { return nil }
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &value)
        return status == noErr ? value : nil
    }

    private static func writeFloat(_ device: AudioDeviceID, _ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope, _ value: Float32) {
        var addr = address(selector, scope)
        guard AudioObjectHasProperty(device, &addr) else { return }
        var v = value
        let size = UInt32(MemoryLayout<Float32>.size)
        _ = AudioObjectSetPropertyData(device, &addr, 0, nil, size, &v)
    }

    private static func writeUInt32(_ device: AudioDeviceID, _ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope, _ value: UInt32) {
        var addr = address(selector, scope)
        guard AudioObjectHasProperty(device, &addr) else { return }
        var v = value
        let size = UInt32(MemoryLayout<UInt32>.size)
        _ = AudioObjectSetPropertyData(device, &addr, 0, nil, size, &v)
    }

    private static func volumeSelector(_ device: AudioDeviceID, _ scope: AudioObjectPropertyScope) -> AudioObjectPropertySelector? {
        // Prefer the virtual main volume when the device exposes it, then fall
        // back to the master channel scalar.
        let virtual = kAudioHardwareServiceDeviceProperty_VirtualMainVolume
        var addr = address(virtual, scope)
        if AudioObjectHasProperty(device, &addr) { return virtual }
        return kAudioDevicePropertyVolumeScalar
    }

    static func readOutput() -> (volume: Int, muted: Bool) {
        guard let device = defaultOutputDevice() else { return (0, false) }
        let selector = volumeSelector(device, outputScope) ?? kAudioDevicePropertyVolumeScalar
        let volume = readFloat(device, selector, outputScope) ?? 0
        let muted = (readUInt32(device, kAudioDevicePropertyMute, outputScope) ?? 0) != 0
        return (Int(round(max(0, min(1, volume)) * 100)), muted)
    }

    static func setOutputVolume(_ percent: Int) {
        guard let device = defaultOutputDevice() else { return }
        let selector = volumeSelector(device, outputScope) ?? kAudioDevicePropertyVolumeScalar
        let clamped = Float(max(0, min(100, percent))) / 100
        writeFloat(device, selector, outputScope, clamped)
        if percent > 0 {
            writeUInt32(device, kAudioDevicePropertyMute, outputScope, 0)
        }
    }

    static func toggleOutputMute() {
        guard let device = defaultOutputDevice() else { return }
        let muted = (readUInt32(device, kAudioDevicePropertyMute, outputScope) ?? 0) != 0
        writeUInt32(device, kAudioDevicePropertyMute, outputScope, muted ? 0 : 1)
    }

    static func readInputMuted() -> Bool {
        guard let device = defaultInputDevice() else { return false }
        return (readUInt32(device, kAudioDevicePropertyMute, inputScope) ?? 0) != 0
    }

    static func readInput() -> (volume: Int, muted: Bool) {
        guard let device = defaultInputDevice() else { return (0, false) }
        let volume = readFloat(device, kAudioDevicePropertyVolumeScalar, inputScope) ?? 0
        let muted = (readUInt32(device, kAudioDevicePropertyMute, inputScope) ?? 0) != 0
        return (Int(round(max(0, min(1, volume)) * 100)), muted)
    }

    static func setInputVolume(_ percent: Int) {
        guard let device = defaultInputDevice() else { return }
        let clamped = Float(max(0, min(100, percent))) / 100
        writeFloat(device, kAudioDevicePropertyVolumeScalar, inputScope, clamped)
    }

    static func toggleInputMute() {
        guard let device = defaultInputDevice() else { return }
        let muted = (readUInt32(device, kAudioDevicePropertyMute, inputScope) ?? 0) != 0
        writeUInt32(device, kAudioDevicePropertyMute, inputScope, muted ? 0 : 1)
    }

    static func deviceName(_ device: AudioDeviceID) -> String? {
        var addr = address(kAudioObjectPropertyName, kAudioObjectPropertyScopeGlobal)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &name)
        guard status == noErr, let value = name?.takeRetainedValue() else { return nil }
        let text = value as String
        return text.isEmpty ? nil : text
    }

    static func defaultOutputName() -> String {
        guard let device = defaultOutputDevice(), let name = deviceName(device) else { return "System Output" }
        return name
    }

    static func defaultInputName() -> String {
        guard let device = defaultInputDevice(), let name = deviceName(device) else { return "System Input" }
        return name
    }
}
