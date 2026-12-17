import SwiftUI
import ServiceManagement

/// The primary control window, shown at launch and whenever the app is reopened.
struct SettingsView: View {
    @Bindable var preferences: PreferencesStore
    let playback: PlaybackStore
    let sources: MediaSourceHub
    let browserSetup: BrowserConnectionSetup
    let setEnabled: (Bool) -> Void
    let showPlayer: () -> Void
    @State private var showingBrowserSetup = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 12) {
                    Image(nsImage: NSApplication.shared.applicationIconImage).resizable().scaledToFit()
                        .frame(width: 52, height: 52)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Noch").font(.system(size: 26, weight: .bold))
                        Text("Your music, right beside the notch.").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle(preferences.isEnabled ? "On" : "Off", isOn: Binding(get: { preferences.isEnabled }, set: setEnabled))
                        .toggleStyle(.switch).fixedSize().accessibilityLabel("Enable Noch")
                }
                nowPlaying
                VStack(alignment: .leading, spacing: 8) {
                    Label("Apple desktop widget", systemImage: "square.grid.2x2").font(.headline)
                    Picker("Widget accent", selection: $preferences.widgetAppearance.accent) {
                        ForEach(WidgetAccent.allCases) { choice in Text(choice.title).tag(choice) }
                    }
                    Picker("Widget background", selection: $preferences.widgetAppearance.background) {
                        ForEach(WidgetBackground.allCases) { choice in Text(choice.title).tag(choice) }
                    }
                    Text("Colors apply to all Noch widgets.").font(.caption).foregroundStyle(.secondary)
                    Text("Right-click your desktop → Edit Widgets → Noch → Noch Music. Choose small or medium.")
                        .font(.callout).foregroundStyle(.secondary)
                    Text("Widget updates are scheduled by macOS. Open Noch for live scrubbing.").font(.caption).foregroundStyle(.secondary)
                    Text(NativeWidgetStatus.shared.message).font(.caption).foregroundStyle(.secondary)
                    Button("Refresh Widget") { NativeWidgetStatus.shared.refresh?() }.controlSize(.small)
                }.padding(18).background(.background, in: RoundedRectangle(cornerRadius: 16))
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label("Automatic detection", systemImage: "waveform").font(.headline)
                        Spacer()
                        Button("Retry Detection") { sources.retryDetection() }.controlSize(.small)
                            .disabled(!preferences.isEnabled)
                    }
                    Text("Keep using the YouTube Music app or your usual media player. Noch reads the current song automatically.")
                        .font(.callout).foregroundStyle(.secondary)
                    Text(sources.messages[.system] ?? (preferences.isEnabled ? "Starting automatic detection…" : "Detection is off."))
                        .font(.caption).foregroundStyle(sources.selectedSource == .system ? Color.green : .secondary)
                }
                .padding(18).background(.background, in: RoundedRectangle(cornerRadius: 16))
                DisclosureGroup("Advanced source connections (optional)") {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("YouTube Music does not need these connections when automatic detection is working.")
                            .font(.caption).foregroundStyle(.secondary)
                        Picker("Use", selection: Binding(get: { sources.preferredSource }, set: { sources.choose($0) })) {
                            ForEach(MusicSource.allCases) { source in Text(source.title).tag(source) }
                        }
                        sourceRow(.browser, subtitle: sources.messages[.browser] ?? "Optional browser extension fallback.", action: "Set Up") {
                            if !preferences.isEnabled { setEnabled(true) }
                            sources.enableBrowserFallback()
                            showingBrowserSetup = true
                        }
                        Divider()
                        sourceRow(.appleMusic, subtitle: sources.messages[.appleMusic] ?? "Optional direct Music connection using Automation.", action: preferences.appleMusicEnabled ? "Reconnect" : "Connect") {
                            if !preferences.isEnabled { setEnabled(true) }
                            sources.enableNative(.appleMusic)
                        }
                        Divider()
                        sourceRow(.spotify, subtitle: sources.messages[.spotify] ?? "Optional direct Spotify connection using Automation.", action: preferences.spotifyEnabled ? "Reconnect" : "Connect") {
                            if !preferences.isEnabled { setEnabled(true) }
                            sources.enableNative(.spotify)
                        }
                    }.padding(.top, 12)
                }
                .padding(18).background(.background, in: RoundedRectangle(cornerRadius: 16))
                DisclosureGroup("Preferences") {
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle("Animate playback bars", isOn: $preferences.playbackBars)
                        waveColorSettings
                        Toggle("React to system audio", isOn: $preferences.audioReactiveBars)
                        Text("Uses system output, including other sounds playing on your Mac. No microphone or audio files.").font(.caption).foregroundStyle(.secondary)
                        if preferences.audioReactiveBars {
                            Text(AudioReactiveMeter.shared.status).font(.caption).foregroundStyle(.secondary)
                            HStack {
                                Button("Allow System Audio") { AudioReactiveMeter.shared.requestAccess() }
                                Button("Open Audio Permissions") { AudioReactiveMeter.shared.openPermissions() }
                            }.controlSize(.small)
                            Text("Allow System Audio requests macOS permission directly. If access was previously denied, open Audio Permissions and enable Noch. Returning here retries automatically.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Toggle("Open Noch at login", isOn: Binding(get: { preferences.loginEnabled }, set: { preferences.setLoginEnabled($0) }))
                        Text(preferences.loginStatus).font(.caption).foregroundStyle(.secondary)
                        if preferences.loginStatus.contains("Approval") {
                            Button("Open Login Items") { SMAppService.openSystemSettingsLoginItems() }
                        }
                        if let error = preferences.loginError { Text(error).font(.caption).foregroundStyle(.red) }
                        Text("Uses the built-in notch when available. Respects Reduce Motion. No listening history is stored.")
                            .font(.caption).foregroundStyle(.secondary)
                    }.padding(.top, 12)
                }
                .padding(18).background(.background, in: RoundedRectangle(cornerRadius: 16))
            }.padding(26)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .frame(minWidth: 590, idealWidth: 620, minHeight: 570, idealHeight: 640)
        .onAppear { preferences.refreshLoginStatus() }
        .onChange(of: preferences.audioReactiveBars) { _, _ in AudioReactiveMeter.shared.configure(enabled: preferences.audioReactiveBars && preferences.playbackBars, playing: playback.isPlaying) }
        .onChange(of: preferences.playbackBars) { _, _ in AudioReactiveMeter.shared.configure(enabled: preferences.audioReactiveBars && preferences.playbackBars, playing: playback.isPlaying) }
        .sheet(isPresented: $showingBrowserSetup) { BrowserSetupView(setup: browserSetup) }
    }
    private var waveColorSettings: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Picker("Wave colors", selection: $preferences.waveAppearance.mode) {
                    ForEach(WaveColorMode.allCases) { mode in Text(mode.title).tag(mode) }
                }.frame(maxWidth: 300)
                Spacer()
                PlaybackBars(playing: playback.isPlaying, enabled: preferences.playbackBars,
                             reactive: preferences.audioReactiveBars, appearance: preferences.waveAppearance)
            }
            if preferences.waveAppearance.mode == .solid {
                ColorPicker("Wave color", selection: Binding(get: { preferences.waveAppearance.solid.color },
                    set: { preferences.waveAppearance.solid = WaveColor($0) }), supportsOpacity: false)
            } else {
                HStack(spacing: 16) {
                    ForEach(0..<4) { index in
                        ColorPicker("\(index + 1)", selection: Binding(get: { preferences.waveAppearance.palette[index].color },
                            set: { preferences.waveAppearance.palette[index] = WaveColor($0) }), supportsOpacity: false)
                            .accessibilityLabel("Wave palette color \(index + 1)")
                    }
                }
                if preferences.waveAppearance.mode == .cycle {
                    HStack {
                        Text("Cycle duration")
                        Slider(value: $preferences.waveAppearance.cycleDuration, in: 4...24, step: 1)
                            .accessibilityLabel("Color cycle duration")
                        Text("\(Int(preferences.waveAppearance.cycleDuration))s").monospacedDigit().frame(width: 28)
                    }
                    Text("Smoothly cycles through your palette while music plays. Respects Reduce Motion.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Button("Reset wave colors") {
                preferences.waveAppearance.solid = .orange
                preferences.waveAppearance.palette = WaveColor.palette
            }.controlSize(.small)
        }
    }
    private var nowPlaying: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Circle().fill(preferences.isEnabled ? (playback.hasTrack ? Color.green : .orange) : .gray).frame(width: 7, height: 7)
                Text(!preferences.isEnabled ? "NOCHY IS OFF" : playback.isPreview ? "DEMO PREVIEW" : playback.hasTrack ? "NOW PLAYING" : "WAITING FOR MUSIC")
                    .font(.system(size: 10, weight: .semibold)).tracking(1.4)
                Spacer()
                if let name = playback.snapshot?.sourceName { Text(name).font(.caption).foregroundStyle(.gray) }
            }
            HStack(spacing: 16) {
                ArtworkView(store: playback).frame(width: 72, height: 72)
                VStack(alignment: .leading, spacing: 5) {
                    Text(playback.snapshot?.track?.title ?? (preferences.isEnabled ? "Waiting for playback" : "Ready when you are"))
                        .font(.system(size: 21, weight: .semibold)).lineLimit(1)
                    Text(playback.snapshot?.track?.artist ?? (preferences.isEnabled ? "Play a song in your music app." : "Turn Noch on to display your music."))
                        .font(.callout).foregroundStyle(.gray).lineLimit(2)
                    if playback.hasTrack, let message = playback.artworkMessage { Text(message).font(.caption2).foregroundStyle(.gray) }
                }
                Spacer(minLength: 0)
            }
            if playback.hasTrack {
                HStack(spacing: 24) {
                    transport("backward.end.fill", label: "Previous track", command: .previous)
                    transport(playback.isPlaybackActive ? "pause.fill" : "play.fill", label: playback.isPlaybackActive ? "Pause" : "Play", command: playback.isPlaybackActive ? .pause : .play)
                    transport("forward.end.fill", label: "Next track", command: .next)
                    Spacer()
                    Button("Open Notch Player", action: showPlayer).buttonStyle(.bordered).controlSize(.small)
                }
            } else { Text(playback.connectionMessage).font(.caption).foregroundStyle(.gray).fixedSize(horizontal: false, vertical: true) }
            if playback.isPreview { Text("Sample song only. Exit demo from the Noch menu to connect live music.").font(.caption).foregroundStyle(.orange) }
            if let error = playback.commandError { Text(error).font(.caption).foregroundStyle(.orange) }
        }
        .foregroundStyle(.white).padding(20).background(.black, in: RoundedRectangle(cornerRadius: 18))
    }
    private func transport(_ image: String, label: String, command: PlaybackCommand) -> some View {
        Button { playback.send(command) } label: { Image(systemName: image).font(.system(size: 18)).frame(width: 28, height: 28) }
            .buttonStyle(.plain).disabled(!playback.canSend(command)).accessibilityLabel(label)
    }
    private func sourceRow(_ source: MusicSource, subtitle: String, action: String, perform: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: source.symbol).font(.system(size: 18)).foregroundStyle(.orange).frame(width: 26)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(source.title).font(.system(size: 13, weight: .semibold))
                    if sources.selectedSource == source && playback.hasTrack { Text("ACTIVE").font(.system(size: 8, weight: .bold)).foregroundStyle(.green) }
                }
                Text(subtitle).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button(action, action: perform).controlSize(.small)
        }.padding(.vertical, 3)
    }
}

