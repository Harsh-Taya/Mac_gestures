// WindowPreviews.swift
// Pictures of each app's main window for the switcher cards (ScreenCaptureKit, public API).
// Needs Screen Recording permission; without it, cards show the app icon instead.
//
// Goal: every app has a picture, even ones you haven't switched to, without costing much battery.
//   - The app you're in is photographed shortly after you switch to it, then every few seconds.
//   - A slow background sweep photographs other apps that have no picture yet, or an old one.
//   - At startup, and when the switcher opens, apps with no picture at all are photographed.
//   - Nothing is photographed while you're away from the Mac (no input for a minute).
//
// Some apps (Safari, for one) stop drawing the covered parts of a window, so a picture of a
// covered window can come out black or half black. Those pictures are thrown away, and the
// last good one is kept.

import Cocoa
import ScreenCaptureKit

@MainActor enum WindowPreviews {
    private struct Shot {
        let image: NSImage
        let taken: Date
    }

    private static var shots: [pid_t: Shot] = [:]           // last good picture of each app
    private static var inFlight = Set<pid_t>()               // being photographed right now
    private static var blankAt: [pid_t: Date] = [:]          // last time an app's picture came out black
    private static let maxPreviewWidth: CGFloat = 1200       // pixels: about 2x the front card's width

    static func cached(_ pid: pid_t) -> NSImage? { shots[pid]?.image }

    // Told about every new good picture (the switcher uses it to paint cards ahead of time)
    static var onNewPicture: (@MainActor (pid_t, NSImage) -> Void)?

    static func start() {
        guard Config.switcherLivePreviews else { return }
        if !CGPreflightScreenCaptureAccess() {
            print("Live previews in the app switcher need Screen Recording permission:")
            print("  System Settings > Privacy & Security > Screen & System Audio Recording.")
            print("  Until then, the cards show app icons.")
            CGRequestScreenCaptureAccess()
        }

        // Every picture makes macOS show its screen-recording dot in the menu bar for a while.
        // In this mode pictures are taken once at startup (so even the first switcher has them),
        // then only around the switcher (see Switcher.open and Switcher.finish).
        if Config.previewsOnlyWhenSwitcherOpens {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                sweep(limit: 100, onlyMissing: true)
            }
            return
        }

