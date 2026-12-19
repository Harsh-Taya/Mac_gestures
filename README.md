# Mac_gestures

Control your Mac with trackpad edge gestures.

The first gesture is **EdgeVolume**: put one finger on the right edge of the trackpad and slide it up or down to change the volume. The current level shows in the menu bar.

## Requirements

- A Mac with a built-in trackpad or a Magic Trackpad
- Apple's command line tools (they include the Swift compiler). Check with `swiftc --version`. If that fails, run `xcode-select --install`.

## Build and run

```
git clone https://github.com/Harsh-Taya/Mac_gestures.git
cd Mac_gestures
swiftc -swift-version 5 -import-objc-header MTBridge.h main.swift -o EdgeVolume
./EdgeVolume
```

"Vol 45%" (or your current level) appears in the menu bar. To quit, click it and choose **Quit EdgeVolume**, or press Ctrl + C in Terminal.

### What the build command means

| Part | Meaning |
|---|---|
| `swiftc` | The Swift compiler |
| `-swift-version 5` | Use Swift 5 rules (Swift 6 rejects how this code shares data between threads) |
| `-import-objc-header MTBridge.h` | Lets Swift use the C definitions in `MTBridge.h` |
| `main.swift` | The code to compile |
| `-o EdgeVolume` | Name of the finished program |

## Settings

At the top of `main.swift`:

| Setting | Default | What it does |
|---|---|---|
| `edgeStart` | `0.92` | A slide must start in the right-most 8% of the pad. Lower it to make the strip wider. |
| `sensitivity` | `1.0` | Sliding the full pad height changes the volume by 100%. Make it negative to flip direction. |
| `fingerSmoothing` | `0.35` | Between 0 and 1. Lower is smoother but slightly slower to respond. |
| `minStep` | `0.002` | Volume changes smaller than 0.2% are skipped. |

Rebuild after changing a setting.

## How it works

1. **Reading fingers.** Apple's public APIs only report touches inside your own app's window. To see every finger anywhere, the app loads Apple's private `MultitouchSupport` framework, which reports each finger's position (0 to 1 across the pad) about 100 times a second. `MTBridge.h` describes that framework's data so Swift can read it.
2. **Spotting the gesture.** If exactly one finger lands in the right edge strip, that finger controls the volume until it lifts. Touches that start anywhere else are ignored.
3. **Changing the volume.** The finger's height is smoothed, turned into a volume level, and sent to macOS through CoreAudio on a background thread. Only the newest value is sent, so slow audio calls never pile up.

## Limitations

- **Private framework.** Apple doesn't support `MultitouchSupport`. A macOS update could break it, and apps that use it can't go on the Mac App Store.
- **The cursor still moves** while you slide, because macOS also sees the touch as normal trackpad input.
- **Some outputs can't be controlled.** Certain HDMI monitors don't allow software volume control. The menu bar shows "Vol --" then.
- It only runs while it's open. Starting it automatically at login is planned.

## Ideas

- Start automatically at login
- Left edge for screen brightness
- Corner tap for play/pause
