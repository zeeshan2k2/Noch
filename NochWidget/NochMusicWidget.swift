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
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Group {
                    if let data = entry.state.artwork, let image = NSImage(data: data) { Image(nsImage: image).resizable().scaledToFit() }
                    else { RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.08)).overlay(Image(systemName: "music.note").foregroundStyle(.orange)) }
                }.frame(width: family == .systemSmall ? 48 : 70, height: family == .systemSmall ? 48 : 70).clipShape(RoundedRectangle(cornerRadius: 10))
                if family != .systemSmall { metadata }
            }
            if family == .systemSmall { metadata }
            if let duration = entry.state.duration, duration > 0, let position = entry.state.position {
                if entry.state.playing {
                    let start = entry.state.date.addingTimeInterval(-position)
                    ProgressView(timerInterval: start...start.addingTimeInterval(duration), countsDown: false).labelsHidden().tint(.orange)
                } else { ProgressView(value: min(duration, position), total: duration).tint(.orange) }
            }
            HStack {
                control("backward.end.fill", "Previous", "previous")
                Spacer()
                control(entry.state.playing ? "pause.fill" : "play.fill", entry.state.playing ? "Pause" : "Play", entry.state.playing ? "pause" : "play")
                Spacer()
                control("forward.end.fill", "Next", "next")
            }.buttonStyle(.plain)
        }
        .foregroundStyle(.white)
        .containerBackground(Color(red: 0.04, green: 0.04, blue: 0.05), for: .widget)
    }
    private var metadata: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(entry.state.title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
            Text(entry.state.artist).font(.system(size: 11)).foregroundStyle(.gray).lineLimit(1)
            if let notice = entry.state.notice { Text(notice).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1) }
        }
    }
    private func control(_ symbol: String, _ label: String, _ command: String) -> some View {
        Button(intent: MusicPlaybackIntent(command, state: entry.state)) {
            Image(systemName: symbol).font(.system(size: 17)).frame(width: 32, height: 28)
        }.disabled(!entry.state.connected || !entry.state.commands.contains(command)).accessibilityLabel(label)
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
