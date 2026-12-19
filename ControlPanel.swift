// ControlPanel.swift
// The menu bar icon and the frosted-glass panel it opens, laid out like macOS Control Center:
//   [ Gestures on/off ] [ Permissions ]
//   [ Display slider                  ]
//   [ Sound slider                    ]
//   [ Slide speeds                    ]
//   [ Corners: a little trackpad map  ]

import Cocoa
import SwiftUI
import ApplicationServices
import UniformTypeIdentifiers

// MARK: - Building blocks

// A glass tile: soft fill, a light edge that's brighter at the top, a gentle glow on hover
struct GlassTile<Content: View>: View {
    var padding: CGFloat = 12
    @ViewBuilder let content: Content

    @State private var hovering = false

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color.primary.opacity(hovering ? 0.10 : 0.065))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(
                        LinearGradient(colors: [Color.white.opacity(0.38), Color.white.opacity(0.06)],
                                       startPoint: .top, endPoint: .bottom),
                        lineWidth: 0.8)
            )
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

// Small grey heading used inside tiles
struct TileTitle: View {
    let text: String
    var trailing: String = ""

    var body: some View {
        HStack {
            Text(text)
                .font(.system(size: 13, weight: .semibold))
            Spacer()
            Text(trailing)
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundColor(.secondary)
        }
    }
}

// A thick Control Center style slider: white fill grows from the left, icon sits on the fill
struct GlassSlider: View {
    @Binding var value: Double
    let icon: String
    let minimum: Double
    var height: CGFloat = 28
    let onChange: (Double) -> Void

    @State private var dragging = false

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            let w = geo.size.width
            let fillWidth = h + (w - h) * CGFloat(value)

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.13))
                Capsule()
                    .fill(LinearGradient(colors: [Color.white, Color.white.opacity(0.88)],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(width: fillWidth)
                    .shadow(color: Color.black.opacity(0.2), radius: 3, x: 0, y: 1)
                Image(systemName: icon)
                    .font(.system(size: h * 0.44, weight: .semibold))
                    .foregroundColor(Color.black.opacity(0.55))
                    .frame(width: h, height: h)
            }
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5))
            .scaleEffect(dragging ? 1.015 : 1)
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
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: dragging)
            .animation(dragging ? nil : .easeOut(duration: 0.18), value: value)
        }
        .frame(height: height)
    }
}

// MARK: - Top row: on/off and permissions

struct PowerTile: View {
    @ObservedObject var prefs = Prefs.shared

    var body: some View {
        GlassTile {
            HStack(spacing: 10) {
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { prefs.enabled.toggle() }
                } label: {
                    ZStack {
                        Circle()
                            .fill(prefs.enabled ? Color.accentColor : Color.primary.opacity(0.15))
                        Image(systemName: prefs.enabled ? "hand.point.up.left.fill" : "hand.raised.slash.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(prefs.enabled ? .white : .primary)
                    }
                    .frame(width: 36, height: 36)
                    .shadow(color: prefs.enabled ? Color.accentColor.opacity(0.45) : .clear, radius: 6)
                }
                .buttonStyle(.plain)
                .help(prefs.enabled ? "Turn gestures off" : "Turn gestures on")

                VStack(alignment: .leading, spacing: 1) {
                    Text("Gestures")
                        .font(.system(size: 13, weight: .semibold))
                    Text(prefs.enabled ? "On" : "Off")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
                Spacer(minLength: 0)
            }
        }
    }
}

// Whether macOS has allowed what the app needs, read each time the panel opens
final class PanelStatus: ObservableObject {
    static let shared = PanelStatus()
    @Published var accessibility = false
    @Published var screenRecording = false

    func refresh() {
        accessibility = AXIsProcessTrusted()
        screenRecording = CGPreflightScreenCaptureAccess()
    }
}

@MainActor struct PermissionsTile: View {
    @ObservedObject var status = PanelStatus.shared

    var body: some View {
        GlassTile {
            VStack(alignment: .leading, spacing: 6) {
                PermissionLine(title: "Accessibility", allowed: status.accessibility,
                               pane: "Privacy_Accessibility")
                PermissionLine(title: "Screen Recording", allowed: status.screenRecording,
                               pane: "Privacy_ScreenCapture")
            }
        }
    }
}

@MainActor struct PermissionLine: View {
    let title: String
    let allowed: Bool
    let pane: String

    var body: some View {
        Button {
            ControlPanel.current?.hide()
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
                NSWorkspace.shared.open(url)
            }
        } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(allowed ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)
                    .shadow(color: (allowed ? Color.green : Color.orange).opacity(0.6), radius: 3)
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(allowed ? "\(title): allowed" : "\(title): not allowed yet. Click to open System Settings.")
    }
}

// MARK: - Display and Sound

struct LevelTile: View {
    let title: String
    let icon: String
    @Binding var value: Double
    let available: Bool
    let minimum: Double
    let onChange: (Double) -> Void

