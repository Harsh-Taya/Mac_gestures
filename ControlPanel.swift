// ControlPanel.swift
// The menu bar icon and the frosted-glass panel it opens (styled like Control Center).

import Cocoa
import SwiftUI

// MARK: - Panel contents (SwiftUI)

// A thick Control Center style slider: white fill grows from the left, icon sits on the fill
struct GlassSlider: View {
    @Binding var value: Double
    let icon: String
    let minimum: Double
    let onChange: (Double) -> Void

    @State private var dragging = false

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            let w = geo.size.width
            let fillWidth = h + (w - h) * CGFloat(value)

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.12))
                Capsule()
                    .fill(Color.white)
                    .frame(width: fillWidth)
                    .shadow(color: Color.black.opacity(0.18), radius: 2, x: 0, y: 1)
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Color.black.opacity(0.55))
                    .frame(width: h, height: h)
            }
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.15), lineWidth: 0.5))
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        if !dragging {
                            dragging = true
                            Levels.shared.dragging = true
                        }
                        let raw = Double((g.location.x - h / 2) / max(w - h, 1))
                        let v = min(1, max(minimum, raw))
                        value = v
                        onChange(v)
                    }
                    .onEnded { _ in
                        dragging = false
                        Levels.shared.dragging = false
                    }
            )
            .animation(dragging ? nil : .easeOut(duration: 0.18), value: value)
        }
        .frame(height: 26)
    }
}

// One rounded tile with a title, the percentage, and a slider
struct LevelTile: View {
    let title: String
    let icon: String
    @Binding var value: Double
    let available: Bool
    let minimum: Double
    let onChange: (Double) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Text(available ? "\(Int((value * 100).rounded()))%" : "Not available")
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundColor(.secondary)
            }
            GlassSlider(value: $value, icon: icon, minimum: minimum, onChange: onChange)
                .disabled(!available)
                .opacity(available ? 1 : 0.4)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.primary.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5)
        )
    }
}

struct ControlPanelView: View {
    @ObservedObject var levels = Levels.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "hand.point.up.left.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.secondary)
                Text("MacGestures")
                    .font(.system(size: 13, weight: .bold))
                Spacer()
            }
            .padding(.horizontal, 4)

            LevelTile(title: "Display", icon: "sun.max.fill",
                      value: $levels.brightness, available: levels.brightnessAvailable,
                      minimum: Double(Config.minBrightness)) { v in
                requestChange(Change(control: .brightness, value: Float(v),
                                     audioDevice: 0, showHUD: false))
            }

            LevelTile(title: "Sound", icon: "speaker.wave.2.fill",
                      value: $levels.volume, available: levels.volumeAvailable,
                      minimum: 0) { v in
                requestChange(Change(control: .volume, value: Float(v),
                                     audioDevice: Levels.shared.audioDevice, showHUD: false))
            }

            HStack {
                Text("Left edge: brightness   Right edge: volume")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                Spacer()
                Button(action: { NSApp.terminate(nil) }) {
                    Text("Quit")
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.primary.opacity(0.1)))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 4)
            .padding(.top, 2)
        }
        .padding(12)
        .frame(width: 300)
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
        )
    }
}

// MARK: - Glass panel window

// Rounded-corner mask so the blurred glass has Control Center style corners
private func roundedMask(_ radius: CGFloat) -> NSImage {
    let side = radius * 2 + 1
    let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
        NSColor.black.setFill()
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
        return true
    }
    image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
    image.resizingMode = .stretch
    return image
}

final class GlassPanel: NSPanel {
    override var canBecomeKey: Bool { true }   // so sliders respond to the first click
}

// Owns the menu bar icon and the panel
@MainActor final class ControlPanel: NSObject {
    private let statusItem: NSStatusItem
    private let panel: GlassPanel
    private var clickMonitor: Any?

    override init() {
        let hosting = NSHostingView(rootView: ControlPanelView())
        let size = hosting.fittingSize

        let p = GlassPanel(contentRect: NSRect(origin: .zero, size: size),
                           styleMask: [.borderless, .nonactivatingPanel],
                           backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .popUpMenu
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.isMovable = false
        p.hidesOnDeactivate = false

        // The frosted glass: blurs whatever is behind the panel
        let glass = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        glass.material = .popover
        glass.blendingMode = .behindWindow
        glass.state = .active
        glass.maskImage = roundedMask(18)
        glass.autoresizingMask = [.width, .height]

        hosting.frame = glass.bounds
        hosting.autoresizingMask = [.width, .height]
        glass.addSubview(hosting)
        p.contentView = glass
        panel = p

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()

        if let button = statusItem.button {
            let icon = NSImage(systemSymbolName: "slider.horizontal.3", accessibilityDescription: "MacGestures")
            icon?.isTemplate = true
            button.image = icon
            button.target = self
            button.action = #selector(toggle(_:))
        }
    }

    @objc func toggle(_ sender: Any?) {
        if panel.isVisible { hide() } else { show() }
    }

    func show() {
        Levels.shared.refresh()
        guard let button = statusItem.button, let buttonWindow = button.window else { return }

        // Place the panel just under the menu bar icon, kept on screen
        let iconFrame = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let size = panel.frame.size
        let screen = buttonWindow.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? .zero
        var x = iconFrame.midX - size.width / 2
        x = min(max(x, screen.minX + 8), screen.maxX - size.width - 8)
        let y = iconFrame.minY - size.height - 6
        panel.setFrameOrigin(NSPoint(x: x, y: y))

        // Fade in
        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        panel.invalidateShadow()
        let p = panel
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            p.animator().alphaValue = 1
        }

        // Close when you click anywhere outside the panel
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.hide()
        }
    }

    func hide() {
        if let m = clickMonitor {
            NSEvent.removeMonitor(m)
            clickMonitor = nil
        }
        panel.orderOut(nil)
    }
}
