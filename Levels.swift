// Levels.swift
// The one path every change goes through, from an edge slide or a panel slider:
// request a level -> apply it on a background thread -> update the panel (and the system popup).

import Foundation
import Combine
import CoreAudio

enum Control {
    case volume, brightness
    var name: String { self == .volume ? "volume" : "brightness" }
}

struct Change {
    let control: Control
    let value: Float
    let audioDevice: AudioDeviceID   // only used for volume
    let showHUD: Bool                // edge slides show the system popup; panel sliders don't
}

// Separate thread for talking to the audio system and the display
let workQueue = DispatchQueue(label: "macgestures.work", qos: .userInteractive)

private let pendingLock = NSLock()
private var pendingChange: Change? = nil

// Ask for a new level. If a change is already waiting, just replace it,
// so the work thread only ever applies the newest one (no backlog, no lag).
func requestChange(_ change: Change) {
    pendingLock.lock()
    let alreadyQueued = (pendingChange != nil)
    pendingChange = change
    pendingLock.unlock()
    if alreadyQueued { return }

    workQueue.async {
        pendingLock.lock()
        let next = pendingChange
        pendingChange = nil
        pendingLock.unlock()
        guard let c = next else { return }
        debugLog("setting \(c.control.name) to \(pct(c.value))")
        switch c.control {
        case .volume:     Volume.set(c.value, on: c.audioDevice)
        case .brightness: Brightness.set(c.value)
        }
        DispatchQueue.main.async { levelChanged(c) }
    }
}

// Current levels, shown by the panel. Main thread only.
final class Levels: ObservableObject {
    static let shared = Levels()

    @Published var volume: Double = 0
    @Published var brightness: Double = 0
    @Published var volumeAvailable = false
    @Published var brightnessAvailable = false

    var dragging = false                   // true while a panel slider is being dragged
    var audioDevice: AudioDeviceID = 0

    // Read the real levels (they may have changed with the keyboard keys)
    func refresh() {
        if let dev = Volume.outputDevice(), let v = Volume.get(dev) {
            audioDevice = dev
            volume = Double(v)
            volumeAvailable = true
        } else {
            volumeAvailable = false
        }
        if let b = Brightness.get() {
            brightness = Double(b)
            brightnessAvailable = true
        } else {
            brightnessAvailable = false
        }
    }
}

// Runs on the main thread after every applied change
func levelChanged(_ c: Change) {
    let levels = Levels.shared
    if !levels.dragging {
        switch c.control {
        case .volume:     levels.volume = Double(c.value)
        case .brightness: levels.brightness = Double(c.value)
        }
    }
    if c.showHUD { SystemHUD.show(c.control, c.value) }
}
