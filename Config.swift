// Config.swift
// Settings you can tweak, plus two tiny helpers used everywhere.

import Foundation

enum Config {
    static let edgeWidth: Float = 0.08              // each edge strip is the outer 8% of the pad
    static let volumeSensitivity: Float = 1.0       // full pad height = 100% change (negative flips direction)
    static let brightnessSensitivity: Float = 1.0
    static let minBrightness: Float = 0.03          // never go fully dark (0 can turn the screen off)
    static let fingerSmoothing: Float = 0.35        // 0...1: lower = smoother but slightly laggier
    static let minStep: Float = 0.002               // skip changes smaller than 0.2%
    static let showVolumeHUD = true                 // show macOS's own volume popup during right-edge slides
    static let showBrightnessHUD = true             // show macOS's own brightness popup during left-edge slides
    static let freezePointerDuringSlides = true     // keep the pointer still while you slide on an edge

    // App switcher (slide sideways along the bottom edge)
    static let bottomEdgeHeight: Float = 0.10       // the bottom strip is the lowest 10% of the pad
    static let switcherStartDistance: Float = 0.03  // how far the finger must move before deciding
    static let switcherStepWidth: Float = 0.07      // slide this much of the pad's width to move one app (smaller = faster)
    static let switcherDirection: Float = -1        // -1: drag the globe like a page; 1: the opposite
    static let switcherLivePreviews = true          // window previews (needs Screen Recording permission)
    static let switcherBlurBackground = true        // blur the whole screen behind the globe
    static let switcherCurvedCards = true           // bend the cards around the globe (false = flat)

    // Run with  ./MacGestures --debug  to print what the app sees and does
    static let debug = CommandLine.arguments.contains("--debug")
}

func debugLog(_ message: String) {
    if Config.debug { print("[debug] " + message) }
}

func pct(_ v: Float) -> String { "\(Int((v * 100).rounded()))%" }