private struct BrowserSetupView: View {
    @Bindable var setup: BrowserConnectionSetup
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Connect Chrome").font(.title2.bold())
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            Text("One-time setup for YouTube, YouTube Music, Spotify Web, SoundCloud and other web players that expose media metadata.")
                .font(.callout).foregroundStyle(.secondary)
            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    Text("1. Add the Noch extension").font(.headline)
                    Text("In Chrome Extensions, enable Developer mode, click Load unpacked, and choose the NochBrowserExtension folder. You can copy its path below.").font(.callout)
                    HStack {
                        Button("Open Chrome Extensions") { setup.openExtensions() }
                        Button("Show Folder") { setup.showExtension() }
                        Button("Copy Path") { setup.copyExtensionPath() }
                    }.controlSize(.small)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(6)
            }
            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    Text("2. Finish the connection").font(.headline)
                    Text("Choose Chrome’s NativeMessagingHosts folder to save Noch’s connection file. Then reload the extension and your music tab.").font(.callout)
                    Button(setup.registered ? "Update Connection" : "Finish Connection") { setup.registerBridge() }
                        .buttonStyle(.borderedProminent).tint(.orange)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(6)
            }
            Text("For other HTTPS music sites, click the Noch extension icon in that tab. Access applies to the tab you choose; protected players may expose artwork without transport controls.")
                .font(.caption).foregroundStyle(.secondary)
            Text(setup.message).font(.caption).fixedSize(horizontal: false, vertical: true)
            if let error = setup.error { Text(error).font(.caption).foregroundStyle(.red).textSelection(.enabled) }
            if setup.registered { Button("Remove Chrome Connection", role: .destructive) { setup.removeBridge() }.controlSize(.small) }
        }.padding(24).frame(width: 560)
    }
}
