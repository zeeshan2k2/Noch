import SwiftUI

struct ArtworkView: View {
    let store: PlaybackStore
    var body: some View {
        Group {
            if let artwork = store.artwork {
                Image(nsImage: artwork).resizable().scaledToFit()
            } else {
                RoundedRectangle(cornerRadius: 6).fill(.white.opacity(0.1))
                    .overlay(Image(systemName: "music.note").foregroundStyle(.secondary))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .accessibilityHidden(true)
    }
}

struct PlaybackBars: View {
    let playing: Bool
    let enabled: Bool
    var reactive: Bool = false
    var appearance = WaveAppearance()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 15, paused: !playing || !enabled || reduceMotion)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 2.5) {
                ForEach(0..<4) { index in
                    let height = reactive
                        ? 3 + (playing && enabled && !reduceMotion ? 18 * AudioReactiveMeter.shared.levels[index] : 0)
                        : (playing && enabled && !reduceMotion ? 6 + 13 * (0.5 + 0.5 * sin(time * 4.2 + Double(index) * 1.8)) : Double([6, 13, 10, 7][index]))
                    Capsule().fill(appearance.barColor(index, time: time, animate: playing && enabled && !reduceMotion).color)
                        .frame(width: 3, height: height)
                }
            }
            .frame(width: 24, height: 24)
        }
        .accessibilityLabel(playing ? "Playing" : "Paused")
    }
}

struct CompactPlayerView: View {
    let playback: PlaybackStore
    let presentation: NotchPresentationStore
    let preferences: PreferencesStore
    let expand: () -> Void
    var body: some View {
        Button(action: expand) {
            HStack(spacing: 0) {
                Color.clear.frame(width: 24, height: 24).frame(width: 42)
                Spacer(minLength: 0)
                PlaybackBars(playing: playback.isPlaying, enabled: preferences.playbackBars, reactive: preferences.audioReactiveBars, appearance: preferences.waveAppearance).frame(width: 42)
            }
            .frame(width: presentation.geometry.compactSize.width, height: presentation.geometry.compactSize.height)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Open Noch player. \(playback.snapshot?.track?.title ?? "")")
    }
}

struct ExpandedPlayerView: View {
    let playback: PlaybackStore
    let presentation: NotchPresentationStore
    let preferences: PreferencesStore
    let openSettings: () -> Void
    var body: some View {
        VStack(spacing: 10) {
            if let snapshot = playback.snapshot, let track = snapshot.track {
                HStack(spacing: 12) {
                    // The cover is one persistent view in NotchPlayerView, so its
                    // position and size morph instead of fading between two images.
                    Color.clear.frame(width: NotchGeometry.expandedArtworkSide, height: NotchGeometry.expandedArtworkSide)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(track.title.isEmpty ? "Unknown title" : track.title)
                            .font(.system(size: 17, weight: .semibold)).lineLimit(1)
                        Text(track.artist.isEmpty ? "Unknown artist" : track.artist)
                            .font(.system(size: 13)).foregroundStyle(.gray).lineLimit(1)
                        if playback.isPreview { Text("PREVIEW").font(.system(size: 8, weight: .bold)).foregroundStyle(.orange) }
                    }
                    Spacer(minLength: 4)
                    if snapshot.status == .buffering { ProgressView().controlSize(.small) }
                    else { PlaybackBars(playing: playback.isPlaying, enabled: preferences.playbackBars, reactive: preferences.audioReactiveBars, appearance: preferences.waveAppearance) }
                }
                PlayerTimelineView(playback: playback, presentation: presentation)
                HStack(spacing: 42) {
                    control("backward.end.fill", label: "Previous track", command: .previous)
                    control(playback.isPlaybackActive ? "pause.fill" : "play.fill",
                            label: playback.isPlaybackActive ? "Pause" : "Play",
                            command: playback.isPlaybackActive ? .pause : .play)
                    control("forward.end.fill", label: "Next track", command: .next)
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "music.note.list").font(.system(size: 22)).foregroundStyle(.orange)
                    Text("Your music, at a glance").font(.system(size: 17, weight: .semibold))
                    Text(playback.connectionMessage).font(.system(size: 11)).foregroundStyle(.gray)
                        .multilineTextAlignment(.center).lineLimit(2)
                    Button("Open Noch", action: openSettings).buttonStyle(.bordered).controlSize(.small)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(.horizontal, NotchGeometry.horizontalPadding)
        .padding(.top, NotchGeometry.contentTopPadding).padding(.bottom, 10)
        .frame(height: NotchGeometry.expandedContentHeight, alignment: .top)
        .overlay(alignment: .bottom) {
            if let error = playback.commandError {
                Text(error).font(.system(size: 9)).foregroundStyle(.orange).lineLimit(1)
                    .padding(.horizontal, 16).padding(.bottom, 3).help(error)
            }
        }
        .foregroundStyle(.white).preferredColorScheme(.dark)
    }
    private func control(_ symbol: String, label: String, command: PlaybackCommand) -> some View {
        Button { playback.send(command) } label: {
            Image(systemName: symbol).font(.system(size: 19, weight: .semibold)).frame(width: 36, height: 30)
        }
        .buttonStyle(.plain).disabled(!playback.canSend(command)).accessibilityLabel(label).help(label)
    }
}

private struct PlayerTimelineView: View {
    let playback: PlaybackStore
    let presentation: NotchPresentationStore
    @State private var draft: Double?
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { _ in
            let duration = playback.snapshot?.duration
            let position = draft ?? playback.position
            HStack(spacing: 8) {
                Text(time(position)).monospacedDigit().frame(width: 34, alignment: .leading)
                if let duration, duration > 0, playback.snapshot?.capabilities.contains(.seek) == true || presentation.isInteracting {
                    Slider(value: Binding(get: { min(duration, max(0, draft ?? playback.position ?? 0)) }, set: { draft = $0 }),
                           in: 0...duration, onEditingChanged: { editing in
                        presentation.isInteracting = editing
                        if editing { if draft == nil { draft = playback.position ?? 0 } }
                        else if let target = draft, playback.canSend(.seek) { playback.seek(to: target) }
                        else { draft = nil }
                    })
                    .tint(.orange).controlSize(.mini).frame(height: 14)
                    .disabled(!playback.canSend(.seek) && !presentation.isInteracting)
                    .accessibilityLabel("Playback position").accessibilityValue(time(position))
                    .accessibilityAdjustableAction { direction in
                        guard playback.canSend(.seek) else { return }
                        let delta: Double = direction == .increment ? 5 : -5
                        playback.seek(to: min(duration, max(0, (playback.position ?? 0) + delta)))
                    }
                } else {
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.white.opacity(0.25))
                            Capsule().fill(.orange).frame(width: geometry.size.width * progress(position, duration))
                        }
                    }.frame(height: 3).accessibilityLabel("Playback progress, seeking unavailable")
                }
                Text(duration.map { "−" + time(max(0, $0 - (position ?? 0))) } ?? "–:––")
                    .monospacedDigit().frame(width: 38, alignment: .trailing)
            }.font(.system(size: 11)).foregroundStyle(.gray).frame(height: 16)
        }
        .onChange(of: playback.isSending) { _, sending in if !sending { draft = nil } }
        .onChange(of: playback.snapshot?.track?.id) { _, _ in draft = nil; presentation.isInteracting = false }
        .onChange(of: playback.snapshot?.duration) { _, duration in
            if duration == nil { draft = nil; presentation.isInteracting = false }
        }
        .onDisappear { presentation.isInteracting = false }
    }
    private func progress(_ position: Double?, _ duration: Double?) -> Double {
        guard let position, let duration, duration > 0 else { return 0 }
        return min(1, max(0, position / duration))
    }
    private func time(_ seconds: Double?) -> String {
        guard let seconds, seconds.isFinite else { return "–:––" }
        let value = Int(max(0, min(seconds, 86400 * 365)))
        return String(format: "%d:%02d", value / 60, value % 60)
    }
}

