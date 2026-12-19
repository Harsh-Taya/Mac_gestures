// EdgeVolume: slide one finger up/down along the RIGHT edge of the trackpad to change volume.
//
// Build:  swiftc -swift-version 5 -import-objc-header MTBridge.h main.swift -o EdgeVolume
// Run:    ./EdgeVolume        (quit from its menu bar item)

import Cocoa
import CoreAudio
import AudioToolbox

// MARK: - Settings you can tweak

enum Settings {
    static let edgeStart: Float = 0.92    // a slide must START in the right-most 8% of the pad
    static let sensitivity: Float = 1.2   // sliding the full pad height changes volume by 120%
                                          // (make it negative if up/down feels reversed)
}

// MARK: - Shared state (the trackpad callback runs on a background thread)

enum State {
    static var device: MTDeviceRef?
    static var activeFinger: Int32 = -1    // finger currently controlling the volume
    static var ignoredFinger: Int32 = -1   // finger that started away from the edge
    static var lastY: Float = 0
    static var volume: Float = 0
    static var statusItem: NSStatusItem?
}

// MARK: - System volume (CoreAudio)

func address(_ selector: AudioObjectPropertySelector,
             _ scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: selector, mScope: scope,
                               mElement: kAudioObjectPropertyElementMain)
}

func defaultOutputDevice() -> AudioDeviceID? {
    var id = AudioDeviceID(0)
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    var addr = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
    let err = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject),
                                         &addr, 0, nil, &size, &id)
    return err == noErr ? id : nil
}

func getVolume() -> Float? {
    guard let dev = defaultOutputDevice() else { return nil }
    var vol = Float32(0)
    var size = UInt32(MemoryLayout<Float32>.size)
    var addr = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                       kAudioDevicePropertyScopeOutput)
    let err = AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &vol)
    return err == noErr ? vol : nil
}

func setVolume(_ v: Float) {
    guard let dev = defaultOutputDevice() else { return }
    var vol = Float32(v)
    var addr = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                       kAudioDevicePropertyScopeOutput)
    AudioObjectSetPropertyData(dev, &addr, 0, nil, UInt32(MemoryLayout<Float32>.size), &vol)
}

// MARK: - Trackpad callback (called ~100 times per second with every finger on the pad)

let onTouches: MTContactCallbackFunction = { _, touches, count, _, _ in
    // Only react when exactly one finger is on the pad
    guard count == 1, let p = touches as UnsafeMutablePointer<MTTouch>? else {
        State.activeFinger = -1
        State.ignoredFinger = -1
        return 0
    }
    let t = p.pointee
    let touching = (t.state == 3 || t.state == 4)
    if !touching {                         // finger is lifting off
        State.activeFinger = -1
        State.ignoredFinger = -1
        return 0
    }

    let x = t.normalized.position.x
    let y = t.normalized.position.y

    // A finger we haven't decided about yet: did it land on the right edge?
    if t.identifier != State.activeFinger {
        if t.identifier == State.ignoredFinger { return 0 }
        if x >= Settings.edgeStart, let v = getVolume() {
            State.activeFinger = t.identifier
            State.lastY = y
            State.volume = v
        } else {
            State.ignoredFinger = t.identifier   // started elsewhere: normal trackpad use
        }
        return 0
    }

    // This finger controls the volume: move the volume with the finger
    let dy = y - State.lastY
    State.lastY = y
    State.volume = min(1, max(0, State.volume + dy * Settings.sensitivity))
    setVolume(State.volume)

    let v = State.volume
    DispatchQueue.main.async { showVolume(v) }
    return 0
}

// MARK: - Connect to the trackpad

func startTrackpad() {
    let path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
    guard let lib = dlopen(path, RTLD_NOW) else {
        print("Could not load MultitouchSupport")
        return
    }
    guard let createSym = dlsym(lib, "MTDeviceCreateDefault"),
          let registerSym = dlsym(lib, "MTRegisterContactFrameCallback"),
          let startSym = dlsym(lib, "MTDeviceStart") else {
        print("MultitouchSupport functions not found")
        return
    }
    let createDevice = unsafeBitCast(createSym, to: MTDeviceCreateDefaultFn.self)
    let registerCallback = unsafeBitCast(registerSym, to: MTRegisterContactFrameCallbackFn.self)
    let startDevice = unsafeBitCast(startSym, to: MTDeviceStartFn.self)

    guard let device = createDevice() as MTDeviceRef? else {
        print("No trackpad found")
        return
    }
    State.device = device                  // keep it alive
    registerCallback(device, onTouches)
    startDevice(device, 0)
    print("Listening to the trackpad. Slide one finger along the right edge.")
}

// MARK: - Menu bar item

@MainActor func showVolume(_ v: Float) {
    State.statusItem?.button?.title = "Vol \(Int((v * 100).rounded()))%"
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Slide one finger along the right edge",
                                action: nil, keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit EdgeVolume",
                                action: #selector(NSApplication.terminate(_:)),
                                keyEquivalent: "q"))
        item.menu = menu
        State.statusItem = item

        if let v = getVolume() {
            showVolume(v)
        } else {
            item.button?.title = "Vol --"
            print("This output device doesn't allow volume control (e.g. some HDMI monitors).")
        }
        startTrackpad()
    }
}

// MARK: - Start the app (menu bar only, no Dock icon)

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
