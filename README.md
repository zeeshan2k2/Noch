# Noch

A native macOS music companion that automatically shows the current song and cover beside the MacBook notch. The left square displays real artwork, the right wing indicates playback, and a click opens the expanded player.

Requires macOS 15.4 or later. Open `Noch.xcodeproj`, select the **Noch** scheme, and run it. The app is named **Noch** in the window, Dock and menus. Its normal control window opens on launch and Dock reopen; the menu bar icon opens it directly too. Closing the window leaves detection running. The On/Off switch starts/stops detection and clears the player when off.

## Automatic detection

Keep using your installed YouTube Music app. **No browser extension, browser window, page reload or source connection is required for the default path.** Noch follows the system’s current Now Playing application, including media apps and browser players that publish their playback to macOS. If music is paused, its current track and cover stay visible and the bars stop.

The automatic path was tested against the installed Chrome-packaged YouTube Music app on this machine: actual title/artist, playback state, track updates, timeline and decodable cover artwork arrived through the new provider in a signed temporary diagnostic with **App Sandbox and Hardened Runtime enabled**. This does not establish every player or every OS version as compatible. The final GUI bundle still needs its normal Xcode Run and physical-notch/fullscreen checks.

The app uses [MediaRemote Adapter](https://github.com/ungive/mediaremote-adapter), approved by the owner, to access the private system Now Playing interface. Its source is pinned under `Vendor/MediaRemoteAdapter`; Xcode builds and embeds its framework, script and BSD-3-Clause license automatically. It is embedded without linking the private adapter into the GUI process. This is a direct-distribution architecture: future OS changes can break it, and App Store suitability is not claimed. SIP, App Sandbox and Hardened Runtime are not disabled.

Detection uses one event stream with bounded messages, bounded restart attempts, cancellation on Off, and sleep/wake recovery. The control window reports the actual detector state and has **Retry Detection**. The first launch after upgrading an earlier build selects this new automatic path; later explicit source choices are respected.

## Artwork, timeline and controls

The same live artwork appears in the left notch square, expanded player and main window. The source’s image bytes are decoded away from the UI thread with byte/dimension limits; missing art gets a neutral placeholder. Artwork from a previous track is cleared on a track change. A source preflight that omits art retains the existing cover only for the exact same source and track.

Play/pause, previous and next are enabled only when the source advertises them. A command checks the observed application, process and track before dispatch, and the helper checks them again immediately before sending. The UI waits for the actual playback state rather than treating an acknowledgment as success. Since the system interface targets its current player, source switching at command time remains a platform boundary; stale or unverifiable requests are rejected.

Position uses the source timestamp, playback rate and monotonic local interpolation. Unknown or stale timing stays unknown; paused/buffering playback stops advancing. Drag the timeline to seek when the source advertises an enabled seek command and a known duration. Noch commits one bounded seek on release and confirms the actual position; unsupported timelines stay read-only. Real seek/restore was verified against the installed YouTube Music app, preserving its paused state. Playback bars indicate state and do not record/analyze audio.

## Player interaction

The expanded content is 148 points tall (previously 205), plus the hardware-notch inset. One persistent cover grows from 24 to 52 points while the black silhouette transforms.

Click to open; controls and track changes keep it open. After the pointer enters the opened player, moving outside closes it with a restrained spring. Slider dragging is protected until release. Escape also closes it. Brief source gaps freeze the track/timeline and disable commands for up to one second rather than blinking the panel.

The same panel joins Spaces, fullscreen applications and Stage Manager. Geometry is retained through transient screen inventories, and visibility is reasserted after a Space change. Physical compositor behavior still needs checking on the owner's hardware.

Local/global mouse monitors handle clicks within the hardware-notch coordinates when macOS reports them. No Accessibility/Input Monitoring permission or oversized invisible target is added. The cutout has no usable display pixels; when the OS does not send a click there, use a software wing or the menu bar icon.

## Optional connections

**Advanced source connections** is collapsed by default. It contains the old Chrome extension and direct Apple Music/Spotify Automation adapters as optional fallbacks. These are not needed for the installed YouTube Music app when automatic detection works. Browser fallback is not launched unless explicitly enabled. Direct native adapters require macOS Automation consent when selected.

The optional Chrome setup bundles `NochBrowserExtension` and its native host. Use the in-app Set Up sheet only if you intentionally need that fallback. The extension’s fixed public key and existing bridge/configuration identifiers stay stable across the rename. Moving the app may require updating that optional host connection; the automatic system path does not have browser registration.

## Verification

```sh
./scripts/check.sh
```

This type-checks Swift/host source and runs temporary tests for system payload parsing, artwork/rate/timestamp handling, source priority, bounded framing, timeline behavior, off-state clearing, optional adapters, native-message framing, extension identity, framework embedding, license/script resources, scoped permissions and the Noch display name. It also tests stdout/stderr drainage, output-size limits, request cancellation and clean stream shutdown using local fixtures. It does not launch/install the GUI, change playback, register a browser host or request Automation access. The vendored adapter is separately compiled and its source is inspected before live diagnostic checks.

Real detection and artwork were verified with the installed YouTube Music app. An approved pause/resume diagnostic was skipped because that app was not actively playing when the test began; it left playback unchanged. Seeking was separately verified against the installed app, restoring its original position and paused state. Remaining manual checks: controls/scrubbing in the actual GUI, cover morph, physical-notch event delivery, pointer-exit dismissal, keyboard focus, display changes, fullscreen/Space swipes, Reduce Motion and sleep/wake.

Login registration is off until explicitly enabled. No listening history, microphone access, screen capture, audio recording, volume changes or library/playlist edits are used. Release packaging, distribution signing/notarization and publication remain separate tasks.