struct NotchPlayerView: View {
    let playback: PlaybackStore
    let presentation: NotchPresentationStore
    let preferences: PreferencesStore
    let expand: () -> Void
    let openSettings: () -> Void
    let surfaceSizeChanged: (CGSize) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        let size = presentation.visibleSize
        ZStack(alignment: .topLeading) {
            UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: presentation.expanded ? 22 : 15,
                                   bottomTrailingRadius: presentation.expanded ? 22 : 15, topTrailingRadius: 0)
                .fill(.black).frame(width: size.width, height: size.height)
            if presentation.expanded {
                ExpandedPlayerView(playback: playback, presentation: presentation, preferences: preferences, openSettings: openSettings)
                    .frame(width: presentation.geometry.expandedSize.width)
                    .padding(.top, presentation.geometry.topInset).transition(.opacity)
            } else if playback.hasTrack {
                CompactPlayerView(playback: playback, presentation: presentation, preferences: preferences, expand: expand)
                    .transition(.opacity)
            }
            if playback.hasTrack {
                let side: CGFloat = presentation.expanded ? NotchGeometry.expandedArtworkSide : 24
                ArtworkView(store: playback).frame(width: side, height: side)
                    .offset(x: presentation.expanded ? NotchGeometry.horizontalPadding : 9,
                            y: presentation.expanded ? presentation.geometry.topInset + NotchGeometry.contentTopPadding : (presentation.geometry.compactSize.height - 24) / 2)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading).clipped()
        .modifier(SurfaceMeasurement(width: size.width, height: size.height, report: surfaceSizeChanged))
        .animation(reduceMotion ? .easeInOut(duration: 0.12) : .spring(duration: 0.34, bounce: 0.02), value: presentation.expanded)
        .frame(width: presentation.geometry.expandedSize.width, height: presentation.geometry.expandedSize.height, alignment: .top)
    }
}

// Report the interpolated silhouette size, so transparent parts of the fixed
// AppKit window pass clicks through even while the player is transforming.
private struct SurfaceMeasurement: AnimatableModifier {
    var width: CGFloat
    var height: CGFloat
    let report: (CGSize) -> Void
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(width, height) }
        set { width = newValue.first; height = newValue.second }
    }
    func body(content: Content) -> some View {
        content.background(SurfaceReporter(size: CGSize(width: width, height: height), report: report)
            .frame(width: 0, height: 0))
    }
}

private struct SurfaceReporter: NSViewRepresentable {
    let size: CGSize
    let report: (CGSize) -> Void
    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ view: NSView, context: Context) { report(size) }
}
