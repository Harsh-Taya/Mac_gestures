// main.swift
// MacGestures: trackpad edge gestures for macOS. This file only starts the app.
//
//   Config.swift        settings you can tweak
//   Trackpad.swift      reads fingers, spots edge slides
//   Levels.swift        applies every change and keeps the panel in sync
//   Volume.swift        system volume (CoreAudio)
//   Brightness.swift    built-in screen brightness (DisplayServices)
//   SystemHUD.swift     macOS's own volume/brightness popup (OSD)
//   CursorLock.swift    keeps the pointer still during a slide
//   Switcher.swift      bottom-edge app switcher: opens, turns, switches
//   CardRing.swift      the switcher's look: curved cards on a turning ring (SceneKit)
//   RecentApps.swift    open apps in most-recently-used order
//   WindowPreviews.swift pictures of each app's window (ScreenCaptureKit)
//   ControlPanel.swift  menu bar icon + glass panel (on/off, levels, speeds, corners)
//   Corners.swift       double-tap corners and their actions
//   Prefs.swift         settings changed in the panel, saved between runs
//   Toast.swift         small on-screen messages
//   ClickGuard.swift    stops corner double taps from also clicking (Accessibility)
//   PrivateFrameworks.h C definitions for the private frameworks
//
// Build:    swiftc -swift-version 5 -import-objc-header PrivateFrameworks.h *.swift -o MacGestures
// Run:      ./MacGestures             (add --debug to print what it sees and does)
// Install:  ./install.sh              (runs in the background and starts at login)

import Cocoa

final class AppDelegate: NSObject, NSApplicationDelegate {
    var controlPanel: ControlPanel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Brightness.load()
        SystemHUD.load()
        RecentApps.start()
        WindowPreviews.start()
        controlPanel = ControlPanel()
        Switcher.prepare()
        ClickGuard.start()

        if Volume.outputDevice().flatMap(Volume.get) == nil {
            print("This output device doesn't allow volume control (e.g. some HDMI monitors).")
        }
        if Brightness.get() == nil {
            print("Can't read the built-in screen's brightness (lid closed, or no built-in screen).")
        }

        guard Trackpad.load() else { return }
        Trackpad.start()

        // Reconnect to the trackpad whenever the Mac wakes up
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { Trackpad.restart() }
        }

        if Config.debug {
            // If no touch data shows up within 5 seconds of starting, say so
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                if !Trackpad.hasReceivedData {
                    print("[debug] no trackpad data in 5 seconds. Did you touch the trackpad?")
                }
            }
        }
    }

    // Never leave the pointer frozen if the app quits in the middle of a slide
    func applicationWillTerminate(_ notification: Notification) {
        CursorLock.slideEnded()
    }
}

setbuf(stdout, nil)    // print messages immediately
print("MacGestures starting" + (Config.debug ? " (debug mode)" : ""))

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)   // menu bar only, no Dock icon
app.run()
