#!/bin/zsh
set -eu
cd "${0:A:h:h}"
CHECK_DIR=$(mktemp -d /tmp/noch-check.XXXXXX)
trap 'rm -rf "$CHECK_DIR"' EXIT
xcrun swiftc -typecheck -parse-as-library -swift-version 5 -target arm64-apple-macos15.4 -module-cache-path "$CHECK_DIR/cache" $(rg --files Noch Shared -g '*.swift')
xcrun swiftc -typecheck -parse-as-library -target arm64-apple-macos15.4 -module-cache-path "$CHECK_DIR/cache" Shared/NativeMusicWidget.swift NochWidget/NochMusicWidget.swift
xcrun swiftc -parse-as-library -target arm64-apple-macos15.4 -module-cache-path "$CHECK_DIR/cache" Shared/NativeMusicWidget.swift Tests/WidgetChecks.swift -o "$CHECK_DIR/widget-checks"
"$CHECK_DIR/widget-checks"
xcrun swiftc -parse-as-library -target arm64-apple-macos15.4 -module-cache-path "$CHECK_DIR/cache" Noch/Player/WaveAppearance.swift Tests/WaveAppearanceChecks.swift -o "$CHECK_DIR/wave-checks"
"$CHECK_DIR/wave-checks"
xcrun swiftc -parse-as-library -module-cache-path "$CHECK_DIR/cache" Noch/Audio/AudioBarMotion.swift Tests/AudioBarMotionChecks.swift -o "$CHECK_DIR/audio-bar-checks"
"$CHECK_DIR/audio-bar-checks"
xcrun swiftc -typecheck -module-cache-path "$CHECK_DIR/cache" NativeHost/main.swift
xcrun swiftc -parse-as-library -target arm64-apple-macos15.4 -module-cache-path "$CHECK_DIR/cache" \
  Noch/Media/MediaModels.swift Noch/Media/PlaybackStore.swift Noch/Media/ArtworkLoader.swift \
  Noch/Notch/NotchGeometry.swift Noch/Media/SourceSelection.swift Noch/Media/ScriptedMediaProvider.swift Noch/Media/SystemMediaPayload.swift Tests/CoreChecks.swift -o "$CHECK_DIR/core-checks"
xcrun swiftc -parse-as-library -target arm64-apple-macos15.4 -module-cache-path "$CHECK_DIR/cache" \
  Noch/Media/MediaModels.swift Noch/Media/SystemMediaPayload.swift Noch/Media/SystemAdapterProcess.swift \
  Noch/Media/SystemMediaProvider.swift Tests/SystemProcessChecks.swift -o "$CHECK_DIR/system-process-checks"
"$CHECK_DIR/system-process-checks"
"$CHECK_DIR/core-checks"
xcrun swiftc -module-cache-path "$CHECK_DIR/cache" NativeHost/main.swift -o "$CHECK_DIR/native-host"
python3 Tests/relay-checks.py "$CHECK_DIR/native-host"
node --check BrowserExtension/NochBrowserExtension/page-identity.js
node --check BrowserExtension/NochBrowserExtension/adapter.js
node --check BrowserExtension/NochBrowserExtension/background.js
node Tests/adapter-checks.cjs
python3 -c 'import ast; from pathlib import Path; ast.parse(Path("scripts/register-host.py").read_text())' 
python3 Tests/project-checks.py
plutil -lint Noch.xcodeproj/project.pbxproj Noch/Noch.entitlements
