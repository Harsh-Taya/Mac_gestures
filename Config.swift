// Config.swift
// Settings you can tweak, plus two tiny helpers used everywhere.

import Foundation

enum Config {
    static let edgeWidth: Float = 0.08              // each edge strip is the outer 8% of the pad
    static let volumeSensitivity: Float = 1.0       // full pad height = 100% change at speed 1x (negative flips direction)
    static let brightnessSensitivity: Float = 1.0   // (the speed itself is set in the control panel)
    static let minBrightness: Float = 0.03          // never go fully dark (0 can turn the screen off)
    static let fingerSmoothing: Float = 0.35        // 0...1: lower = smoother but slightly laggier
    static let slideStartDistance: Float = 0.02     // an edge touch must move this far before the level changes
                                                    // (so taps and corner double taps never nudge it)
    static let ignoreEdgesAfterTyping: Double = 0.8 // ignore edge and bottom slides this many seconds after a key
                                                    // press, when palms tend to brush the trackpad (0 = off)
    static let maxTouchSize: Float = 1.05           // left/right edges: ignore touches heavier than this (palms); 0 = off
    static let maxTouchLength: Float = 13           // left/right edges: ignore touches longer than this (palms); 0 = off
                                                    // Measured on this Mac: fingers 0.24-0.86 / 7-9.6 long,
                                                    // palm 1.19 / 15.9 long. --debug shows each touch's numbers.
    static let minStep: Float = 0.002               // skip changes smaller than 0.2%
    static let showVolumeHUD = true                 // show macOS's own volume popup during right-edge slides
    static let showBrightnessHUD = true             // show macOS's own brightness popup during left-edge slides
    static let freezePointerDuringSlides = true     // keep the pointer still while you slide on an edge

    // App switcher (slide sideways along the bottom edge)
    static let bottomEdgeHeight: Float = 0.10       // the bottom strip is the lowest 10% of the pad
    static let switcherStartDistance: Float = 0.03  // how far the finger must move before deciding
    static let switcherStepWidth: Float = 0.07      // pad width per app at speed 1x (speed is set in the control panel)
    static let switcherDirection: Float = -1        // -1: drag the globe like a page; 1: the opposite
    static let switcherLivePreviews = true          // window previews (needs Screen Recording permission)
    static let previewsOnlyWhenSwitcherOpens = true // take pictures only when the switcher opens, so macOS's
                                                    // screen-recording dot only shows then (false = keep fresher)
    static let switcherOnlyAppsWithWindows = true   // hide apps whose windows you've all closed
    static let previewRefreshInterval: Double = 5   // seconds between pictures of the app you're in
    static let previewSweepInterval: Double = 20    // seconds between background pictures of other apps
    static let previewMaxAge: Double = 120          // a picture older than this gets retaken in the background
    static let previewPauseWhenIdle: Double = 60    // take no pictures after this many seconds without input
    static let switcherBlurBackground = true        // blur the whole screen behind the globe
    static let switcherCurvedCards = true           // bend the cards around the globe (false = flat)

    // Corner double taps
    static let cornerSize: Float = 0.15             // each corner zone is 15% of the pad's width and height
    static let tapMaxDuration: Double = 0.3         // seconds a touch may last and still count as a tap
    static let tapMaxMove: Float = 0.03             // how far a tap may wander
    static let doubleTapWindow: Double = 0.45       // max seconds between the two taps
    static let blockCornerClicks = true             // stop corner taps from also clicking (needs Accessibility)
    static let clickGuardWindow: Double = 0.3       // a click this soon after a corner tap belongs to the tap

    // Run with  ./MacGestures --debug  to print what the app sees and does
    static let debug = CommandLine.arguments.contains("--debug")
}

// In debug mode, every message is also written to debug.log in the folder you started the app
// from, so it can be read without copying it out of Terminal. A new file is started each run.
private let debugFile: FileHandle? = {
    guard Config.debug else { return nil }
    let path = FileManager.default.currentDirectoryPath + "/debug.log"
    FileManager.default.createFile(atPath: path, contents: nil)
    return FileHandle(forWritingAtPath: path)
}()
private let debugFileLock = NSLock()
private let debugTime: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "HH:mm:ss.SSS"
    return f
}()

func debugLog(_ message: String) {
    guard Config.debug else { return }
    print("[debug] " + message)
    debugFileLock.lock()
    defer { debugFileLock.unlock() }
    if let data = (debugTime.string(from: Date()) + " " + message + "\n").data(using: .utf8) {
        debugFile?.write(data)
    }
}

func pct(_ v: Float) -> String { "\(Int((v * 100).rounded()))%" }
