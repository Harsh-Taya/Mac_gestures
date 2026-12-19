# Mac_gestures

Control your Mac with trackpad edge gestures.

- **Right edge:** put one finger on the right edge of the trackpad and slide up or down to change the **volume**.
- **Left edge:** do the same on the left edge to change the **screen brightness**.
- **Bottom edge:** put one finger on the bottom edge and slide **sideways** to open the app switcher: your open apps sit on an invisible globe, with window previews. The app in front is big, its two neighbours are smaller at the sides. Keep sliding to turn the globe, and lift your finger to switch to the app in front. A bottom-edge touch that moves up is treated as normal pointer use.
- **Corners:** double-tap a corner of the trackpad. By default: top left opens Terminal, top right opens Safari, bottom right opens Claude, and bottom left turns MacGestures on or off (a small message confirms which). While it's off, only the on/off corner works.
- **Control panel:** click the menu bar icon for a frosted-glass panel laid out like Control Center:
  - a Gestures on/off button, and a Permissions tile showing whether Accessibility and Screen Recording are allowed (click one to open its page in System Settings)
  - Display and Sound sliders
  - slide speeds for volume, brightness and the app switcher (0.25× to 3×)
  - a little map of the trackpad showing what each corner's double tap does, with the app's icon. Click a corner to pick: nothing, on/off, Safari, Terminal, Claude, or any app
  
  Click anywhere else to close it. Your choices are saved and kept after a restart. The menu bar icon changes to a crossed-out hand while MacGestures is off.

While you slide on an edge, macOS's own volume or brightness popup appears, the same one the keyboard keys show. It works whichever app you're using, because it reads the trackpad directly.

## Requirements

- A Mac with a built-in trackpad or a Magic Trackpad
- Apple's command line tools (they include the Swift compiler). Check with `swiftc --version`. If that fails, run `xcode-select --install`.
- Brightness works on the Mac's **built-in screen** only. External monitors aren't supported yet.

## Install (runs in the background, starts at login)

```
git clone https://github.com/Harsh-Taya/Mac_gestures.git
cd Mac_gestures
./install.sh
```

This builds the app, installs it as `~/Library/Application Support/MacGestures/MacGestures.app`, and sets it to start every time you log in. If it ever crashes, macOS restarts it. If you choose **Quit** in the panel, it stays off until your next login.

- Messages and errors go to `~/Library/Logs/MacGestures.log`
- After changing the code, run `./install.sh` again to install the new version
- To remove it: `./uninstall.sh`

## Build and run by hand (for testing)

```
swiftc -swift-version 5 -import-objc-header PrivateFrameworks.h *.swift -o MacGestures
./MacGestures
```

Add `--debug` to print each step (also written to `debug.log` in the folder you run it from): touch data arriving, where your finger landed, when a slide starts, and each level change. To stop it, click the menu bar icon and choose **Quit** in the panel, or press Ctrl + C in Terminal.

If the installed copy is running, choose **Quit** in its panel first, so two copies don't run at once (two menu bar icons, every gesture handled twice). It stays off until you run `launchctl kickstart gui/$(id -u)/com.dodo.macgestures` or log in again.

### What the build command means

| Part | Meaning |
|---|---|
| `swiftc` | The Swift compiler |
| `-swift-version 5` | Use Swift 5 rules (Swift 6 rejects how this code shares data between threads) |
| `-import-objc-header PrivateFrameworks.h` | Lets Swift use the C definitions in `PrivateFrameworks.h` |
| `*.swift` | All the Swift files in the folder |
| `-o MacGestures` | Name of the finished program |

`install.sh` also adds `-O`, which tells the compiler to optimize for speed.

## Settings

In `Config.swift`:

