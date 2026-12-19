// ClickGuard.swift
// Stops a corner double tap from also clicking wherever the pointer is.
//
// With "Tap to click" on (or when you press the trackpad), each tap is also a click.
// While a finger is in an active corner, or just after a quick tap there, clicks are held back:
//   - if it turns into a double tap, the held clicks are thrown away and the corner's action runs
//   - if no second tap comes, the held clicks are sent on (just slightly late)
// Holding back clicks needs Accessibility permission. Without it, corners still work,
// but the clicks go through.

import Cocoa
import ApplicationServices

enum ClickGuard {
    private static let lock = NSLock()
    private static var cornerTouchDown = false      // a finger is in an active corner right now
    private static var lastCornerTapEnd: Double = 0 // when the last quick corner tap lifted
    private static var held: [CGEvent] = []         // clicks waiting for a decision
    private static var heldDownOpen = false         // a held press is still waiting for its release
    private static var dropRelease = false          // a dropped press: drop its release too
    private static var discardUntil: Double = 0     // clicks from a double tap that ran an action
    private static var tap: CFMachPort?

    static let marker: Int64 = 0x4D47               // tags clicks we send on, so we don't catch them again

    // MARK: Setup (main thread)

    static func start() {
        guard Config.blockCornerClicks else { return }
        let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        guard AXIsProcessTrustedWithOptions([promptKey: true] as CFDictionary) else {
            print("To stop corner double taps from also clicking, allow MacGestures (or Terminal, if you")
            print("  started it from there) in System Settings > Privacy & Security > Accessibility,")
            print("  then restart it. Until then, corners work but their taps also click.")
            return
        }
        let types: [CGEventType] = [.leftMouseDown, .leftMouseUp, .leftMouseDragged]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                        options: .defaultTap, eventsOfInterest: mask,
                                        callback: onMouseEvent, userInfo: nil) else {
            print("Couldn't start the corner click guard (macOS refused). Check Accessibility permission.")
            return
        }
        tap = t
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, t, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
        debugLog("corner click guard ready")
    }

    static func reenable() {
        if let t = tap { CGEvent.tapEnable(tap: t, enable: true) }
    }

    // MARK: Told by the trackpad thread

    static func cornerTouchBegan() {
        lock.lock(); cornerTouchDown = true; lock.unlock()
    }

    static func cornerTouchEnded(wasTap: Bool) {
        lock.lock()
        cornerTouchDown = false
        if wasTap { lastCornerTapEnd = CFAbsoluteTimeGetCurrent() }
        lock.unlock()
    }

    // A double tap is about to run an action: its clicks must never arrive
    static func doubleTapFired() {
        lock.lock()
        held.removeAll()
        if heldDownOpen { dropRelease = true }
        heldDownOpen = false
        discardUntil = CFAbsoluteTimeGetCurrent() + Config.doubleTapWindow + 0.2
        lock.unlock()
    }

    // MARK: Deciding about each click (main thread)

    // true = swallow the event
    fileprivate static func shouldSwallow(_ type: CGEventType, _ event: CGEvent) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let now = CFAbsoluteTimeGetCurrent()
        let fromCornerTap = cornerTouchDown || now - lastCornerTapEnd < Config.clickGuardWindow

        switch type {
        case .leftMouseDown:
            if fromCornerTap && now < discardUntil {
                dropRelease = true                       // part of a double tap: throw away
                return true
            }
            if fromCornerTap {
                if held.isEmpty { scheduleRelease() }
                if let copy = event.copy() { held.append(copy) }
                heldDownOpen = true
                return true
            }
            return false

        case .leftMouseUp, .leftMouseDragged:
            if dropRelease {
                if type == .leftMouseUp { dropRelease = false }
                return true
            }
            if heldDownOpen {
                if let copy = event.copy() { held.append(copy) }
                if type == .leftMouseUp { heldDownOpen = false }
                return true
            }
            return false

        default:
            return false
        }
    }

    // No double tap came: send the held clicks on, in order
    private static func scheduleRelease() {
        DispatchQueue.main.asyncAfter(deadline: .now() + Config.doubleTapWindow + 0.1) {
            lock.lock()
            let events = held
            held.removeAll()
            heldDownOpen = false        // if the finger is still pressing, its release now passes through
            lock.unlock()
            guard !events.isEmpty else { return }
            debugLog("no double tap: sending \(events.count) held click event(s) on")
            for e in events {
                e.setIntegerValueField(.eventSourceUserData, value: marker)
                e.post(tap: .cghidEventTap)
            }
        }
    }
}

private let onMouseEvent: CGEventTapCallBack = { _, type, event, _ in
    // macOS switches a tap off if it's ever too slow; switch it back on
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        ClickGuard.reenable()
        return Unmanaged.passUnretained(event)
    }
    // Clicks we're sending on ourselves pass straight through
    if event.getIntegerValueField(.eventSourceUserData) == ClickGuard.marker {
        return Unmanaged.passUnretained(event)
    }
    return ClickGuard.shouldSwallow(type, event) ? nil : Unmanaged.passUnretained(event)
}
