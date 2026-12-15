# MediaRemote Adapter

Source: https://github.com/ungive/mediaremote-adapter
Pinned revision: 9e9dcbe4f05e322a35e818c256b3e960c3a74f28
License: BSD-3-Clause; see LICENSE. The source is vendored at this revision with the local change below.

Noch builds the Objective-C framework as an Xcode dependency, embeds/signs it without linking it into the GUI, and bundles the Perl bridge and license. It does not build or run the synthetic playback test client. The app supplies bounded parsing, process lifecycle, playback identity validation and command confirmation.

The owner explicitly approved the private system Now Playing integration on 2026-12-15. This is a direct-distribution dependency, subject to OS compatibility changes. No upstream auto-signing CMake hook is used; Xcode uses the app's configured signing identity when embedding the framework.

Local change: src/adapter/send.m checks NOCH_EXPECTED_* source/track/process identity, enabled capabilities and desired play state immediately before dispatch. This prevents stale controls from blindly targeting another system player. Native commands always set these guards; no force option is used.

Player interaction revision: seek.m now shares the source/track/process/capability guard from send.m through adapter/noch_guard.h and clamps seeks against the source's current known duration. The GUI sends one seek on release rather than per drag frame. No forced/global media-key fallback is used.
