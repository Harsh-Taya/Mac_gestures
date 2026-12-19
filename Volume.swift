// Volume.swift
// Reads and sets the system volume through CoreAudio (Apple's public audio API).

import CoreAudio
import AudioToolbox

enum Volume {
    // The device sound is currently playing through (speakers, headphones, ...)
    static func outputDevice() -> AudioDeviceID? {
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        let err = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject),
                                             &addr, 0, nil, &size, &id)
        return err == noErr ? id : nil
    }

    // 0...1, or nil if this device doesn't allow software volume control
    static func get(_ dev: AudioDeviceID) -> Float? {
        var vol = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        var addr = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                           kAudioDevicePropertyScopeOutput)
        let err = AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &vol)
        return err == noErr ? vol : nil
    }

    static func set(_ v: Float, on dev: AudioDeviceID) {
        var vol = Float32(v)
        var addr = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                           kAudioDevicePropertyScopeOutput)
        let err = AudioObjectSetPropertyData(dev, &addr, 0, nil,
                                             UInt32(MemoryLayout<Float32>.size), &vol)
        if err != noErr { print("Could not set volume (CoreAudio error \(err))") }

        // Like the keyboard keys: 0% mutes, anything above 0% unmutes
        setMuted(v <= 0, on: dev)
    }

    private static func setMuted(_ muted: Bool, on dev: AudioDeviceID) {
        var addr = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)
        var current = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        if AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &current) == noErr,
           (current != 0) == muted {
            return                                  // already right, nothing to do
        }
        var value = UInt32(muted ? 1 : 0)
        let err = AudioObjectSetPropertyData(dev, &addr, 0, nil, size, &value)
        if err != noErr { debugLog("couldn't \(muted ? "mute" : "unmute") (CoreAudio error \(err))") }
        else { debugLog(muted ? "muted" : "unmuted") }
    }

    // For --debug: which device we're talking to, and what it allows
    static func describe(_ dev: AudioDeviceID) -> String {
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var addr = address(kAudioObjectPropertyName, kAudioObjectPropertyScopeGlobal)
        let deviceName = AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &name) == noErr
            ? (name?.takeRetainedValue() as String? ?? "?") : "?"

        var muted = UInt32(0)
        size = UInt32(MemoryLayout<UInt32>.size)
        addr = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)
        let muteText = AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &muted) == noErr
            ? (muted != 0 ? "MUTED" : "not muted") : "mute unknown"

        var settable = DarwinBoolean(false)
        addr = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput)
        let canSet = AudioObjectIsPropertySettable(dev, &addr, &settable) == noErr && settable.boolValue

        var systemDev = AudioDeviceID(0)
        size = UInt32(MemoryLayout<AudioDeviceID>.size)
        addr = address(kAudioHardwarePropertyDefaultSystemOutputDevice, kAudioObjectPropertyScopeGlobal)
        _ = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &systemDev)

        return "device \(dev) \"\(deviceName)\", \(muteText), volume settable: \(canSet), " +
               "system-sounds device: \(systemDev)"
    }

    private static func address(_ selector: AudioObjectPropertySelector,
                                _ scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope,
                                   mElement: kAudioObjectPropertyElementMain)
    }
}
