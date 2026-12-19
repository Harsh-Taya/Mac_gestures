// CursorLock.swift
// Keeps the pointer still while you're doing an edge slide.
//
// macOS treats the sliding finger as normal trackpad movement, so the pointer would move too.
// When a slide starts, we disconnect the trackpad from the pointer, and reconnect it when the
// finger lifts. If the pointer still drifts, we put it back where it was.
// Both use public CoreGraphics functions and need no extra permission.

import CoreGraphics
import Foundation

enum CursorLock {
    // All of these are called on the trackpad thread
    private static var lockedAt: CGPoint? = nil
    private static var snapBacks = 0

    static func slideStarted() {
        guard Config.freezePointerDuringSlides else { return }
        lockedAt = CGEvent(source: nil)?.location
        _ = CGAssociateMouseAndMouseCursorPosition(0)       // 0 = disconnect
        debugLog("pointer frozen")
    }

    // Safety net: if the pointer moved anyway, put it back
    static func slideMoved() {
        guard let p = lockedAt, let now = CGEvent(source: nil)?.location else { return }
        if abs(now.x - p.x) > 0.5 || abs(now.y - p.y) > 0.5 {
            _ = CGWarpMouseCursorPosition(p)
            _ = CGAssociateMouseAndMouseCursorPosition(0)   // moving it can reconnect, so disconnect again
            snapBacks += 1
            if snapBacks % 20 == 1 {
                debugLog("pointer drifted during a slide, put it back (\(snapBacks) times so far)")
            }
        }
    }

    static func slideEnded() {
        guard lockedAt != nil else { return }
        lockedAt = nil
        _ = CGAssociateMouseAndMouseCursorPosition(1)       // 1 = reconnect
        debugLog("pointer released")
    }
}
