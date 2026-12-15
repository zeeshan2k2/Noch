import AppKit
import Observation

@MainActor @Observable
final class NativeWidgetStatus {
    static let shared = NativeWidgetStatus()
    var message = "Waiting to share music with the widget…"
    var refresh: (() -> Void)?
}

@MainActor
final class NativeWidgetPublisher {
    private var signature = ""
    private var timer: Timer?
    private let playback: PlaybackStore
    init(playback: PlaybackStore) {
        self.playback = playback
        NativeWidgetStatus.shared.refresh = { [weak self] in
            guard let self else { return }
            Self.publish(self.playback)
        }
        NativeWidgetActions.perform = { [weak playback] command, session, track in
            guard let playback, playback.snapshot?.sessionID == session, playback.snapshot?.track?.id == track,
                  let action = PlaybackCommand(rawValue: command), action != .seek else {
                if let playback { Self.publish(playback) } else { MusicWidgetStorage.write(.empty) }
                return
            }
            playback.send(action)
            for _ in 0..<40 {
                if !playback.isSending { break }
                try? await Task.sleep(for: .milliseconds(100))
            }
            Self.publish(playback)
        }
        timer = Timer.scheduledTimer(withTimeInterval: 45, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { if let self { Self.publish(self.playback, reload: false) } }
        }
    }
    func refresh() {
        let next = "\(playback.snapshot?.sessionID ?? "")|\(playback.snapshot?.track?.id ?? "")|\(playback.snapshot?.track?.title ?? "")|\(playback.snapshot?.track?.artist ?? "")|\(playback.snapshot?.status.rawValue ?? "")|\(playback.artwork != nil)|\(playback.snapshot?.capabilities.map(\.rawValue).sorted().joined() ?? "")"
        guard next != signature else { return }
        signature = next
        Self.publish(playback)
    }
    private static func publish(_ playback: PlaybackStore, reload: Bool = true) {
        guard let snapshot = playback.snapshot, let track = snapshot.track else {
            let error = MusicWidgetStorage.write(.empty, reload: reload)
            NativeWidgetStatus.shared.message = error ?? "Sharing is ready. Waiting for a song from automatic detection."
            return
        }
        var image: Data?
        if let tiff = playback.artwork?.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
            image = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.65])
            if (image?.count ?? 0) > 250_000 { image = nil }
        }
        let error = MusicWidgetStorage.write(MusicWidgetState(title: track.title, artist: track.artist, session: snapshot.sessionID,
            track: track.id, playing: playback.isPlaying, position: playback.position, duration: snapshot.duration,
            commands: snapshot.capabilities.map(\.rawValue), artwork: image), reload: reload)
        NativeWidgetStatus.shared.message = error ?? "Shared \(track.title) at \(Date().formatted(date: .omitted, time: .shortened)). Widget refresh timing is controlled by macOS."
    }
    func stop() { timer?.invalidate(); NativeWidgetActions.perform = nil; NativeWidgetStatus.shared.refresh = nil; MusicWidgetStorage.write(.empty) }
}