    var body: some View {
        GlassTile {
            VStack(alignment: .leading, spacing: 10) {
                TileTitle(text: title,
                          trailing: available ? "\(Int((value * 100).rounded()))%" : "Not available")
                GlassSlider(value: $value, icon: icon, minimum: minimum, onChange: onChange)
                    .disabled(!available)
                    .opacity(available ? 1 : 0.4)
            }
        }
    }
}

// MARK: - Slide speeds

struct SpeedRow: View {
    let label: String
    let icon: String
    @Binding var speed: Double

    // The slider is logarithmic so 1× sits in the middle: 0.25× ... 1× ... 3×
    private var position: Binding<Double> {
        let lo = Prefs.speedRange.lowerBound, hi = Prefs.speedRange.upperBound
        return Binding(
            get: { log(speed / lo) / log(hi / lo) },
            set: { speed = lo * pow(hi / lo, $0) }
        )
    }

    var body: some View {
        HStack(spacing: 10) {
            Text(label)
                .font(.system(size: 12))
                .foregroundColor(.secondary)
                .frame(width: 82, alignment: .leading)
            GlassSlider(value: position, icon: icon, minimum: 0, height: 20) { _ in }
            Text(String(format: "%.1f×", speed))
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .frame(width: 32, alignment: .trailing)
        }
    }
}

struct SpeedTile: View {
    @ObservedObject var prefs = Prefs.shared

    var body: some View {
        GlassTile {
            VStack(alignment: .leading, spacing: 10) {
                TileTitle(text: "Slide speed")
                SpeedRow(label: "Volume", icon: "speaker.wave.2.fill", speed: $prefs.volumeSpeed)
                SpeedRow(label: "Brightness", icon: "sun.max.fill", speed: $prefs.brightnessSpeed)
                SpeedRow(label: "App switcher", icon: "square.stack.3d.up.fill", speed: $prefs.switcherSpeed)
            }
        }
    }
}

// MARK: - Corners: a little map of the trackpad

@MainActor struct CornersTile: View {
    var body: some View {
        GlassTile {
            VStack(alignment: .leading, spacing: 10) {
                TileTitle(text: "Corners", trailing: "double tap")
                ZStack {
                    // The trackpad
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.black.opacity(0.14))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5)
                        )
                    Text("Trackpad")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(Color.secondary.opacity(0.7))
                    VStack {
                        HStack { CornerTile(corner: .topLeft); Spacer(); CornerTile(corner: .topRight) }
                        Spacer()
                        HStack { CornerTile(corner: .bottomLeft); Spacer(); CornerTile(corner: .bottomRight) }
                    }
                    .padding(8)
                }
                .frame(height: 140)
            }
        }
    }
}

// One corner on the map: what its double tap does. Click to change it.
@MainActor struct CornerTile: View {
    let corner: Corner
    @ObservedObject var prefs = Prefs.shared
    @State private var hovering = false

    var body: some View {
        let action = prefs.corners[corner] ?? .nothing
        return Button {
            CornerMenu.shared.show(for: corner)
        } label: {
            HStack(spacing: 6) {
                icon(for: action)
                    .frame(width: 22, height: 22)
                Text(shortName(action))
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(width: 124)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.primary.opacity(hovering ? 0.17 : 0.09))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .help("\(corner.title): \(action.title). Click to change.")
    }

    @ViewBuilder private func icon(for action: CornerAction) -> some View {
        switch action {
        case .nothing:
            Image(systemName: "circle.dashed")
                .font(.system(size: 14))
                .foregroundColor(.secondary)
        case .toggleGestures:
            Image(systemName: "power")
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(.accentColor)
        case .openApp(let name, let bundleID, let path):
            if let url = CornerActions.appURL(name: name, bundleID: bundleID, path: path) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable()
                    .interpolation(.high)
            } else {
                Image(systemName: "app.dashed")
                    .font(.system(size: 14))
                    .foregroundColor(.secondary)
            }
        }
    }

    private func shortName(_ action: CornerAction) -> String {
        switch action {
        case .nothing: return "Nothing"
        case .toggleGestures: return "On / Off"
        case .openApp(let name, _, _): return name
        }
    }
}

// The menu that pops up when you click a corner
@MainActor final class CornerMenu: NSObject {
    static let shared = CornerMenu()
    private var corner: Corner = .topLeft

