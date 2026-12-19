// Corners.swift
// Double-tap a corner of the trackpad to run an action (open an app, turn MacGestures on/off).
// What each corner does is chosen in the control panel and saved in Prefs.

import Cocoa

enum Corner: String, CaseIterable, Codable {
    case topLeft, topRight, bottomLeft, bottomRight

    var title: String {
        switch self {
        case .topLeft: return "Top left"
        case .topRight: return "Top right"
        case .bottomLeft: return "Bottom left"
        case .bottomRight: return "Bottom right"
        }
    }

    var symbol: String {
        switch self {
        case .topLeft: return "arrow.up.left"
        case .topRight: return "arrow.up.right"
        case .bottomLeft: return "arrow.down.left"
        case .bottomRight: return "arrow.down.right"
        }
    }

    // Which corner (if any) a touch at x, y (0...1, y = 0 at the bottom) is in
    static func at(x: Float, y: Float) -> Corner? {
        let c = Config.cornerSize
        let left = x <= c, right = x >= 1 - c
        let bottom = y <= c, top = y >= 1 - c
        if top && left { return .topLeft }
        if top && right { return .topRight }
        if bottom && left { return .bottomLeft }
        if bottom && right { return .bottomRight }
        return nil
    }
}

enum CornerAction: Codable, Equatable {
    case nothing
    case toggleGestures
    case openApp(name: String, bundleID: String?, path: String?)

    var title: String {
        switch self {
        case .nothing: return "Nothing"
        case .toggleGestures: return "Turn MacGestures on/off"
        case .openApp(let name, _, _): return "Open \(name)"
        }
    }

    static let safari = CornerAction.openApp(name: "Safari", bundleID: "com.apple.Safari", path: nil)
    static let terminal = CornerAction.openApp(name: "Terminal", bundleID: "com.apple.Terminal", path: nil)
    static let claude = CornerAction.openApp(name: "Claude", bundleID: "com.anthropic.claudefordesktop", path: nil)

    static let defaults: [Corner: CornerAction] = [
        .topLeft: .terminal,
        .topRight: .safari,
        .bottomRight: .claude,
        .bottomLeft: .toggleGestures,
    ]
}

// MARK: - Spotting double taps (trackpad thread only)

enum CornerTaps {
    private static var finger: Int32 = -1          // finger being watched
    private static var inActiveCorner = false      // it landed in a corner that has an action
    private static var startTime: Double = 0
    private static var startX: Float = 0
    private static var startY: Float = 0
    private static var moved: Float = 0            // furthest distance from where it landed
    private static var blocked = false             // a second finger came down: ignore until all lift
    private static var lastTapCorner: Corner? = nil
    private static var lastTapTime: Double = 0

    // One finger is on the pad at x, y
    static func touch(_ id: Int32, _ x: Float, _ y: Float) {
        if blocked { return }
        if id != finger {
            if inActiveCorner { ClickGuard.cornerTouchEnded(wasTap: false) }   // a different finger now
            finger = id
            startTime = CFAbsoluteTimeGetCurrent()
            startX = x
            startY = y
            moved = 0
            if let corner = Corner.at(x: x, y: y), Prefs.live.tapCorners.contains(corner) {
                inActiveCorner = true
                ClickGuard.cornerTouchBegan()
            } else {
                inActiveCorner = false
            }
        } else {
            moved = max(moved, max(abs(x - startX), abs(y - startY)))
            if inActiveCorner && moved > Config.tapMaxMove {
                inActiveCorner = false                  // it's a slide, not a tap
                ClickGuard.cornerTouchEnded(wasTap: false)
            }
        }
    }

    // The finger lifted: was it a quick, still tap in a corner? Two in a row = double tap.
    static func lifted() {
        blocked = false
        guard finger != -1 else { return }
        finger = -1

        let now = CFAbsoluteTimeGetCurrent()
        let isTap = now - startTime <= Config.tapMaxDuration && moved <= Config.tapMaxMove
        let wasInActiveCorner = inActiveCorner
        inActiveCorner = false
        if wasInActiveCorner { ClickGuard.cornerTouchEnded(wasTap: isTap) }

        guard isTap, wasInActiveCorner, let corner = Corner.at(x: startX, y: startY) else {
            lastTapCorner = nil
            return
        }
        if lastTapCorner == corner && now - lastTapTime <= Config.doubleTapWindow {
            lastTapCorner = nil
            ClickGuard.doubleTapFired()
            DispatchQueue.main.async { CornerActions.run(corner) }
        } else {
            lastTapCorner = corner
            lastTapTime = now
        }
    }

    // More than one finger: not a corner tap (a two-finger tap is a right-click)
    static func cancel() {
        if inActiveCorner { ClickGuard.cornerTouchEnded(wasTap: false) }
        inActiveCorner = false
        finger = -1
        blocked = true
        lastTapCorner = nil
    }
}

// MARK: - Running the action (main thread)

@MainActor enum CornerActions {
    static func run(_ corner: Corner) {
        let prefs = Prefs.shared
        let action = prefs.corners[corner] ?? .nothing
        debugLog("double tap \(corner.title): \(action.title)")

        switch action {
        case .nothing:
            break
        case .toggleGestures:
            prefs.enabled.toggle()
            Toast.show(prefs.enabled ? "MacGestures on" : "MacGestures off",
                       symbol: prefs.enabled ? "hand.point.up.left.fill" : "hand.raised.slash.fill")
        case .openApp(let name, let bundleID, let path):
            guard prefs.enabled else { return }          // everything but on/off is paused while off
            guard let url = appURL(name: name, bundleID: bundleID, path: path) else {
                Toast.show("Can't find \(name)", symbol: "questionmark.app")
                return
            }
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: config, completionHandler: nil)
        }
    }

    // Find the app: by its ID first, then the exact place it was chosen from, then by name
    static func appURL(name: String, bundleID: String?, path: String?) -> URL? {
        if let id = bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            return url
        }
        if let p = path, FileManager.default.fileExists(atPath: p) {
            return URL(fileURLWithPath: p)
        }
        let folders = ["/Applications", "/System/Applications", "/System/Applications/Utilities",
                       NSHomeDirectory() + "/Applications"]
        for folder in folders {
            let candidate = folder + "/" + name + ".app"
            if FileManager.default.fileExists(atPath: candidate) { return URL(fileURLWithPath: candidate) }
        }
        return nil
    }
}
