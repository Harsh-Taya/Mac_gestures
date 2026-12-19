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

        // Keep the list of apps with open windows ready in the background, so the switcher never
        // waits for it: now, every 10 seconds while you're using the Mac, after you switch apps
        // or desktops, and when a finger lands on the bottom edge (see Trackpad.swift).
        guard Config.switcherOnlyAppsWithWindows else { return }
        refreshOpenApps()
        Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { _ in
            guard let anyInput = CGEventType(rawValue: UInt32.max) else { return }
            let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
            if idle < Config.previewPauseWhenIdle { refreshOpenApps() }
        }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification,
                     NSWorkspace.didActivateApplicationNotification,
                     NSWorkspace.didTerminateApplicationNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { refreshOpenApps() }
            }
        }
    }

    // MARK: Apps with open windows, kept ready in the background

    private static let checkQueue = DispatchQueue(label: "macgestures.windowcheck", qos: .userInitiated)
    private static let cacheLock = NSLock()
    private static var cachedOpenApps: Set<pid_t>? = nil
    private static var cachedAt = Date.distantPast
    private static var refreshQueued = false

    // Recheck in the background (safe to call from any thread, as often as you like)
    static func refreshOpenApps() {
        guard Config.switcherOnlyAppsWithWindows else { return }
        cacheLock.lock()
        if refreshQueued { cacheLock.unlock(); return }
        refreshQueued = true
        cacheLock.unlock()

        checkQueue.async {
            cacheLock.lock(); refreshQueued = false; cacheLock.unlock()
            let started = Date()
            let open = appsWithWindows()
            cacheLock.lock()
            cachedOpenApps = open
            cachedAt = Date()
            cacheLock.unlock()
            debugLog(String(format: "window check done in the background in %.0f ms", Date().timeIntervalSince(started) * 1000))
        }
    }

    // The latest answer, ready instantly. Only if there's none at all (just started) does it wait.
    private static func openAppsNow() -> Set<pid_t> {
        cacheLock.lock()
        let cached = cachedOpenApps
        let age = Date().timeIntervalSince(cachedAt)
        cacheLock.unlock()
        if let c = cached {
            if age > 2 { refreshOpenApps() }           // freshen it for next time
            return c.union(appsVisibleNow())           // plus anything that just appeared on screen
        }
        return checkQueue.sync { appsWithWindows() }
    }

    // Apps with a window visible on screen right now (quick: no questions to other apps)
    private static func appsVisibleNow() -> Set<pid_t> {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return [] }
        var pids = Set<pid_t>()
        for w in windows where (w[kCGWindowLayer as String] as? Int) == 0 {
            if let pid = w[kCGWindowOwnerPID as String] as? pid_t { pids.insert(pid) }
        }
        return pids
    }

    // Normal apps (the ones with a Dock icon): the current app first, then most recently used.
    // Apps still running with every window closed are left out (unless that setting is off).
    static func list() -> [NSRunningApplication] {
        let current = currentApp()
        if let pid = current { moveToFront(pid) }

        let withWindows = Config.switcherOnlyAppsWithWindows ? openAppsNow() : nil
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

    // Windows known to be closed (kept hidden by their app). Learned while their desktop was in
    // view: the window wasn't visible there and its app reported no windows through Accessibility.
    // Forgotten as soon as the window shows up on screen again. Only used on checkQueue.
    private static var closedWindows = Set<Int>()

    // Apps that have at least one real open window.
    // Some apps keep a closed window around, just hidden, so "macOS lists a window" isn't enough:
    //   1. visible on screen right now                          -> open
    //   2. on another desktop (or full screen), unless it's
    //      a window already known to be closed                  -> open
    //   3. on your current desktop but not visible: minimised or closed-and-hidden, so ask the app
    //      through Accessibility. Apps list minimised windows there, not closed ones. Windows of
    //      apps that say "no windows" are remembered as closed, for when you're on another desktop.
    // Runs on checkQueue only. Only real apps (with a Dock icon) are checked: system helpers
    // never appear in the switcher, so asking them would only waste time.
    private static func appsWithWindows() -> Set<pid_t> {
        let options: CGWindowListOption = [.optionAll, .excludeDesktopElements]
        guard let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        let realApps = Set(NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .map { $0.processIdentifier })
        struct Candidate { let pid: pid_t; let id: Int; let onScreen: Bool }
        var candidates: [Candidate] = []
        for w in windows {
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  let pid = w[kCGWindowOwnerPID as String] as? pid_t, realApps.contains(pid),
                  let id = w[kCGWindowNumber as String] as? Int,
                  (w[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let bounds = w[kCGWindowBounds as String] as? [String: Any],
                  (bounds["Width"] as? Double ?? 0) > 100,
                  (bounds["Height"] as? Double ?? 0) > 100
            else { continue }
            let onScreen = (w[kCGWindowIsOnscreen as String] as? Bool) ?? false
            candidates.append(Candidate(pid: pid, id: id, onScreen: onScreen))
        }
        closedWindows.formIntersection(candidates.map { $0.id })    // forget windows that are gone

        var open = Set<pid_t>()
        // 1. Visible now (and no longer closed, if it was)
        for c in candidates where c.onScreen {
            open.insert(c.pid)
            closedWindows.remove(c.id)
        }

        // 2. On another desktop. The desktops you're looking at are the ones visible windows are on.
        let visibleDesktops = Spaces.of(windowIDs: candidates.filter { $0.onScreen }.map { $0.id })
        if Config.debug {
            debugLog("window check: \(candidates.count) windows, \(open.count) apps visible, desktops in view: \(visibleDesktops.sorted()), known closed: \(closedWindows.count)")
        }
        var hiddenHere: [pid_t: [Int]] = [:]        // not visible, on a desktop in view (or none)
        for c in candidates where !c.onScreen {
            let desktops = Spaces.of(windowIDs: [c.id])
            let elsewhere = !desktops.isEmpty && !visibleDesktops.isEmpty && desktops.isDisjoint(with: visibleDesktops)
            if elsewhere {
                if closedWindows.contains(c.id) {
                    debugLog("  \(name(c.pid) ?? "?"): window \(c.id) on desktop \(desktops.sorted()) -> known closed")
                } else if !open.contains(c.pid) {
                    open.insert(c.pid)
                    debugLog("  \(name(c.pid) ?? "?"): window \(c.id) on desktop \(desktops.sorted()) -> another desktop, open")
                }
            } else {
                hiddenHere[c.pid, default: []].append(c.id)
            }
        }

        // 3. Ask those apps directly, unless all their hidden windows are already known to be closed
        if AXIsProcessTrusted() {
            for (pid, ids) in hiddenHere where !open.contains(pid) {
                if ids.allSatisfy({ closedWindows.contains($0) }) { continue }
                let has = hasAccessibilityWindow(pid)
                if has {
                    open.insert(pid)
                } else {
                    closedWindows.formUnion(ids)     // remember: these are closed
                }
                debugLog("  \(name(pid) ?? "?"): \(ids.count) hidden window(s) here, Accessibility says \(has ? "it has a window -> open" : "no windows -> closed")")
            }
        } else {
            debugLog("  no Accessibility permission: can't tell minimised from closed")
        }
        return open
    }

    // Does the app report any window (open or minimised) through Accessibility?
    // Each question gives up after a quarter of a second, so a slow app can't freeze the ring.
    private static func hasAccessibilityWindow(_ pid: pid_t) -> Bool {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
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
// private SkyLight functions that window managers use. If they're missing, it answers
// "unknown" and the Accessibility check is used instead.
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

    // The desktops (Spaces) the given windows are on, as IDs. Empty if unknown.
    static func of(windowIDs: [Int]) -> Set<UInt64> {
        guard !windowIDs.isEmpty, let fns = functions else { return [] }
        let (mainConnection, spacesForWindows) = fns
        let allSpaces: Int32 = 0x7
        let ids = windowIDs.map { NSNumber(value: $0) } as CFArray
        guard let result = spacesForWindows(mainConnection(), allSpaces, ids)?.takeRetainedValue(),
              let numbers = result as? [NSNumber] else { return [] }
        return Set(numbers.map { $0.uint64Value })
    }
}
