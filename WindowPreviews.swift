// WindowPreviews.swift
// Takes a picture of each app's main window for the switcher cards (ScreenCaptureKit, public API).
// Needs Screen Recording permission; without it, cards show the app icon instead.

import Cocoa
import ScreenCaptureKit

enum WindowPreviews {
    static func requestPermissionIfNeeded() {
        guard Config.switcherLivePreviews else { return }
        if !CGPreflightScreenCaptureAccess() {
            print("Live previews in the app switcher need Screen Recording permission:")
            print("  System Settings > Privacy & Security > Screen & System Audio Recording.")
            print("  Until then, the cards show app icons.")
            CGRequestScreenCaptureAccess()
        }
    }

    // Captures the apps in the order given (nearest cards first) and hands each picture
    // back on the main thread as soon as it's ready.
    static func capture(pids: [pid_t], onImage: @escaping @MainActor (pid_t, NSImage) -> Void) {
        guard #available(macOS 14.0, *) else { return }
        guard CGPreflightScreenCaptureAccess() else {
            debugLog("no Screen Recording permission: cards show app icons")
            return
        }
        Task {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
                for pid in pids {
                    guard let window = mainWindow(of: pid, in: content.windows) else { continue }
                    let filter = SCContentFilter(desktopIndependentWindow: window)
                    let config = SCStreamConfiguration()
                    let scale = min(1.0, 720.0 / max(window.frame.width, 1))   // small, so it's quick
                    config.width = max(1, Int(window.frame.width * scale))
                    config.height = max(1, Int(window.frame.height * scale))
                    config.showsCursor = false
                    if let cg = try? await SCScreenshotManager.captureImage(contentFilter: filter,
                                                                           configuration: config) {
                        let image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
                        await onImage(pid, image)
                    }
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
}
