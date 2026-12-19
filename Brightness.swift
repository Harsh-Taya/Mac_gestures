// Brightness.swift
// Reads and sets the built-in screen's brightness through Apple's private DisplayServices framework.

import Foundation
import CoreGraphics

enum Brightness {
    private static var getFn: DSGetBrightnessFn?
    private static var setFn: DSSetBrightnessFn?

    static func load() {
        let path = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"
        guard let lib = dlopen(path, RTLD_NOW),
              let g = dlsym(lib, "DisplayServicesGetBrightness"),
              let s = dlsym(lib, "DisplayServicesSetBrightness") else {
            print("Brightness control isn't available on this Mac (DisplayServices not found).")
            return
        }
        getFn = unsafeBitCast(g, to: DSGetBrightnessFn.self)
        setFn = unsafeBitCast(s, to: DSSetBrightnessFn.self)
        debugLog("brightness control loaded")
    }

    // The Mac's own screen. Looked up each time, so plugging in a monitor doesn't confuse it.
    static func builtInDisplay() -> CGDirectDisplayID? {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return nil }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        var found: UInt32 = 0
        guard CGGetOnlineDisplayList(count, &ids, &found) == .success else { return nil }
        return ids.prefix(Int(found)).first { CGDisplayIsBuiltin($0) != 0 }
    }

    // 0...1, or nil if there's no built-in screen (or the lid is closed)
    static func get() -> Float? {
        guard let f = getFn, let display = builtInDisplay() else { return nil }
        var b: Float = 0
        return f(display, &b) == 0 ? b : nil
    }

    static func set(_ v: Float) {
        guard let f = setFn, let display = builtInDisplay() else { return }
        let err = f(display, v)
        if err != 0 { print("Could not set brightness (error \(err))") }
    }
}
