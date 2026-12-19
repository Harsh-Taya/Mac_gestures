// SystemHUD.swift
// Shows macOS's own volume / brightness popup (the one the keyboard keys show).
//
// There's no public API for this popup, and setting the volume or brightness in code
// doesn't show it. So this asks Apple's private OSD framework's OSDManager to show it
// directly, at our exact level. If the framework isn't there, the app just skips the popup.

import Foundation
import CoreGraphics
import ObjectiveC

enum SystemHUD {
    // Picture codes OSDManager understands
    private enum Picture: Int64 {
        case brightness = 1
        case volume = 3
        case muted = 4
    }

    private typealias SharedFn = @convention(c) (AnyObject, Selector) -> Unmanaged<AnyObject>?
    private typealias ShowFn = @convention(c) (AnyObject, Selector, Int64, UInt32, UInt32,
                                               UInt32, UInt32, UInt32, Bool) -> Void

    private static let showSelector = NSSelectorFromString(
        "showImage:onDisplayID:priority:msecUntilFade:filledChiclets:totalChiclets:locked:")
    private static var manager: AnyObject?
    private static var showFn: ShowFn?

    static func load() {
        guard Config.showVolumeHUD || Config.showBrightnessHUD else { return }
        let sharedSelector = NSSelectorFromString("sharedManager")
        guard dlopen("/System/Library/PrivateFrameworks/OSD.framework/OSD", RTLD_NOW) != nil,
              let cls: AnyClass = NSClassFromString("OSDManager"),
              let sharedMethod = class_getClassMethod(cls, sharedSelector),
              let showMethod = class_getInstanceMethod(cls, showSelector) else {
            print("The system volume/brightness popup isn't available on this Mac (OSD framework not found).")
            return
        }
        let shared = unsafeBitCast(method_getImplementation(sharedMethod), to: SharedFn.self)
        guard let obj = shared(cls as AnyObject, sharedSelector)?.takeUnretainedValue() else {
            print("The system volume/brightness popup isn't available (no OSDManager).")
            return
        }
        manager = obj
        showFn = unsafeBitCast(method_getImplementation(showMethod), to: ShowFn.self)
        debugLog("system popup ready")
    }

    // Call on the main thread
    static func show(_ control: Control, _ v: Float) {
        guard let m = manager, let show = showFn else { return }
        let picture: Picture
        let display: CGDirectDisplayID
        switch control {
        case .volume:
            guard Config.showVolumeHUD else { return }
            picture = v <= 0 ? .muted : .volume
            display = CGMainDisplayID()
        case .brightness:
            guard Config.showBrightnessHUD else { return }
            picture = .brightness
            display = Brightness.builtInDisplay() ?? CGMainDisplayID()
        }
        let filled = UInt32((max(0, min(1, v)) * 100).rounded())
        // priority 0x1F4 and 1000 ms fade are the values the system itself uses
        show(m, showSelector, picture.rawValue, display, 0x1F4, 1000, filled, 100, false)
    }
}
