// Switcher.swift
// The app switcher opened by sliding one finger sideways along the bottom edge:
// opens the ring of cards, turns it as the finger moves, switches app when the finger lifts.

import Cocoa

// Newest ring position from the trackpad thread (protected by lock)
private let rotationLock = NSLock()
private var pendingRotation: Double? = nil

@MainActor enum Switcher {
    private static var window: NSPanel?
    private static var ring: CardRing?
    private static var apps: [NSRunningApplication] = []
    private static var isOpen = false

    // Build the window and 3D scene ahead of time, so the first open isn't slow.
    // Every new app picture is painted into a card right away, ready for the next open.
    static func prepare() {
        if window == nil { window = makeWindow() }
        WindowPreviews.onNewPicture = { pid, image in
            guard let app = NSRunningApplication(processIdentifier: pid) else { return }
            ring?.prepare(CardInfo(pid: pid, name: app.localizedName ?? "App",
                                   icon: app.icon ?? NSImage(), preview: image))
        }
    }

    // Called from the trackpad thread as often as it likes: only the newest value reaches the screen
    nonisolated static func post(rotation r: Double) {
        rotationLock.lock()
        let alreadyQueued = (pendingRotation != nil)
        pendingRotation = r
        rotationLock.unlock()
        if alreadyQueued { return }

        DispatchQueue.main.async {
            rotationLock.lock()
            let value = pendingRotation
            pendingRotation = nil
            rotationLock.unlock()
            if let v = value { Switcher.applyRotation(v) }
        }
    }

    static func applyRotation(_ r: Double) {
        guard isOpen else { return }
        ring?.setRotation(r)
    }

    private static var openedAt = Date()

    static func open() {
        let started = Date()
        apps = RecentApps.list()
        debugLog(String(format: "switcher: listing %d apps took %.0f ms", apps.count, Date().timeIntervalSince(started) * 1000))
        guard !apps.isEmpty else { return }
        prepare()
        guard let w = window, let ring = ring else { return }

        // Cover the screen the pointer is on
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        if let s = screen?.frame { w.setFrame(s, display: false) }
        ring.fitCamera()

        ring.show(apps.map { app in
            CardInfo(pid: app.processIdentifier,
                     name: app.localizedName ?? "App",
                     icon: app.icon ?? NSImage(),
                     preview: WindowPreviews.cached(app.processIdentifier))
        })
        isOpen = true
        openedAt = Date()

        w.alphaValue = 0
        w.orderFrontRegardless()
        debugLog("switcher: window shown, visible=\(w.isVisible) onActiveSpace=\(w.isOnActiveSpace) frame=\(NSStringFromRect(w.frame)) screen=\(w.screen?.localizedName ?? "none"), open took \(Int(Date().timeIntervalSince(started) * 1000)) ms")
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            w.animator().alphaValue = 1
        }

        // A fresh picture of the app you're in (the front card). Other apps are photographed
        // after the switcher closes, so no picture-taking competes with the swipe.
        WindowPreviews.capture(pids: [apps[0].processIdentifier]) { pid, image in
            Switcher.ring?.setPreview(image, for: pid)
        }
    }

    // commit: switch to the app in front. false = just close (a second finger touched down).
    static func finish(commit: Bool) {
        guard isOpen else {
            debugLog("switcher: finger lifted, but the switcher wasn't open")
            return
        }
        isOpen = false
        debugLog(String(format: "switcher: closed after %.0f ms on screen", Date().timeIntervalSince(openedAt) * 1000))

        let index = ring?.snap() ?? 0
        let chosen: NSRunningApplication? =
            (commit && index != 0 && index < apps.count) ? apps[index] : nil

        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 120_000_000)   // let the snap finish
            hideWindow()
            if let app = chosen { activate(app) }

            // Now photograph the switcher's apps that have no picture or an old one, ready for next time
            if Config.previewsOnlyWhenSwitcherOpens {
                try? await Task.sleep(nanoseconds: 400_000_000)
                WindowPreviews.sweep(limit: 100, only: apps.map { $0.processIdentifier })
            }
        }
    }

    // MARK: Window

    // A window covering the whole screen: blurred background, 3D ring of cards on top
    private static func makeWindow() -> NSPanel {
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 1200, height: 800),
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true                      // it's only for looking at
        p.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1)
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

        let root: NSView
        if Config.switcherBlurBackground {
            let blur = NSVisualEffectView()              // blurs everything behind the window
            blur.material = .fullScreenUI
            blur.blendingMode = .behindWindow
            blur.state = .active
            root = blur
        } else {
            root = NSView()
        }
        root.frame = NSRect(x: 0, y: 0, width: 1200, height: 800)

        let r = CardRing()
        r.view.frame = root.bounds
        root.addSubview(r.view)
        ring = r

        p.contentView = root
        return p
    }

    private static func hideWindow() {
        guard let w = window else { return }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            w.animator().alphaValue = 0
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 170_000_000)
            if !isOpen { w.orderOut(nil) }               // unless it was reopened meanwhile
        }
    }

    // MARK: Switching

    private static func activate(_ app: NSRunningApplication) {
        debugLog("switching to \(app.localizedName ?? "?")")
        if app.isHidden { app.unhide() }
        app.activate(options: [.activateAllWindows])

        // Newer macOS can ignore activate() from a background app. If it did, ask macOS
        // to open the app instead, which is what clicking its Dock icon does.
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 200_000_000)
            guard NSWorkspace.shared.frontmostApplication != app, let url = app.bundleURL else { return }
            debugLog("activate was ignored, opening the app instead")
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: config, completionHandler: nil)
        }
    }
}