| Setting | Default | What it does |
|---|---|---|
| `edgeWidth` | `0.08` | Each edge strip is the outer 8% of the pad. Raise it to make the strips wider. |
| `volumeSensitivity` | `1.0` | Sliding the full pad height changes the volume by 100%. Make it negative to flip direction. |
| `brightnessSensitivity` | `1.0` | The same, for brightness. |
| `minBrightness` | `0.03` | Lowest brightness a slide can set. Brightness 0 can turn the screen off completely. |
| `fingerSmoothing` | `0.35` | Between 0 and 1. Lower is smoother but slightly slower to respond. |
| `slideStartDistance` | `0.02` | An edge touch must move this far before the level changes, so taps (and corner double taps) never nudge it. |
| `ignoreEdgesAfterTyping` | `0.8` | Ignore edge and bottom slides this many seconds after a key press, when palms tend to brush the trackpad. `0` turns it off. |
| `maxTouchSize` | `1.05` | Ignore left/right-edge touches heavier than this (palms). Not used for the bottom edge, where a swiping thumb can be as big as a palm. `0` turns it off. |
| `maxTouchLength` | `13` | Ignore left/right-edge touches longer than this (palms). `0` turns it off. Measured on the author's Mac: fingers 0.24–0.86 heavy and 7–9.6 long, a palm 1.19 and 15.9. Run with `--debug` to see your own touches' numbers. |
| `minStep` | `0.002` | Changes smaller than 0.2% are skipped. |
| `showVolumeHUD` | `true` | Show macOS's own volume popup during right-edge slides. |
| `showBrightnessHUD` | `true` | Show macOS's own brightness popup during left-edge slides. |
| `freezePointerDuringSlides` | `true` | Keep the pointer still while you slide on an edge. |
| `bottomEdgeHeight` | `0.10` | The bottom strip is the lowest 10% of the pad. |
| `switcherStartDistance` | `0.03` | How far a bottom-edge touch must move before it counts as sideways (switcher) or upwards (normal use). |
| `switcherStepWidth` | `0.07` | Sliding this much of the pad's width moves the ring by one app, at speed 1×. |
| `switcherDirection` | `-1` | Which way the globe turns. Flip to `1` if it feels backwards. |
| `switcherLivePreviews` | `true` | Show window previews on the cards. Needs Screen Recording permission. |
| `previewsOnlyWhenSwitcherOpens` | `true` | Take pictures only when the switcher opens, so macOS's screen-recording dot only appears then. `false` keeps pictures fresher (the timings below) but the dot shows most of the time. |
| `switcherOnlyAppsWithWindows` | `true` | Leave out apps that are still running but have all their windows closed. |
| `previewRefreshInterval` | `5` | Seconds between pictures of the app you're in. |
| `previewSweepInterval` | `20` | Seconds between background pictures of other apps (a few at a time). |
| `previewMaxAge` | `120` | A picture older than this many seconds is retaken in the background. |
| `previewPauseWhenIdle` | `60` | Take no pictures after this many seconds without input. |
| `switcherBlurBackground` | `true` | Blur the whole screen behind the globe. |
| `switcherCurvedCards` | `true` | Bend the cards around the globe. `false` keeps them flat. |
| `cornerSize` | `0.15` | Each corner zone is 15% of the pad's width and height. |
| `tapMaxDuration` | `0.3` | Seconds a touch may last and still count as a tap. |
| `tapMaxMove` | `0.03` | How far a tap may wander. |
| `doubleTapWindow` | `0.45` | Most seconds allowed between the two taps. |
| `blockCornerClicks` | `true` | Stop corner taps from also clicking (needs Accessibility permission). |
| `clickGuardWindow` | `0.3` | A click this soon after a corner tap counts as part of the tap. |

Speeds, the on/off switch and corner actions are changed in the control panel, not here. They're saved by `Prefs.swift`.

The switcher's shape (card size, gap between cards, ring size, perspective) is set by the `Ring` values at the top of `CardRing.swift`.

Rebuild (or run `./install.sh` again) after changing a setting.

## Files

