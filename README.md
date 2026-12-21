<p align="center">
  <img src="assets/app-icon-source.png" width="128" height="128" alt="Noch app icon">
</p>

<h1 align="center">Noch</h1>

<p align="center">
  Your music, right beside the notch.<br>
  A native macOS music companion with automatic playback detection, artwork, and controls.
</p>

<p align="center">
  <a href="https://github.com/zeeshan2k2/Noch/releases/latest/download/Noch.dmg"><strong>Download for macOS</strong></a><br>
  v1.0.2 · macOS 15.4+ · Apple Silicon &amp; Intel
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
- **Make it yours.** Choose solid, multicolor, or smoothly cycling notch waves. Customize the four-color palette and cycle speed, toggle Noch, choose a source, and optionally launch at login.
- **Use another connection when needed.** Advanced settings include Apple Music and Spotify Automation adapters and an optional Chrome extension.

Requires **macOS 15.4 or later**. Automatic detection depends on the player publishing its playback information to macOS; support varies by app.

## Installation

### Download

**[Download Noch.dmg](https://github.com/zeeshan2k2/Noch/releases/latest/download/Noch.dmg)** — version 1.0.2, universal app for Apple Silicon and Intel Macs running macOS 15.4 or later.

1. Open the DMG and drag **Noch** into **Applications**.
2. Launch Noch from Applications and play music in your usual app.
3. Allow **System Audio Recording** when prompted for reactive waves. This is optional; playback detection and controls work without it.
4. To add the desktop widget, right-click the desktop → **Edit Widgets** → **Noch**.

To update, quit Noch and replace the app in Applications. Settings are stored separately.

This release is signed with an **Apple Development** certificate and is **not notarized by Apple**. If macOS blocks it, follow [Apple’s instructions for opening an app from an unidentified developer](https://support.apple.com/en-us/102445). Only proceed if you trust the download.

[Release notes and SHA-256 checksum](https://github.com/zeeshan2k2/Noch/releases/tag/v1.0.2) are available on the release page.

### Build from source

Development has been checked with **Xcode 27.1**.

```sh
git clone https://github.com/zeeshan2k2/Noch.git
cd Noch
open Noch.xcodeproj
```

1. Select the **Noch** scheme and **My Mac** destination.
2. Set your development team for **Noch** and **NochWidget** under **Signing & Capabilities**.
3. Both targets use **`$(DEVELOPMENT_TEAM).com.Noch.shared`**, expanded from your signing team. Keep their signing teams identical; this macOS group does not need separate group provisioning.
4. Press **⌘R** to build and run.

The app embeds the native widget extension and the playback adapter. Widget sharing requires the same signing team on the app and extension. The packaged release uses the same app and widget sharing configuration.

To create a local universal DMG using a certificate in your keychain:

```sh
NOCH_SIGNING_IDENTITY="Apple Development: Your Name (CERTIFICATE_ID)" \
  ./scripts/create-dmg.sh ./dist/Noch.dmg
```

For a different signing team, also set `NOCH_DEVELOPMENT_TEAM` to your Team ID. The script verifies signatures, embedded components, both architectures, and built metadata before creating the DMG and checksum. It refuses ad-hoc signing and existing output files. Public Developer ID distribution also requires notarization; the script does not notarize.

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

Choose **Widget accent** and **Widget background** in Noch’s **Apple desktop widget** settings. These saved choices apply to all Noch widgets.

Keep Noch running with detection enabled to supply current music. The widget shows artwork, title, artist, progress, and previous/play/pause/next controls. WidgetKit controls refresh timing, so updates may lag behind the notch. The widget timeline is read-only; use the notch player to scrub.

### Audio-reactive bars

**React to system audio** is enabled by default for new installs. Allow system-audio access when macOS requests it, or turn it off in Preferences. The four bars respond to the system output mix, including sounds from other apps. Disable the option to return to the regular playback animation. Reduce Motion disables reactive capture.

**Allow System Audio** starts the native macOS permission request, even while playback is paused. macOS controls the consent dialog and any authentication it requires. If you previously denied access, click **Open Audio Permissions** and enable Noch under **System Audio Recording Only**. Returning to Noch retries capture automatically. Noch does not reset existing permission choices.

### Wave colors

In Preferences, choose **Solid**, **Multicolor**, or **Color Cycle** under **Wave colors**. Pick a solid color, or edit the four palette colors used by multicolor and cycling modes. The starting palette is purple, orange, blue, and pink; cycle duration is adjustable from 4–24 seconds. Choices are saved between launches and appear in both notch sizes. Reduce Motion keeps cycling colors static.

### Defaults

| Setting | Default |
| --- | --- |
| Noch enabled | On |
| Music source | Automatic |
| Playback bars | On |
| Wave colors | Solid orange |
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

Build and run the app with the embedded **NochWidget** extension. Both targets need the same signing team and matching team-prefixed App Group. Then look for **Noch** in **Edit Widgets**. Gallery registration must be checked with the signed app.

### Why are some controls unavailable?

Noch enables commands advertised by the current player. Seeking also requires a known duration. Commands check the current source and track to avoid acting on stale information.

## Development

Noch uses SwiftUI, AppKit, WidgetKit, App Intents, and Core Audio. Automatic detection uses the vendored [MediaRemote Adapter](https://github.com/ungive/mediaremote-adapter), pinned under `Vendor/MediaRemoteAdapter` with its BSD-3-Clause license.

The adapter accesses a private macOS interface. Future system updates may affect compatibility; this is a direct-distribution architecture, and App Store suitability is not established. App Sandbox and Hardened Runtime remain enabled.

Run checks from the repository root with Xcode selected as your active developer directory:

```sh
./scripts/check.sh
```

Checks cover app and widget source compilation, playback payloads, timeline behavior, source selection, process shutdown, optional browser integration, and project wiring. After building, `python3 Tests/built-app-checks.py /path/to/Noch.app` also verifies the final audio permission message and expanded shared-group metadata. They do not install or launch the GUI, capture system audio, change playback, or register the widget.

Automatic metadata, artwork, and seeking have been verified against the installed YouTube Music app. Native widget sharing and audio reaction have also been confirmed by the owner. App and widget signed builds and cross-process sharing fixtures pass. The first-use permission prompt and refreshed widget layout still need checking in the running app; development checks do not reset existing permissions.

## Contributing

[Bug reports](https://github.com/zeeshan2k2/Noch/issues) and focused pull requests are welcome.

For bugs, include your macOS version, music app, steps to reproduce, and expected behavior. Use sample song information and remove personal details from logs.

For changes, describe the resulting behavior and run the relevant checks.

## License

A license has not yet been added for Noch's own source. The vendored MediaRemote Adapter retains its separate BSD-3-Clause license.
