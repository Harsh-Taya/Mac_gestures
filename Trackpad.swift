// Trackpad.swift
// Reads every finger on the trackpad (private MultitouchSupport framework) and turns
// one-finger edge slides into actions:
//   left / right edge, up and down  -> brightness / volume
//   bottom edge, sideways           -> app switcher globe
//   double tap in a corner          -> that corner's action (see Corners.swift)

import Foundation
import CoreAudio
import CoreGraphics

private enum Mode {
    case none
    case level            // left/right edge slide
    case switcherPending  // finger landed on the bottom edge; waiting to see if it moves sideways
    case switcher         // globe is open
}

// State of the current slide. Only touched on the trackpad thread.
private enum Slide {
    static var mode: Mode = .none
    static var activeFinger: Int32 = -1     // finger currently doing a slide
    static var ignoredFinger: Int32 = -1    // finger that started somewhere we don't care about
    static var control: Control = .volume
    static var startX: Float = 0
    static var startY: Float = 0
    static var smoothX: Float = 0           // smoothed finger position
    static var smoothY: Float = 0
    static var lastY: Float = 0
    static var levelMoving = false          // the edge finger has moved far enough to change the level
    static var target: Float = 0            // level we want
    static var lastSent: Float = 0          // level we last asked for
    static var audioDevice: AudioDeviceID = 0
    static var frames = 0                   // how many trackpad updates we've received

    // commit: true when the finger lifted normally, false when a second finger came down
    static func end(commit: Bool) {
        switch mode {
        case .level:
            CursorLock.slideEnded()
        case .switcher:
            CursorLock.slideEnded()
            DispatchQueue.main.async { Switcher.finish(commit: commit) }
        default:
            break
        }
        mode = .none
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
        if count == 0 { CornerTaps.lifted() } else { CornerTaps.cancel() }
        Slide.end(commit: count == 0)
        return 0
    }
    let t = p.pointee
    guard t.state == 3 || t.state == 4 else {   // finger is lifting off
        CornerTaps.lifted()
        Slide.end(commit: true)
        return 0
    }

    let x = t.normalized.position.x
    let y = t.normalized.position.y
    CornerTaps.touch(t.identifier, x, y)

    if t.identifier != Slide.activeFinger {
        if Slide.mode != .none { Slide.end(commit: true) }   // the old finger is gone
        startIfOnEdge(t.identifier, x, y, size: t.size, major: t.majorAxis, minor: t.minorAxis)
    } else {
        continueSlide(x, y)
    }
    return 0
}

// A finger we haven't decided about yet: did it land on an edge?
private func startIfOnEdge(_ finger: Int32, _ x: Float, _ y: Float,
                           size: Float, major: Float, minor: Float) {
    if finger == Slide.ignoredFinger { return }
    debugLog(String(format: "finger down at x=%.2f y=%.2f  size=%.2f  shape=%.1f x %.1f",
                    x, y, size, major, minor))
    guard Prefs.live.enabled else {
        Slide.ignoredFinger = finger            // turned off: only corner taps still work
        return
    }
    // Palm rejection. The size check is only for the side edges (palms resting there set off the
    // volume/brightness popups); a thumb swiping along the bottom can be as big as a palm.
    let onSideEdge = x >= 1 - Config.edgeWidth || x <= Config.edgeWidth
    let onBottom = y <= Config.bottomEdgeHeight
    if (onSideEdge || onBottom) && looksLikePalm(size: size, length: major, checkSize: onSideEdge) {
        Slide.ignoredFinger = finger
        return
    }

    if x >= 1 - Config.edgeWidth {
        startLevelSlide(.volume, finger, y)
    } else if x <= Config.edgeWidth {
        startLevelSlide(.brightness, finger, y)
    } else if y <= Config.bottomEdgeHeight {
        RecentApps.refreshOpenApps()            // get the app list ready in case this becomes a swipe
        Slide.mode = .switcherPending
        Slide.activeFinger = finger
        Slide.startX = x
        Slide.startY = y
    } else {
        Slide.ignoredFinger = finger            // started in the middle: normal trackpad use
    }
}