| File | Job |
|---|---|
| `main.swift` | Starts the app. Nothing else. |
| `Config.swift` | Settings you can tweak |
| `Trackpad.swift` | Reads fingers and spots edge slides |
| `Levels.swift` | The single path every change goes through, and the levels the panel shows |
| `Volume.swift` | System volume (CoreAudio) |
| `Brightness.swift` | Built-in screen brightness (DisplayServices) |
| `SystemHUD.swift` | macOS's own volume/brightness popup (OSD) |
| `CursorLock.swift` | Keeps the pointer still during a slide |
| `Switcher.swift` | Bottom-edge app switcher: opens, turns, switches |
| `CardRing.swift` | The switcher's look: curved cards on a turning ring, in real 3D (SceneKit) |
| `RecentApps.swift` | Open apps in most-recently-used order |
| `WindowPreviews.swift` | Pictures of each app's window (ScreenCaptureKit) |
| `ControlPanel.swift` | Menu bar icon and glass panel: on/off, levels, speeds, corners |
| `Corners.swift` | Spots corner double taps and runs their actions |
| `Prefs.swift` | Settings changed in the panel, saved between runs |
| `Toast.swift` | Small on-screen messages like "MacGestures off" |
| `ClickGuard.swift` | Stops corner double taps from also clicking (Accessibility) |
| `PrivateFrameworks.h` | C definitions for the private frameworks |
| `install.sh` | Builds, signs and installs `MacGestures.app`, and starts it at login |
| `uninstall.sh` | Stops it and removes the installed app |
| `make-cert.sh` | Creates and trusts the "MacGestures Dev" signing certificate (run by `install.sh`) |

## How it works

1. **Reading fingers.** Apple's public APIs only report touches inside your own app's window. To see every finger anywhere, the app loads Apple's private `MultitouchSupport` framework, which reports each finger's position (0 to 1 across the pad) about 100 times a second. `PrivateFrameworks.h` describes that framework's data so Swift can read it.
2. **Spotting the gesture.** Palm rejection comes first: touches right after typing, or (on the left and right edges) bigger than a finger (`maxTouchSize`, `maxTouchLength`), are ignored. If exactly one finger lands in an edge strip, that finger controls the volume (right) or brightness (left) until it lifts, once it has moved a little, so taps never change the level. A finger on the bottom strip that moves sideways opens the app switcher. Two quick, still taps in the same corner run that corner's action. Touches that start anywhere else are ignored.
3. **Changing the level.** The finger's height is smoothed and turned into a level. Volume is set through CoreAudio. Brightness is set through Apple's private `DisplayServices` framework. Both happen on a background thread, and only the newest value is sent, so slow calls never pile up.
4. **The system popup.** Setting the volume or brightness in code doesn't show macOS's popup, and there's no public way to show it. So the app asks Apple's private `OSD` framework to show it directly, at the exact level. Panel sliders don't show it, the same way Control Center's sliders don't.
5. **Keeping the pointer still.** macOS also sees the sliding finger as normal trackpad movement. When a slide starts, the app disconnects the trackpad from the pointer (`CGAssociateMouseAndMouseCursorPosition`) and reconnects it when the finger lifts. If the pointer drifts anyway, it's put back where it was. Both are public CoreGraphics functions, so no extra permission is needed.
6. **The app switcher.**
   - **Opening:** a bottom-edge touch waits until it has moved a little. Sideways opens the switcher; upwards is left alone as normal pointer use.
   - **Which apps:** normal apps in most-recently-used order, starting with the app you're in (found from the topmost window on screen). Apps whose windows are all closed are left out. Some apps keep a closed window around, just hidden, so a window counts as open if it's visible on screen; or it's on another desktop or in full screen (checked with private SkyLight functions that window managers use) and isn't known to be closed; or its app reports it through Accessibility, which lists minimised windows but not closed ones. A hidden window whose app reports no windows is remembered as closed. That's learned while its desktop is in view (every 10 seconds of use, and after switching desktops), so it stays hidden from other desktops too. Each Accessibility question gives up after a quarter of a second, so a slow app can't freeze the switcher.
   - **Previews:** each card shows a capture of the app's biggest window through ScreenCaptureKit, up to 1200 pixels wide so it stays sharp on Retina screens. Some apps, Safari among them, stop drawing the covered parts of a window, so pictures that are a quarter or more pure black are thrown away and the last good one is kept. Every picture makes macOS show its screen-recording dot in the menu bar for a while, so by default pictures are only taken once at startup and around the switcher: the app you're in when it opens (the front card), and, after it closes, any app with no picture or one older than 2 minutes. Nothing is photographed during the swipe itself, and card pictures are painted in the background and reused, so opening stays quick. With `previewsOnlyWhenSwitcherOpens` off, the app you're in is also photographed shortly after you switch to it and every 5 seconds, a background sweep photographs a few other apps every 20 seconds, and nothing is photographed after a minute without input. Without a picture (or without permission), a card shows the app icon.
   - **Look:** the screen behind is blurred. The cards are drawn in real 3D with SceneKit, Apple's public 3D framework: each card is a curved piece of a ring with the picture painted on it, seen by a camera at the same height, so the ring curves only sideways. Real geometry with 4x multisampling gives smooth edges.
   - **Switching:** lifting your finger activates the app in front.
