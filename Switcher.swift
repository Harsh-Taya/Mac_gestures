// Switcher.swift
// The app switcher opened by sliding one finger sideways along the bottom edge:
// opens the globe, turns it as the finger moves, switches app when the finger lifts.

import Cocoa
import SwiftUI

// What the globe shows. Main thread only.
final class SwitcherModel: ObservableObject {
    static let shared = SwitcherModel()

    struct Card: Identifiable {
        let id: pid_t
        let name: String
        let icon: NSImage
        var preview: NSImage?
    }

    @Published var cards: [Card] = []
    @Published var rotation: Double = 0     // 0 = the app you started in, 1 = next app; can be fractional

    // The card currently in front
    var selectedIndex: Int {
        let n = cards.count
        guard n > 0 else { return 0 }
        let r = Int(rotation.rounded())
        return ((r % n) + n) % n
    }

    func setPreview(_ image: NSImage, for pid: pid_t) {
        if let i = cards.firstIndex(where: { $0.id == pid }) { cards[i].preview = image }
    }
}

// Newest globe position from the trackpad thread (protected by lock)
private let rotationLock = NSLock()
private var pendingRotation: Double? = nil

@MainActor enum Switcher {
    private static var window: NSPanel?
    private static var apps: [NSRunningApplication] = []
    private static var previewCache: [pid_t: NSImage] = [:]   // last picture of each app, shown instantly
    private static var isOpen = false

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
            if let v = value { SwitcherModel.shared.rotation = v }
        }
    }

    static func open() {
        apps = RecentApps.list()
        guard !apps.isEmpty else { return }

        let model = SwitcherModel.shared
        model.rotation = 0
        model.cards = apps.map { app in
            SwitcherModel.Card(id: app.processIdentifier,
                               name: app.localizedName ?? "App",
                               icon: app.icon ?? NSImage(),
                               preview: previewCache[app.processIdentifier])
        }
        isOpen = true
        showWindow()

        if Config.switcherLivePreviews {
            WindowPreviews.capture(pids: apps.map { $0.processIdentifier }) { pid, image in
                previewCache[pid] = image
                SwitcherModel.shared.setPreview(image, for: pid)
            }
        }
    }

    // commit: switch to the app in front. false = just close (a second finger touched down).
    static func finish(commit: Bool) {
        guard isOpen else { return }
        isOpen = false

        let model = SwitcherModel.shared
        let index = model.selectedIndex
        let chosen: NSRunningApplication? =
            (commit && index != 0 && index < apps.count) ? apps[index] : nil

        withAnimation(.easeOut(duration: 0.15)) { model.rotation = model.rotation.rounded() }

        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 120_000_000)   // let the snap finish
            hideWindow()
            if let app = chosen { activate(app) }
        }
    }

    // MARK: Window

    private static func makeWindow() -> NSPanel {
        let size = NSSize(width: 1200, height: 520)
        let p = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true                      // it's only for looking at
        p.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1)
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

        let hosting = NSHostingView(rootView: GlobeView())
        hosting.frame = NSRect(origin: .zero, size: size)
        p.contentView = hosting
        return p
    }

    private static func showWindow() {
        let w = window ?? makeWindow()
        window = w

        // Centre it on the screen the pointer is on
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        if let s = screen?.frame {
            let size = w.frame.size
            w.setFrameOrigin(NSPoint(x: s.midX - size.width / 2, y: s.midY - size.height / 2))
        }

        w.alphaValue = 0
        w.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            w.animator().alphaValue = 1
        }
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
