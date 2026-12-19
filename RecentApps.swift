// RecentApps.swift
// Keeps the open apps in most-recently-used order, like Cmd+Tab does,
// with the app you're in right now always first.

import Cocoa
import ApplicationServices

enum RecentApps {
    private static var order: [pid_t] = []     // most recent first

    // Start watching which app comes to the front
    static func start() {
        if let front = NSWorkspace.shared.frontmostApplication {
            order = [front.processIdentifier]
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            moveToFront(app.processIdentifier)
        }
    }

    // Normal apps (the ones with a Dock icon): the current app first, then most recently used.
    // Apps still running with every window closed are left out (unless that setting is off).
    static func list() -> [NSRunningApplication] {
        let current = currentApp()
        if let pid = current { moveToFront(pid) }

        let withWindows = Config.switcherOnlyAppsWithWindows ? appsWithWindows() : nil
        let apps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && !$0.isTerminated }
            .filter { app in
                guard let open = withWindows else { return true }
                return open.contains(app.processIdentifier) || app.processIdentifier == current
            }

        func rank(_ app: NSRunningApplication) -> Int {
            order.firstIndex(of: app.processIdentifier) ?? Int.max
        }
        let sorted = apps.enumerated()
            .sorted { a, b in
                let ra = rank(a.element), rb = rank(b.element)
                return ra != rb ? ra < rb : a.offset < b.offset
            }
            .map { $0.element }

        if Config.debug {
            let byMacOS = NSWorkspace.shared.frontmostApplication?.localizedName ?? "?"
            let names = sorted.prefix(5).map { $0.localizedName ?? "?" }.joined(separator: ", ")
            debugLog("switcher order: \(names)… (current app by top window: \(current.flatMap(name) ?? "?"), macOS says: \(byMacOS))")
            if let open = withWindows {
                let left = NSWorkspace.shared.runningApplications
                    .filter { $0.activationPolicy == .regular && !open.contains($0.processIdentifier) }
                    .compactMap { $0.localizedName }
                if !left.isEmpty { debugLog("left out (no open windows): \(left.joined(separator: ", "))") }
            }
        }
        return sorted
    }

    // The app you're in: the owner of the topmost normal window on screen.
    // This matches what you see, even if macOS's "frontmost app" lags behind after a switch.
    static func currentApp() -> pid_t? {
        let me = ProcessInfo.processInfo.processIdentifier
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        if let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] {
            for w in windows {                               // listed front to back
                guard (w[kCGWindowLayer as String] as? Int) == 0,
                      let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid != me,
                      (w[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                      let bounds = w[kCGWindowBounds as String] as? [String: Any],
                      (bounds["Width"] as? Double ?? 0) > 100,
                      (bounds["Height"] as? Double ?? 0) > 100,
                      NSRunningApplication(processIdentifier: pid)?.activationPolicy == .regular
                else { continue }
                return pid
            }
        }
        return NSWorkspace.shared.frontmostApplication?.processIdentifier
    }

    // Apps that have at least one real open window.
    // Some apps keep a closed window around, just hidden, so "macOS lists a window" isn't enough:
    //   1. a window counts if it's placed on one of your desktops (this one, another one, or full screen)
    //   2. otherwise, ask the app through Accessibility; that also catches minimised windows
    private static func appsWithWindows() -> Set<pid_t> {
        let options: CGWindowListOption = [.optionAll, .excludeDesktopElements]
        guard let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        var pids = Set<pid_t>()
        var candidates = Set<pid_t>()
        for w in windows {
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  let pid = w[kCGWindowOwnerPID as String] as? pid_t,
                  let number = w[kCGWindowNumber as String] as? Int,
                  (w[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let bounds = w[kCGWindowBounds as String] as? [String: Any],
                  (bounds["Width"] as? Double ?? 0) > 100,
                  (bounds["Height"] as? Double ?? 0) > 100
            else { continue }
            if pids.contains(pid) { continue }
            candidates.insert(pid)
            let onScreen = (w[kCGWindowIsOnscreen as String] as? Bool) ?? false
            if onScreen || Spaces.isOnADesktop(windowID: number) {
                pids.insert(pid)
            }
        }
        // Minimised windows aren't on a desktop; Accessibility still lists them
        if AXIsProcessTrusted() {
            for pid in candidates.subtracting(pids) where hasAccessibilityWindow(pid) {
                pids.insert(pid)
            }
        }
        return pids
    }

    private static func hasAccessibilityWindow(_ pid: pid_t) -> Bool {
        let app = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement] else { return false }
        return !windows.isEmpty
    }

    private static func moveToFront(_ pid: pid_t) {
        order.removeAll { $0 == pid }
        order.insert(pid, at: 0)
    }

    private static func name(_ pid: pid_t) -> String? {
        NSRunningApplication(processIdentifier: pid)?.localizedName
    }
}

// Which desktop (Space) a window is on. macOS has no public way to ask this, so it uses the
// private SkyLight functions that window managers use. If they're missing, it answers "no"
// and the Accessibility check is used instead.
private enum Spaces {
    private typealias MainConnectionFn = @convention(c) () -> Int32
    private typealias SpacesForWindowsFn = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?

    private static let functions: (MainConnectionFn, SpacesForWindowsFn)? = {
        let everywhere = UnsafeMutableRawPointer(bitPattern: -2)    // search every loaded library
        guard let conn = dlsym(everywhere, "CGSMainConnectionID"),
              let spaces = dlsym(everywhere, "CGSCopySpacesForWindows") else { return nil }
        return (unsafeBitCast(conn, to: MainConnectionFn.self),
                unsafeBitCast(spaces, to: SpacesForWindowsFn.self))
    }()

    static func isOnADesktop(windowID: Int) -> Bool {
        guard let fns = functions else { return false }
        let (mainConnection, spacesForWindows) = fns
        let allSpaces: Int32 = 0x7
        let ids = [NSNumber(value: windowID)] as CFArray
        guard let result = spacesForWindows(mainConnection(), allSpaces, ids)?.takeRetainedValue() else {
            return false
        }
        return CFArrayGetCount(result) > 0
    }
}