    func show(for corner: Corner) {
        self.corner = corner
        let current = Prefs.shared.corners[corner] ?? .nothing
        let menu = NSMenu()

        add(menu, "Nothing", #selector(pickNothing), symbol: "circle.dashed", on: current == .nothing)
        add(menu, "Turn MacGestures on/off", #selector(pickToggle), symbol: "power",
            on: current == .toggleGestures)
        menu.addItem(.separator())
        add(menu, "Open Safari", #selector(pickSafari), app: .safari, on: current == .safari)
        add(menu, "Open Terminal", #selector(pickTerminal), app: .terminal, on: current == .terminal)
        add(menu, "Open Claude", #selector(pickClaude), app: .claude, on: current == .claude)
        menu.addItem(.separator())
        add(menu, "Open another app…", #selector(pickOther), symbol: "ellipsis.circle", on: false)

        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    private func add(_ menu: NSMenu, _ title: String, _ action: Selector,
                     symbol: String? = nil, app: CornerAction? = nil, on: Bool) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.state = on ? .on : .off
        if let s = symbol {
            item.image = NSImage(systemSymbolName: s, accessibilityDescription: nil)
        } else if case .openApp(let name, let id, let path)? = app,
                  let url = CornerActions.appURL(name: name, bundleID: id, path: path) {
            let img = NSWorkspace.shared.icon(forFile: url.path)
            img.size = NSSize(width: 16, height: 16)
            item.image = img
        }
        menu.addItem(item)
    }

    private func set(_ action: CornerAction) { Prefs.shared.corners[corner] = action }

    @objc private func pickNothing() { set(.nothing) }
    @objc private func pickToggle() { set(.toggleGestures) }
    @objc private func pickSafari() { set(.safari) }
    @objc private func pickTerminal() { set(.terminal) }
    @objc private func pickClaude() { set(.claude) }

    @objc private func pickOther() {
        ControlPanel.current?.hide()          // the panel floats above everything, so get it out of the way
        let picker = NSOpenPanel()
        picker.title = "Choose an app for the \(corner.title.lowercased()) corner"
        picker.allowedContentTypes = [.application]
        picker.directoryURL = URL(fileURLWithPath: "/Applications")
        picker.canChooseDirectories = false
        picker.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        guard picker.runModal() == .OK, let url = picker.url else { return }

        let bundle = Bundle(url: url)
        let name = (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
        set(.openApp(name: name, bundleID: bundle?.bundleIdentifier, path: url.path))
    }
}

// MARK: - The whole panel

struct ControlPanelView: View {
    @ObservedObject var levels = Levels.shared

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                PowerTile()
                PermissionsTile()
            }
            .fixedSize(horizontal: false, vertical: true)

            LevelTile(title: "Display", icon: "sun.max.fill",
                      value: $levels.brightness, available: levels.brightnessAvailable,
                      minimum: Double(Config.minBrightness)) { v in
                requestChange(Change(control: .brightness, value: Float(v),
                                     audioDevice: 0, showHUD: false))
            }
            .fixedSize(horizontal: false, vertical: true)

            LevelTile(title: "Sound", icon: "speaker.wave.2.fill",
                      value: $levels.volume, available: levels.volumeAvailable,
                      minimum: 0) { v in
                requestChange(Change(control: .volume, value: Float(v),
                                     audioDevice: Levels.shared.audioDevice, showHUD: false))
            }
            .fixedSize(horizontal: false, vertical: true)

            SpeedTile()
                .fixedSize(horizontal: false, vertical: true)

            CornersTile()
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Text("Edges: left brightness · right volume · bottom apps")
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
                Spacer()
                Button(action: { NSApp.terminate(nil) }) {
                    HStack(spacing: 4) {
                        Image(systemName: "xmark.circle.fill")
                        Text("Quit")
                    }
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
        .frame(width: 340)
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(
                    LinearGradient(colors: [Color.white.opacity(0.4), Color.white.opacity(0.08)],
                                   startPoint: .top, endPoint: .bottom),
                    lineWidth: 1)
        )
    }
}

// MARK: - Glass panel window

// Rounded-corner mask so blurred glass gets smooth rounded corners
func roundedMask(_ radius: CGFloat) -> NSImage {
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
    static weak var current: ControlPanel?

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
        glass.maskImage = roundedMask(22)
        glass.autoresizingMask = [.width, .height]

        hosting.frame = glass.bounds
        hosting.autoresizingMask = [.width, .height]
        glass.addSubview(hosting)
        p.contentView = glass
        panel = p

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(toggle(_:))
        }
        ControlPanel.current = self
        updateIcon()
    }

    // Menu bar icon shows whether gestures are on
    static func refreshIcon() { current?.updateIcon() }

    private func updateIcon() {
        let name = Prefs.shared.enabled ? "slider.horizontal.3" : "hand.raised.slash"
        let icon = NSImage(systemSymbolName: name, accessibilityDescription: "MacGestures")
        icon?.isTemplate = true
        statusItem.button?.image = icon
    }

    @objc func toggle(_ sender: Any?) {
        if panel.isVisible { hide() } else { show() }
    }

    func show() {
        Levels.shared.refresh()
        PanelStatus.shared.refresh()
        guard let button = statusItem.button, let buttonWindow = button.window else { return }

        // Place the panel just under the menu bar icon, kept on screen
        let iconFrame = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let size = panel.frame.size
        let screen = buttonWindow.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? .zero
        var x = iconFrame.midX - size.width / 2
        x = min(max(x, screen.minX + 8), screen.maxX - size.width - 8)
        let y = iconFrame.minY - size.height - 6
        panel.setFrameOrigin(NSPoint(x: x, y: y))

        // Fade and drop in slightly, like Control Center
        panel.alphaValue = 0
        panel.setFrameOrigin(NSPoint(x: x, y: y + 6))
        panel.makeKeyAndOrderFront(nil)
        panel.invalidateShadow()
        let p = panel
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            p.animator().alphaValue = 1
            p.animator().setFrameOrigin(NSPoint(x: x, y: y))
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
