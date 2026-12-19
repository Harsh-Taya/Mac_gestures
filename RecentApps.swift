// RecentApps.swift
// Keeps the open apps in most-recently-used order, like Cmd+Tab does,
// with the app you're in right now always first.

import Cocoa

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

    // Normal apps (the ones with a Dock icon): the current app first, then most recently used
    static func list() -> [NSRunningApplication] {
        let current = currentApp()
        if let pid = current { moveToFront(pid) }

        let apps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && !$0.isTerminated }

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
        }
        return sorted
    }

    // The app you're in: the owner of the topmost normal window on screen.
    // This matches what you see, even if macOS's "frontmost app" lags behind after a switch.
    private static func currentApp() -> pid_t? {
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

    private static func moveToFront(_ pid: pid_t) {
        order.removeAll { $0 == pid }
        order.insert(pid, at: 0)
    }

    private static func name(_ pid: pid_t) -> String? {
        NSRunningApplication(processIdentifier: pid)?.localizedName
    }
}
