<h1 align="center">Noch</h1>

<p align="center">
  Your music, right beside the notch.<br>
  A native macOS music companion with automatic playback detection, artwork, and controls.
</p>

<p align="center">
  macOS 15.4+ · Built with SwiftUI and AppKit
</p>

<p align="center">
  <a href="#features">Features</a> ·
  <a href="#installation">Installation</a> ·
  <a href="#usage">Usage</a> ·
  <a href="#privacy">Privacy</a> ·
  <a href="#contributing">Contributing</a>
</p>

## Features

- **Follow your music automatically.** Show the active song from apps and browser players that publish Now Playing information to macOS, including the installed YouTube Music app.
- **Keep the cover in view.** Real artwork sits beside the notch and grows into the expanded player when you click.
- **Control playback in place.** Play, pause, skip, and drag the timeline to seek when the current player supports those commands.
- **Stay with the player.** Controls keep the expanded view open while your pointer is inside. Moving outside closes it with an animation.
- **Add an Apple desktop widget.** Small and medium WidgetKit widgets show artwork, song details, progress, and playback controls in the macOS widget gallery.
- **Let the bars follow the sound.** Audio reaction analyzes system output locally to drive the notch bars.
- **Make it yours.** Toggle Noch, choose a music source, adjust playback bars, and optionally launch at login.
- **Use another connection when needed.** Advanced settings include Apple Music and Spotify Automation adapters and an optional Chrome extension.

Requires **macOS 15.4 or later**. Automatic detection depends on the player publishing its playback information to macOS; support varies by app.

## Installation

### Build from source

Development has been checked with **Xcode 27.1**.

```sh
git clone https://github.com/zeeshan2k2/Noch.git
cd Noch
open Noch.xcodeproj
```

1. Select the **Noch** scheme and **My Mac** destination.
2. Set your development team for **Noch** and **NochWidget** under **Signing & Capabilities**.
3. Configure the same **`group.com.Noch`** App Group for both targets. If you use a different group, update both entitlements and `MusicWidgetStorage.group` in `Shared/NativeMusicWidget.swift` together.
4. Press **⌘R** to build and run.

The app embeds the native widget extension and the playback adapter. Widget sharing requires valid App Group provisioning. Release packaging, notarization, and a downloadable installer are not included in these instructions.

## Usage

Launch Noch and play music in your usual app. Leave the source set to **Automatic** to follow macOS Now Playing. The default detection path needs no browser extension or page reload.

The main window opens on launch. Reopen it from the Dock or menu bar icon to change settings. Closing that window leaves music detection running; use **On/Off** to stop it.

| Action | Control |
| --- | --- |
| Open the player | Click a notch wing |
| Play or pause | Expanded player's center button |
| Previous or next track | Expanded player's skip buttons |
| Seek within a song | Drag and release the timeline, when supported |
| Close the player | Move the pointer outside, or press Escape |
| Open settings | Dock or menu bar icon |
| Retry automatic detection | **Retry Detection** in the main window |

Playback controls are available only when the source supports them. Missing artwork uses a placeholder, and paused songs retain their cover. The notch wings remain clickable; events in the physical camera cutout depend on macOS delivering them.

### Apple desktop widget

After running a signed build with its embedded extension, right-click the desktop, choose **Edit Widgets**, search for **Noch**, and add **Noch Music** in small or medium size. It also works in Notification Center.

Keep Noch running with detection enabled to supply current music. The widget shows artwork, title, artist, progress, and previous/play/pause/next controls. WidgetKit controls refresh timing, so updates may lag behind the notch. The widget timeline is read-only; use the notch player to scrub.

### Audio-reactive bars

**React to system audio** is enabled by default for new installs. Allow system-audio access when macOS requests it, or turn it off in Preferences. The four bars respond to the system output mix, including sounds from other apps. Disable the option to return to the regular playback animation. Reduce Motion disables reactive capture.

If the bars stay flat, check **System Settings → Privacy & Security → Screen & System Audio Recording**, then use **Retry Audio Access**. Signed-app capture and permission behavior still need manual verification.

### Defaults

| Setting | Default |
| --- | --- |
| Noch enabled | On |
| Music source | Automatic |
| Playback bars | On |
| React to system audio | On; requires macOS permission |
| Launch at login | Off until enabled |
| Advanced source connections | Optional |

## Privacy

Noch reads current playback information to display the song and send playback controls. It does not keep a listening history or require an account.

- The native widget shares a bounded current-song snapshot and artwork locally through an App Group.
- Audio reaction requires macOS system-audio permission and can be turned off in Preferences. It processes output locally without using the microphone, saving or uploading audio, or changing your volume or output routing.
- Direct Apple Music and Spotify adapters request macOS Automation permission when used.
- The Chrome extension is an optional fallback; automatic system detection does not require it.
- Turning Noch off stops detection and clears the displayed music.

## FAQ

### Does Noch only work with YouTube Music?

No. Automatic detection follows the system's current Now Playing app. The installed YouTube Music app has been verified locally; other players depend on what they expose to macOS.

### Do I need to install a browser extension?

The default automatic connection does not need one. The optional Chrome connection is available in advanced settings if you need a fallback.

### Does Noch work without a notch?

Yes. The player appears at the top of the display.

### Why is the desktop widget missing?

Build and run the app with the embedded **NochWidget** extension. Both targets need the same signing team and correctly provisioned App Group. Then look for **Noch** in **Edit Widgets**. Gallery registration must be checked with the signed app.

### Why are some controls unavailable?

Noch enables commands advertised by the current player. Seeking also requires a known duration. Commands check the current source and track to avoid acting on stale information.

## Development

Noch uses SwiftUI, AppKit, WidgetKit, App Intents, and Core Audio. Automatic detection uses the vendored [MediaRemote Adapter](https://github.com/ungive/mediaremote-adapter), pinned under `Vendor/MediaRemoteAdapter` with its BSD-3-Clause license.

The adapter accesses a private macOS interface. Future system updates may affect compatibility; this is a direct-distribution architecture, and App Store suitability is not established. App Sandbox and Hardened Runtime remain enabled.

Run checks from the repository root with Xcode selected as your active developer directory:

```sh
./scripts/check.sh
```

Checks cover app and widget source compilation, playback payloads, timeline behavior, source selection, process shutdown, optional browser integration, and project wiring. They do not install or launch the GUI, capture system audio, change playback, or register the widget.

Automatic metadata, artwork, and seeking have been verified against the installed YouTube Music app. The widget extension also builds unsigned. Signed widget registration, widget actions, audio permission/capture, physical-notch interaction, fullscreen Spaces, and display changes still require manual checks.

## Contributing

[Bug reports](https://github.com/zeeshan2k2/Noch/issues) and focused pull requests are welcome.

For bugs, include your macOS version, music app, steps to reproduce, and expected behavior. Use sample song information and remove personal details from logs.

For changes, describe the resulting behavior and run the relevant checks.

## License

A license has not yet been added for Noch's own source. The vendored MediaRemote Adapter retains its separate BSD-3-Clause license.