7. **The panel.** Built with SwiftUI inside a borderless window. The glass is an `NSVisualEffectView`, which blurs whatever is behind the window, with rounded corners; the tiles have a light edge that's brighter at the top. Panel sliders and edge slides use the same code path, so they stay in sync. Settings changed in the panel are saved with `UserDefaults`.
8. **Corner double taps.** With "Tap to click" on, each tap is also a click. While a finger is in a corner that has an action, clicks are held back (an event tap, which needs Accessibility). If a second tap follows, they're thrown away and the action runs; if not, they're sent on.
9. **Staying connected.** After the Mac wakes from sleep, the app reconnects to the trackpad, because the connection can go quiet during sleep.

## Permissions

- **Accessibility** is needed to stop corner double taps from also clicking where the pointer is. Without it, corners still work but their taps also click. When you run the app from Terminal, it's Terminal that needs the permission.
- **Screen Recording** is needed only for live previews in the app switcher.
- When you run the app from Terminal, macOS gives these permissions to Terminal. The installed copy asks for itself.
- **Making permissions stick across rebuilds:** macOS ties permissions to the app's signature, and every build otherwise gets a new temporary one, so a permission stops applying even though System Settings still shows it switched on. So the first time you run `install.sh`, it uses `make-cert.sh` to create a self-signed certificate called `MacGestures Dev` in your login keychain and trust it for code signing (macOS asks for your password once). From then on it signs every build with it, and the app is installed as a real app with the ID `com.dodo.macgestures`. To remove the certificate later, delete "MacGestures Dev" in Keychain Access.
- **If the panel shows orange dots even though you allowed MacGestures:** run `tccutil reset Accessibility com.dodo.macgestures; tccutil reset ScreenCapture com.dodo.macgestures`, also remove any older "MacGestures" entries in System Settings (select, click −), restart it with `launchctl kickstart -k gui/$(id -u)/com.dodo.macgestures`, and allow it again when asked.

## Limitations

- **Private frameworks.** Apple doesn't support `MultitouchSupport`, `DisplayServices` or `OSD`. A macOS update could break them, and apps that use them can't go on the Mac App Store.
- **Some audio outputs can't be controlled.** Certain HDMI monitors don't allow software volume control. The panel's Sound slider then shows "Not available".
- **Auto-brightness can undo your change.** If "Automatically adjust brightness" is on in System Settings > Displays, macOS may slowly move brightness back.
- **Corners belong to the side edges.** A slide that starts in the bottom-left or bottom-right corner is a brightness or volume slide, not the switcher.
- **Single clicks in an active corner arrive about half a second late.** To stop a corner double tap from also clicking where the pointer is, a click from a quick tap or press in a corner that has an action is held back until it's clear no second tap is coming. Set a corner to "Nothing" to remove the delay there, or turn off `blockCornerClicks`.
- **macOS's screen-recording dot** appears in the menu bar whenever the switcher takes pictures. macOS doesn't let apps hide it.
- **Only the default trackpad.** If you use both the built-in trackpad and a Magic Trackpad, only one of them is read.

## Debugging

Run it by hand with `./MacGestures --debug` (quit the installed copy first). Every step is printed in Terminal and also written to `debug.log` in the same folder.

## Ideas

- Brightness for external monitors
- Play/pause as a corner action