// Palm rejection: right after typing (when palms brush the trackpad), or (if checkSize) too big
// for a finger
private func looksLikePalm(size: Float, length: Float, checkSize: Bool) -> Bool {
    if checkSize && Config.maxTouchSize > 0 && size > Config.maxTouchSize {
        debugLog(String(format: "  ignored: touch size %.2f is bigger than a finger (palm?)", size))
        return true
    }
    if checkSize && Config.maxTouchLength > 0 && length > Config.maxTouchLength {
        debugLog(String(format: "  ignored: touch length %.1f is longer than a finger (palm?)", length))
        return true
    }
    if Config.ignoreEdgesAfterTyping > 0 {
        let sinceKey = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
        if sinceKey < Config.ignoreEdgesAfterTyping {
            debugLog(String(format: "  ignored: you typed %.1f s ago (palm?)", sinceKey))
            return true
        }
    }
    return false
}

private func startLevelSlide(_ control: Control, _ finger: Int32, _ y: Float) {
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
    Slide.mode = .level
    Slide.activeFinger = finger
    Slide.control = control
    Slide.startY = y
    Slide.levelMoving = false
    Slide.smoothY = y
    Slide.lastY = y
    Slide.target = v
    Slide.lastSent = v
}

private func continueSlide(_ x: Float, _ y: Float) {
    switch Slide.mode {
    case .level:
        CursorLock.slideMoved()
        continueLevelSlide(y)

    case .switcherPending:
        // Decide: sideways = open the globe, upwards = normal pointer use
        let dx = x - Slide.startX
        let dy = y - Slide.startY
        let t = Config.switcherStartDistance
        if abs(dy) > t && abs(dy) > abs(dx) {
            debugLog("bottom-edge touch moved up: normal pointer use")
            Slide.mode = .none
            Slide.ignoredFinger = Slide.activeFinger
            Slide.activeFinger = -1
        } else if abs(dx) > t && abs(dx) > 2 * abs(dy) {
            debugLog("app switcher opened")
            CursorLock.slideStarted()
            Slide.mode = .switcher
            Slide.startX = x
            Slide.smoothX = x
            DispatchQueue.main.async { Switcher.open() }
        }

    case .switcher:
        CursorLock.slideMoved()
        Slide.smoothX += (x - Slide.smoothX) * Config.fingerSmoothing
        let stepWidth = Config.switcherStepWidth / max(Prefs.live.switcherSpeed, 0.01)
        let steps = (Slide.smoothX - Slide.startX) / stepWidth * Config.switcherDirection
        Switcher.post(rotation: Double(steps))

    case .none:
        break
    }
}

// The finger is sliding up/down an edge: smooth out wobble, then move the level with it
private func continueLevelSlide(_ y: Float) {
    // Ignore the small wobble of a finger that's just resting or tapping
    if !Slide.levelMoving {
        guard abs(y - Slide.startY) >= Config.slideStartDistance else { return }
        Slide.levelMoving = true
        Slide.smoothY = y                       // start changing from here, without a jump
        Slide.lastY = y
        debugLog("\(Slide.control.name) slide is moving")
        return
    }
    Slide.smoothY += (y - Slide.smoothY) * Config.fingerSmoothing
    let dy = Slide.smoothY - Slide.lastY
    Slide.lastY = Slide.smoothY

    let isVolume = (Slide.control == .volume)
    let live = Prefs.live
    let sensitivity = isVolume ? Config.volumeSensitivity * live.volumeSpeed
                               : Config.brightnessSensitivity * live.brightnessSpeed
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
        print("Listening to the trackpad. Right edge = volume, left edge = brightness, bottom edge = app switcher.")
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
