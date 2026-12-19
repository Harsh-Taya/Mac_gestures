// EdgeVolume: slide one finger up/down along the RIGHT edge of the trackpad to change volume.
//
// Build:  swiftc -swift-version 5 -import-objc-header MTBridge.h main.swift -o EdgeVolume
// Run:    ./EdgeVolume        (quit from its menu bar item)
//
// v2 (smoother):
//  - finger position is smoothed, so small finger wobble doesn't make the volume jitter
//  - the volume is changed on a separate thread, and only the newest value is sent,
//    so slow audio calls can't pile up and cause lag
//  - the sound device is looked up once per slide instead of ~100 times a second
//  - tiny changes (under 0.2%) are skipped

import Cocoa
import CoreAudio
import AudioToolbox

// MARK: - Settings you can tweak

enum Settings {
    static let edgeStart: Float = 0.92        // a slide must START in the right-most 8% of the pad
    static let sensitivity: Float = 1.0       // sliding the full pad height changes volume by 100%
                                              // (make it negative if up/down feels reversed)
    static let fingerSmoothing: Float = 0.35  // 0...1: lower = smoother but slightly laggier
    static let minStep: Float = 0.002         // skip volume changes smaller than 0.2%

    // Run with  ./EdgeVolume --debug  to print what the app sees and does
    static let debug = CommandLine.arguments.contains("--debug")
}

func log(_ message: String) {
    if Settings.debug { print("[debug] " + message) }
}

// MARK: - Shared state

enum State {
    // Used only on the trackpad thread
    static var activeFinger: Int32 = -1     // finger currently controlling the volume
    static var ignoredFinger: Int32 = -1    // finger that started away from the edge
    static var smoothY: Float = 0           // smoothed finger height
    static var lastY: Float = 0
    static var target: Float = 0            // volume we want
    static var lastSent: Float = 0          // volume we last asked for
    static var outputDevice: AudioDeviceID = 0
    static var frames = 0                   // how many trackpad updates we've received

    // Shared between the trackpad thread and the audio thread (protected by lock)
    static let lock = NSLock()
    static var pendingValue: Float? = nil

    static var device: MTDeviceRef?
    static var statusItem: NSStatusItem?
}

// Separate thread for talking to the audio system
let audioQueue = DispatchQueue(label: "edgevolume.audio", qos: .userInteractive)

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

func getVolume(_ dev: AudioDeviceID) -> Float? {
    var vol = Float32(0)
    var size = UInt32(MemoryLayout<Float32>.size)
    var addr = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                       kAudioDevicePropertyScopeOutput)
    let err = AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &vol)
    return err == noErr ? vol : nil
}

func setVolume(_ v: Float, on dev: AudioDeviceID) {
    var vol = Float32(v)
    var addr = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                       kAudioDevicePropertyScopeOutput)
    let err = AudioObjectSetPropertyData(dev, &addr, 0, nil, UInt32(MemoryLayout<Float32>.size), &vol)
    if err != noErr { print("Could not set volume (CoreAudio error \(err))") }
}

// Ask for a new volume. If a change is already waiting, just replace its value,
// so the audio thread only ever applies the newest one (no backlog, no lag).
func requestVolume(_ v: Float, on dev: AudioDeviceID) {
    State.lock.lock()
    let alreadyQueued = (State.pendingValue != nil)
    State.pendingValue = v
    State.lock.unlock()
    if alreadyQueued { return }

    audioQueue.async {
        State.lock.lock()
        let value = State.pendingValue
        State.pendingValue = nil
        State.lock.unlock()
        guard let value = value else { return }
        log("setting volume to \(Int((value * 100).rounded()))%")
        setVolume(value, on: dev)
        DispatchQueue.main.async { showVolume(value) }
    }
}

// MARK: - Trackpad callback (called ~100 times per second while fingers are on the pad)

let onTouches: MTContactCallbackFunction = { _, touches, count, _, _ in
    State.frames += 1
    if State.frames == 1 { log("trackpad data is arriving") }
    if State.frames % 500 == 0 { log("still receiving trackpad data (\(State.frames) updates)") }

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
        log(String(format: "finger down at x=%.2f y=%.2f", x, y))
        if x >= Settings.edgeStart, let dev = defaultOutputDevice(), let v = getVolume(dev) {
            log("edge slide started, volume is \(Int((v * 100).rounded()))%")
            State.activeFinger = t.identifier
            State.outputDevice = dev
            State.smoothY = y
            State.lastY = y
            State.target = v
            State.lastSent = v
        } else {
            if x >= Settings.edgeStart { log("on the edge, but couldn't read the volume of this sound output") }
            State.ignoredFinger = t.identifier   // started elsewhere: normal trackpad use
        }
        return 0
    }

    // This finger controls the volume. Smooth out finger wobble first.
    State.smoothY += (y - State.smoothY) * Settings.fingerSmoothing
    let dy = State.smoothY - State.lastY
    State.lastY = State.smoothY
    State.target = min(1, max(0, State.target + dy * Settings.sensitivity))

    let bigEnough = abs(State.target - State.lastSent) >= Settings.minStep
    let hitEnd = (State.target == 0 || State.target == 1) && State.target != State.lastSent
    if bigEnough || hitEnd {
        State.lastSent = State.target
        requestVolume(State.target, on: State.outputDevice)
    }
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
    log("trackpad found, registering for touch updates")
    registerCallback(device, onTouches)
    startDevice(device, 0)
    print("Listening to the trackpad. Slide one finger along the right edge.")
    if Settings.debug {
        // If no touch data shows up within 5 seconds of starting, say so
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
            if State.frames == 0 {
                print("[debug] no trackpad data in 5 seconds. Did you touch the trackpad?")
            }
        }
    }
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

        if let dev = defaultOutputDevice(), let v = getVolume(dev) {
            showVolume(v)
        } else {
            item.button?.title = "Vol --"
            print("This output device doesn't allow volume control (e.g. some HDMI monitors).")
        }
        startTrackpad()
    }
}

// MARK: - Start the app (menu bar only, no Dock icon)

setbuf(stdout, nil)    // print messages immediately
print("EdgeVolume starting" + (Settings.debug ? " (debug mode)" : ""))

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
