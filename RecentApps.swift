// RecentApps.swift
// Keeps the open apps in most-recently-used order, like Cmd+Tab does.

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
            let pid = app.processIdentifier
            order.removeAll { $0 == pid }
            order.insert(pid, at: 0)
        }
    }

    // Normal apps (the ones with a Dock icon), front app first, then most recently used
    static func list() -> [NSRunningApplication] {
        let apps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && !$0.isTerminated }

        func rank(_ app: NSRunningApplication) -> Int {
            order.firstIndex(of: app.processIdentifier) ?? Int.max
        }
        var sorted = apps.enumerated()
            .sorted { a, b in
                let ra = rank(a.element), rb = rank(b.element)
                return ra != rb ? ra < rb : a.offset < b.offset
            }
            .map { $0.element }

        if let front = NSWorkspace.shared.frontmostApplication,
           let i = sorted.firstIndex(of: front), i != 0 {
            sorted.remove(at: i)
            sorted.insert(front, at: 0)
        }
        return sorted
    }
}
