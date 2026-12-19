// WindowPreviews.swift
// Pictures of each app's main window for the switcher cards (ScreenCaptureKit, public API).
// Needs Screen Recording permission; without it, cards show the app icon instead.
//
// Some apps (Safari, for one) stop drawing a window that's covered by another window,
// so a picture taken then comes out black. To get good pictures:
//   - each app is photographed the moment you leave it, while its window is still fully drawn
//   - windows that aren't on screen are skipped
//   - pictures that come out blank are thrown away, keeping the last good one

import Cocoa
import ScreenCaptureKit

@MainActor enum WindowPreviews {
    private static var cache: [pid_t: NSImage] = [:]     // last good picture of each app
    private static let maxPreviewWidth: CGFloat = 1200   // pixels: about 2x the front card's width

    static func cached(_ pid: pid_t) -> NSImage? { cache[pid] }

    static func start() {
        guard Config.switcherLivePreviews else { return }
        if !CGPreflightScreenCaptureAccess() {
            print("Live previews in the app switcher need Screen Recording permission:")
            print("  System Settings > Privacy & Security > Screen & System Audio Recording.")
            print("  Until then, the cards show app icons.")
            CGRequestScreenCaptureAccess()
        }

        // Photograph each app as you leave it
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didDeactivateApplicationNotification, object: nil, queue: .main
        ) { note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.activationPolicy == .regular else { return }
            let pid = app.processIdentifier
            Task { @MainActor in capture(pids: [pid]) }
        }
    }

    // Captures the apps in the order given (nearest cards first). Each good picture is
    // saved and handed to onImage as soon as it's ready.
    static func capture(pids: [pid_t], onImage: (@MainActor (pid_t, NSImage) -> Void)? = nil) {
        guard Config.switcherLivePreviews else { return }
        guard #available(macOS 14.0, *) else { return }
        guard CGPreflightScreenCaptureAccess() else {
            debugLog("no Screen Recording permission: cards show app icons")
            return
        }
        Task { @MainActor in
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
                for pid in pids {
                    guard let window = mainWindow(of: pid, in: content.windows) else { continue }
                    guard window.isOnScreen else { continue }    // minimised / other Space: comes out black

                    let filter = SCContentFilter(desktopIndependentWindow: window)
                    // Sharp enough for a big card on a Retina screen (about 2 pixels per point),
                    // but capped so pictures stay quick to take and light on memory.
                    let config = SCStreamConfiguration()
                    let pixelsPerPoint = NSScreen.main?.backingScaleFactor ?? 2
                    let fullWidth = window.frame.width * pixelsPerPoint
                    let scale = min(1.0, Self.maxPreviewWidth / max(fullWidth, 1))
                    config.width = max(1, Int(fullWidth * scale))
                    config.height = max(1, Int(window.frame.height * pixelsPerPoint * scale))
                    config.captureResolution = .best
                    config.showsCursor = false

                    guard let cg = try? await SCScreenshotManager.captureImage(contentFilter: filter,
                                                                              configuration: config) else { continue }
                    if isBlank(cg) {
                        debugLog("picture of \(window.owningApplication?.applicationName ?? "?") came out blank, keeping the last good one")
                        continue
                    }
                    let image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
                    cache[pid] = image
                    onImage?(pid, image)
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

    // True if the picture is (almost) completely black or empty
    private static func isBlank(_ image: CGImage) -> Bool {
        let side = 16
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let ctx = CGContext(data: buffer.baseAddress, width: side, height: side,
                                      bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .low
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return false }
        for i in stride(from: 0, to: pixels.count, by: 4)
        where max(pixels[i], pixels[i + 1], pixels[i + 2]) > 8 {
            return false
        }
        return true
    }
}
