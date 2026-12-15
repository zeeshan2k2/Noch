import SwiftUI
import WidgetKit

struct MusicEntry: TimelineEntry { let date: Date; let state: MusicWidgetState }
struct MusicTimeline: TimelineProvider {
    func placeholder(in context: Context) -> MusicEntry { MusicEntry(date: .now, state: .empty) }
    func getSnapshot(in context: Context, completion: @escaping (MusicEntry) -> Void) {
        completion(MusicEntry(date: .now, state: MusicWidgetStorage.read().displayed(at: .now)))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<MusicEntry>) -> Void) {
        let state = MusicWidgetStorage.read()
        let expiry = state.connected ? state.date.addingTimeInterval(120) : Date().addingTimeInterval(300)
        var entries = [MusicEntry(date: .now, state: state.displayed(at: .now))]
        if expiry > Date(), !state.session.isEmpty {
            entries.append(MusicEntry(date: expiry, state: state.displayed(at: expiry)))
        }
        completion(Timeline(entries: entries, policy: .after(Date().addingTimeInterval(60))))
    }
}

struct MusicWidgetView: View {
    let entry: MusicEntry
    @Environment(\.widgetFamily) private var family
    private var compact: Bool { family == .systemSmall }
    private var state: MusicWidgetState { entry.state }
    private var hasTrack: Bool { !state.session.isEmpty }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: compact ? 9 : 13) {
                cover
                    .frame(width: compact ? 44 : 60, height: compact ? 44 : 60)
                    .clipShape(RoundedRectangle(cornerRadius: compact ? 9 : 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: compact ? 9 : 12).strokeBorder(.white.opacity(0.08), lineWidth: 0.5))
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) {
                        Image(systemName: hasTrack ? (state.playing ? "waveform" : "pause.fill") : "music.note")
                        Text(hasTrack ? (state.playing ? "PLAYING" : "PAUSED") : "NOCH")
                            .tracking(1.2)
                    }
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(hasTrack && state.playing ? Color.orange : Color.white.opacity(0.5))
                    Text(state.title)
                        .font(.system(size: compact ? 13 : 16, weight: .semibold))
                        .lineLimit(compact ? 2 : 1)
                        .foregroundStyle(.white)
                    Text(state.notice ?? state.artist)
                        .font(.system(size: compact ? 10 : 12))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(compact ? 1 : 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 60)
            .accessibilityElement(children: .combine)

            timeline

            HStack(spacing: 0) {
                control("backward.end.fill", "Previous track", "previous")
                Spacer(minLength: 0)
                control(state.playing ? "pause.fill" : "play.fill", state.playing ? "Pause" : "Play", state.playing ? "pause" : "play", primary: true)
                Spacer(minLength: 0)
                control("forward.end.fill", "Next track", "next")
            }
            .padding(.horizontal, compact ? 8 : 48)
            .frame(height: 32)
            .buttonStyle(.plain)
        }
        .containerBackground(for: .widget) {
            Color(red: 0.055, green: 0.055, blue: 0.065)
                .overlay(alignment: .topLeading) {
                    LinearGradient(colors: [.white.opacity(0.075), .clear], startPoint: .topLeading, endPoint: .bottomTrailing)
                }
                .overlay(alignment: .bottomTrailing) {
                    RadialGradient(colors: [.orange.opacity(hasTrack ? 0.10 : 0.025), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 260)
                }
        }
    }

    @ViewBuilder private var cover: some View {
        if let data = state.artwork, let image = NSImage(data: data) {
            Image(nsImage: image)
                .resizable()
                .renderingMode(.original)
                // macOS can switch desktop widgets to accented rendering when
                // another window is active. Album art must keep its own colors.
                .widgetAccentedRenderingMode(.fullColor)
                .scaledToFill()
        } else {
            RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.055))
                .overlay(Image(systemName: "music.note").font(.system(size: compact ? 20 : 26, weight: .medium)).foregroundStyle(.orange.opacity(0.8)))
        }
    }

    @ViewBuilder private var timeline: some View {
        if let duration = state.duration, duration > 0, let position = state.position {
            let bounded = min(duration, max(0, position))
            let start = state.date.addingTimeInterval(-bounded)
            let interval = start...start.addingTimeInterval(duration)
            VStack(spacing: 4) {
                Group {
                    if state.playing { ProgressView(timerInterval: interval, countsDown: false).labelsHidden() }
                    else { ProgressView(value: bounded, total: duration) }
                }
                .tint(.orange)
                HStack {
                    if state.playing {
                        Text(timerInterval: interval, countsDown: false, showsHours: false).frame(maxWidth: .infinity, alignment: .leading)
                        Text(timerInterval: interval, countsDown: true, showsHours: false).multilineTextAlignment(.trailing).frame(maxWidth: .infinity, alignment: .trailing)
                    } else {
                        Text(Self.time(bounded))
                        Spacer()
                        Text("−" + Self.time(duration - bounded))
                    }
                }
                .font(.system(size: 9, weight: .medium, design: .monospaced))
                .foregroundStyle(.white.opacity(0.45))
            }
            .accessibilityLabel("Playback progress")
        } else {
            VStack(spacing: 4) {
                Capsule().fill(.white.opacity(0.12)).frame(height: 3)
                HStack { Text("–:––"); Spacer(); Text("–:––") }
                    .font(.system(size: 9, design: .monospaced)).foregroundStyle(.white.opacity(0.3))
            }
        }
    }

    private func control(_ symbol: String, _ label: String, _ command: String, primary: Bool = false) -> some View {
        let available = state.connected && state.commands.contains(command)
        return Button(intent: MusicPlaybackIntent(command, state: state)) {
            Image(systemName: symbol)
                .font(.system(size: primary ? 13 : 14, weight: .semibold))
                .foregroundStyle(primary ? Color.black : Color.white.opacity(0.85))
                .frame(width: 32, height: 32)
                .background(primary ? Color.orange : Color.white.opacity(0.055), in: Circle())
                .contentShape(Circle())
        }
        .disabled(!available)
        .opacity(available ? 1 : 0.3)
        .accessibilityLabel(label)
    }

    private static func time(_ seconds: Double) -> String {
        let value = Int(min(359_999, max(0, seconds)))
        return "\(value / 60):\(String(format: "%02d", value % 60))"
    }
}

@main
struct NochMusicWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: MusicWidgetStorage.kind, provider: MusicTimeline()) { MusicWidgetView(entry: $0) }
            .configurationDisplayName("Noch Music")
            .description("Your current song, artwork and playback controls.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}