        // Shortly after you switch to an app (once its window has come to the front)
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { _ in
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 800_000_000)
                captureCurrentApp()
            }
        }

        // Every few seconds: the app you're in
        Timer.scheduledTimer(withTimeInterval: Config.previewRefreshInterval, repeats: true) { _ in
            Task { @MainActor in
                if !userIsAway { captureCurrentApp() }
            }
        }

        // Every so often: a few other apps with no picture or an old one
        Timer.scheduledTimer(withTimeInterval: Config.previewSweepInterval, repeats: true) { _ in
            Task { @MainActor in
                if !userIsAway { sweep(limit: 3) }
            }
        }

        // Soon after starting: a first picture of everything
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            sweep(limit: 100, onlyMissing: true)
        }
    }

    // Photograph the app you're in (its window is in front, so it's fully drawn)
    static func captureCurrentApp() {
        guard let pid = RecentApps.currentApp() else { return }
        capture(pids: [pid])
    }

    // Photograph apps that have no picture (and, unless onlyMissing, ones whose picture is old).
    // only: limit it to these apps (e.g. the ones in the switcher). Apps whose last picture came
    // out black (closed or covered window) aren't retried for a while.
    static func sweep(limit: Int, onlyMissing: Bool = false, only: [pid_t]? = nil,
                      onImage: (@MainActor (pid_t, NSImage) -> Void)? = nil) {
        let now = Date()
        let pids = (only ?? NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && !$0.isTerminated }
            .map { $0.processIdentifier })
            .filter { pid in
                guard let failed = blankAt[pid] else { return true }
                return now.timeIntervalSince(failed) > Config.previewMaxAge
            }
        let missing = pids.filter { shots[$0] == nil }
        let old = onlyMissing ? [] : pids.filter {
            guard let shot = shots[$0] else { return false }
            return now.timeIntervalSince(shot.taken) > Config.previewMaxAge
        }
        let todo = Array((missing + old).prefix(limit))
        if !todo.isEmpty { capture(pids: todo, onImage: onImage) }
    }

    // True if there's been no keyboard, trackpad or mouse input for a while
    private static var userIsAway: Bool {
        guard let anyInput = CGEventType(rawValue: UInt32.max) else { return false }
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
        return idle > Config.previewPauseWhenIdle
    }

    // Captures the apps in the order given. Each good picture is saved and handed to onImage.
    static func capture(pids: [pid_t], onImage: (@MainActor (pid_t, NSImage) -> Void)? = nil) {
        guard Config.switcherLivePreviews else { return }
        guard #available(macOS 14.0, *) else { return }
        guard CGPreflightScreenCaptureAccess() else {
            debugLog("no Screen Recording permission: cards show app icons")
            return
        }
        let todo = pids.filter { !inFlight.contains($0) }
        guard !todo.isEmpty else { return }
        todo.forEach { inFlight.insert($0) }

        Task { @MainActor in
            defer { todo.forEach { inFlight.remove($0) } }
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
                for pid in todo {
                    guard let window = mainWindow(of: pid, in: content.windows) else { continue }
                    let appName = window.owningApplication?.applicationName ?? "?"

                    // Sharp enough for a big card on a Retina screen (about 2 pixels per point),
                    // but capped so pictures stay quick to take and light on memory.
                    let config = SCStreamConfiguration()
                    let pixelsPerPoint = NSScreen.main?.backingScaleFactor ?? 2
                    let fullWidth = window.frame.width * pixelsPerPoint
                    let scale = min(1.0, maxPreviewWidth / max(fullWidth, 1))
                    config.width = max(1, Int(fullWidth * scale))
                    config.height = max(1, Int(window.frame.height * pixelsPerPoint * scale))
                    config.captureResolution = .best
                    config.showsCursor = false

                    let filter = SCContentFilter(desktopIndependentWindow: window)
                    guard let cg = try? await SCScreenshotManager.captureImage(contentFilter: filter,
                                                                              configuration: config) else { continue }
                    guard looksComplete(cg) else {
                        blankAt[pid] = Date()
                        debugLog("picture of \(appName) came out (partly) black, keeping the last good one")
                        continue
                    }
                    blankAt[pid] = nil
                    let image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
                    shots[pid] = Shot(image: image, taken: Date())
                    debugLog("got a picture of \(appName) (\(cg.width)x\(cg.height))")
                    onImage?(pid, image)
                    onNewPicture?(pid, image)
                }
            } catch {
                debugLog("couldn't list windows for previews: \(error.localizedDescription)")
            }
        }
    }

    // The app's biggest normal window, preferring one that's currently on screen
    @available(macOS 14.0, *)
    private static func mainWindow(of pid: pid_t, in windows: [SCWindow]) -> SCWindow? {
        let mine = windows.filter {
            $0.owningApplication?.processID == pid && $0.windowLayer == 0 &&
            $0.frame.width >= 120 && $0.frame.height >= 80
        }
        let area: (SCWindow) -> CGFloat = { $0.frame.width * $0.frame.height }
        return mine.filter { $0.isOnScreen }.max { area($0) < area($1) }
            ?? mine.max { area($0) < area($1) }
    }

    // False if a quarter or more of the picture is pure black (or empty): a window that wasn't
    // fully drawn. Normal dark-mode windows are dark grey, not pure black, so they pass.
    private static func looksComplete(_ image: CGImage) -> Bool {
        let side = 8
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let ctx = CGContext(data: buffer.baseAddress, width: side, height: side,
                                      bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return true }
        var blackCells = 0
        for i in stride(from: 0, to: pixels.count, by: 4)
        where max(pixels[i], pixels[i + 1], pixels[i + 2]) <= 6 {
            blackCells += 1
        }
        return blackCells < (side * side) / 4
    }
}
