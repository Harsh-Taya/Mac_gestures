// Trackpad.swift
// Reads every finger on the trackpad (private MultitouchSupport framework)
// and turns a one-finger slide on the left or right edge into a level change.

import Foundation
import CoreAudio

// State of the current slide. Only touched on the trackpad thread.
private enum Slide {
    static var activeFinger: Int32 = -1     // finger currently doing a slide
    static var ignoredFinger: Int32 = -1    // finger that started away from the edges
    static var control: Control = .volume
    static var smoothY: Float = 0           // smoothed finger height
    static var lastY: Float = 0
    static var target: Float = 0            // level we want
    static var lastSent: Float = 0          // level we last asked for
    static var audioDevice: AudioDeviceID = 0
    static var frames = 0                   // how many trackpad updates we've received

    static func reset() {
        if activeFinger != -1 { CursorLock.slideEnded() }
        activeFinger = -1
        ignoredFinger = -1
    }
}

// Called ~100 times per second while fingers are on the pad
private let onTouches: MTContactCallbackFunction = { _, touches, count, _, _ in
    Slide.frames += 1
    if Slide.frames == 1 { debugLog("trackpad data is arriving") }
    if Slide.frames % 500 == 0 { debugLog("still receiving trackpad data (\(Slide.frames) updates)") }

    // Only react when exactly one finger is on the pad
    guard count == 1, let p = touches as UnsafeMutablePointer<MTTouch>? else {
        Slide.reset()
        return 0
    }
    let t = p.pointee
    guard t.state == 3 || t.state == 4 else {   // finger is lifting off
        Slide.reset()
        return 0
    }

    let x = t.normalized.position.x
    let y = t.normalized.position.y

    if t.identifier != Slide.activeFinger {
        startSlideIfOnEdge(t.identifier, x, y)
    } else {
        continueSlide(y)
    }
    return 0
}

// A finger we haven't decided about yet: did it land on an edge?
private func startSlideIfOnEdge(_ finger: Int32, _ x: Float, _ y: Float) {
    if finger == Slide.ignoredFinger { return }
    debugLog(String(format: "finger down at x=%.2f y=%.2f", x, y))

    let control: Control
    if x >= 1 - Config.edgeWidth {
        control = .volume
    } else if x <= Config.edgeWidth {
        control = .brightness
    } else {
        Slide.ignoredFinger = finger            // started in the middle: normal trackpad use
        return
    }

    // Read the current level so the slide starts from there
    var start: Float? = nil
    switch control {
    case .volume:
        if let dev = Volume.outputDevice(), let v = Volume.get(dev) {
            Slide.audioDevice = dev
            start = v
            if Config.debug { debugLog("sound output: " + Volume.describe(dev)) }
        }
    case .brightness:
        start = Brightness.get()
    }
    guard let v = start else {
        debugLog("on the edge, but couldn't read the current \(control.name)")
        Slide.ignoredFinger = finger
        return
    }

    debugLog("\(control.name) slide started at \(pct(v))")
    CursorLock.slideStarted()
    Slide.activeFinger = finger
    Slide.control = control
    Slide.smoothY = y
    Slide.lastY = y
    Slide.target = v
    Slide.lastSent = v
}

// The finger is sliding: smooth out wobble, then move the level with it
private func continueSlide(_ y: Float) {
    CursorLock.slideMoved()
    Slide.smoothY += (y - Slide.smoothY) * Config.fingerSmoothing
    let dy = Slide.smoothY - Slide.lastY
    Slide.lastY = Slide.smoothY

    let isVolume = (Slide.control == .volume)
    let sensitivity = isVolume ? Config.volumeSensitivity : Config.brightnessSensitivity
    let low: Float = isVolume ? 0 : Config.minBrightness
    Slide.target = min(1, max(low, Slide.target + dy * sensitivity))

    let bigEnough = abs(Slide.target - Slide.lastSent) >= Config.minStep
    let hitEnd = (Slide.target == low || Slide.target == 1) && Slide.target != Slide.lastSent
    if bigEnough || hitEnd {
        Slide.lastSent = Slide.target
        requestChange(Change(control: Slide.control, value: Slide.target,
                             audioDevice: Slide.audioDevice, showHUD: true))
    }
}

// Connecting to the trackpad
enum Trackpad {
    private static var createFn: MTDeviceCreateDefaultFn?
    private static var registerFn: MTRegisterContactFrameCallbackFn?
    private static var unregisterFn: MTUnregisterContactFrameCallbackFn?
    private static var startFn: MTDeviceStartFn?
    private static var stopFn: MTDeviceStopFn?
    private static var device: MTDeviceRef?

    static var hasReceivedData: Bool { Slide.frames > 0 }

    static func load() -> Bool {
        let path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
        guard let lib = dlopen(path, RTLD_NOW) else {
            print("Could not load MultitouchSupport")
            return false
        }
        guard let c = dlsym(lib, "MTDeviceCreateDefault"),
              let r = dlsym(lib, "MTRegisterContactFrameCallback"),
              let u = dlsym(lib, "MTUnregisterContactFrameCallback"),
              let s = dlsym(lib, "MTDeviceStart"),
              let st = dlsym(lib, "MTDeviceStop") else {
            print("MultitouchSupport functions not found")
            return false
        }
        createFn = unsafeBitCast(c, to: MTDeviceCreateDefaultFn.self)
        registerFn = unsafeBitCast(r, to: MTRegisterContactFrameCallbackFn.self)
        unregisterFn = unsafeBitCast(u, to: MTUnregisterContactFrameCallbackFn.self)
        startFn = unsafeBitCast(s, to: MTDeviceStartFn.self)
        stopFn = unsafeBitCast(st, to: MTDeviceStopFn.self)
        return true
    }

    static func start() {
        guard let create = createFn, let register = registerFn, let startDevice = startFn else { return }
        guard let dev = create() as MTDeviceRef? else {
            print("No trackpad found")
            return
        }
        device = dev                       // keep it alive
        debugLog("trackpad found, registering for touch updates")
        register(dev, onTouches)
        startDevice(dev, 0)
        print("Listening to the trackpad. Right edge = volume, left edge = brightness.")
    }

    static func stop() {
        guard let dev = device else { return }
        unregisterFn?(dev, onTouches)
        stopFn?(dev)
        device = nil
    }

    // After the Mac wakes from sleep the trackpad connection can go quiet, so reconnect.
    static func restart() {
        debugLog("reconnecting to the trackpad")
        stop()
        start()
    }
}
