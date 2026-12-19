// Toast.swift
// A small glass message near the bottom of the screen, e.g. "MacGestures off". Fades away by itself.

import Cocoa
import SwiftUI

@MainActor enum Toast {
    private static var window: NSPanel?
    private static var hosting: NSHostingView<ToastView>?
    private static var showCount = 0

    static func show(_ text: String, symbol: String) {
        let view = ToastView(text: text, symbol: symbol)
        let w: NSPanel
        if let existing = window, let h = hosting {
            h.rootView = view
            w = existing
        } else {
            let h = NSHostingView(rootView: view)
            let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.ignoresMouseEvents = true
            p.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 2)
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

            let glass = NSVisualEffectView()
            glass.material = .hudWindow
            glass.blendingMode = .behindWindow
            glass.state = .active
            glass.addSubview(h)
            p.contentView = glass
            window = p
            hosting = h
            w = p
        }

        // Size to the text, then place it near the bottom of the screen the pointer is on
        guard let h = hosting, let glass = w.contentView as? NSVisualEffectView else { return }
        let size = h.fittingSize
        h.frame = NSRect(origin: .zero, size: size)
        glass.frame = h.frame
        glass.maskImage = roundedMask(size.height / 2)
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        if let s = screen?.visibleFrame {
            w.setFrame(NSRect(x: s.midX - size.width / 2, y: s.minY + 120,
                              width: size.width, height: size.height), display: true)
        }

        w.alphaValue = 0
        w.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            w.animator().alphaValue = 1
        }

        showCount += 1
        let mine = showCount
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_300_000_000)
            guard mine == showCount else { return }          // a newer message replaced this one
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.3
                w.animator().alphaValue = 0
            }, completionHandler: nil)
        }
    }
}

struct ToastView: View {
    let text: String
    let symbol: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
            Text(text)
                .font(.system(size: 15, weight: .semibold))
        }
        .foregroundColor(.white)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }
}
