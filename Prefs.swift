// Prefs.swift
// Settings you change in the control panel while the app runs: on/off, slide speeds,
// and what each corner does. Saved, so they survive restarts.
// (Config.swift holds the fixed settings you change in code.)

import Foundation
import Combine

// A copy of the settings the trackpad thread needs, readable from any thread
struct LiveSettings {
    var enabled = true
    var volumeSpeed: Float = 1
    var brightnessSpeed: Float = 1
    var switcherSpeed: Float = 1
    var tapCorners: Set<Corner> = []      // corners whose double tap does something right now
}

private let liveLock = NSLock()
private var liveValue = LiveSettings()

final class Prefs: ObservableObject {
    static let shared = Prefs()
    private static let store = UserDefaults(suiteName: "com.dodo.macgestures") ?? .standard

    // Speeds are multipliers: 1 = normal, 2 = twice as fast, 0.5 = half as fast
    static let speedRange: ClosedRange<Double> = 0.25...3

    @Published var enabled: Bool { didSet { save() } }
    @Published var volumeSpeed: Double { didSet { save() } }
    @Published var brightnessSpeed: Double { didSet { save() } }
    @Published var switcherSpeed: Double { didSet { save() } }
    @Published var corners: [Corner: CornerAction] { didSet { save() } }

    // Safe to call from the trackpad thread
    static var live: LiveSettings {
        liveLock.lock()
        defer { liveLock.unlock() }
        return liveValue
    }

    private init() {
        let s = Prefs.store
        enabled = s.object(forKey: "enabled") as? Bool ?? true
        volumeSpeed = s.object(forKey: "volumeSpeed") as? Double ?? 1
        brightnessSpeed = s.object(forKey: "brightnessSpeed") as? Double ?? 1
        switcherSpeed = s.object(forKey: "switcherSpeed") as? Double ?? 1
        corners = Prefs.loadCorners() ?? CornerAction.defaults
        publishLive()
    }

    private func save() {
        let s = Prefs.store
        s.set(enabled, forKey: "enabled")
        s.set(volumeSpeed, forKey: "volumeSpeed")
        s.set(brightnessSpeed, forKey: "brightnessSpeed")
        s.set(switcherSpeed, forKey: "switcherSpeed")
        let byName = Dictionary(uniqueKeysWithValues: corners.map { ($0.key.rawValue, $0.value) })
        if let data = try? JSONEncoder().encode(byName) { s.set(data, forKey: "corners") }
        publishLive()
        DispatchQueue.main.async { ControlPanel.refreshIcon() }
    }

    private func publishLive() {
        liveLock.lock()
        // While off, only the on/off corner still does something
        let active = corners.filter { $0.value != .nothing && (enabled || $0.value == .toggleGestures) }
        liveValue = LiveSettings(enabled: enabled,
                                 volumeSpeed: Float(volumeSpeed),
                                 brightnessSpeed: Float(brightnessSpeed),
                                 switcherSpeed: Float(switcherSpeed),
                                 tapCorners: Set(active.keys))
        liveLock.unlock()
    }

    private static func loadCorners() -> [Corner: CornerAction]? {
        guard let data = store.data(forKey: "corners"),
              let byName = try? JSONDecoder().decode([String: CornerAction].self, from: data) else { return nil }
        var result = CornerAction.defaults
        for (name, action) in byName {
            if let corner = Corner(rawValue: name) { result[corner] = action }
        }
        return result
    }
}
