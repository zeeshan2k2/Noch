import AppKit
import WidgetKit
import AppIntents
import OSLog

struct MusicWidgetState: Codable {
    var date = Date()
    var title: String
    var artist: String
    var session: String
    var track: String
    var playing: Bool
    var position: Double?
    var duration: Double?
    var commands: [String]
    var artwork: Data?
    var notice: String? = nil
    static let empty = MusicWidgetState(title: "Nothing playing", artist: "Open Noch to detect your music", session: "", track: "", playing: false, commands: [])
    var connected: Bool { isFresh(at: .now) }
    func isFresh(at now: Date) -> Bool { !session.isEmpty && now.timeIntervalSince(date) >= -5 && now.timeIntervalSince(date) < 120 }
    func displayed(at now: Date) -> MusicWidgetState {
        guard !session.isEmpty, !isFresh(at: now) else { return self }
        var cached = self
        cached.playing = false
        cached.commands = []
        cached.notice = "Waiting for Noch to refresh"
        return cached
    }
}

enum MusicWidgetStorage {
    static let kind = "NochMusicWidget"
    // macOS team-prefixed groups are authorized by the signing team, without
    // requiring separate group provisioning for the widget extension.
    static var group: String { Bundle.main.object(forInfoDictionaryKey: "NochAppGroupIdentifier") as? String ?? "" }
    private static let logger = Logger(subsystem: "com.Noch.widget-sharing", category: "storage")
    static var url: URL? {
        guard !group.isEmpty, !group.contains("$(") else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?.appendingPathComponent("now-playing.json")
    }
    static func read() -> MusicWidgetState {
        guard let url else { return unavailable("Open Noch to check widget sharing") }
        do {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            let data = try handle.read(upToCount: 512_000) ?? Data()
            guard data.count < 512_000 else { return unavailable("Music data is too large. Refresh in Noch.") }
            return try JSONDecoder().decode(MusicWidgetState.self, from: data)
        } catch {
            let error = error as NSError
            logger.error("Widget snapshot read failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            return unavailable("Widget sharing error \(error.code). Open Noch.")
        }
    }
    private static func unavailable(_ message: String) -> MusicWidgetState {
        var state = MusicWidgetState.empty
        state.artist = message
        return state
    }
    @discardableResult
    static func write(_ state: MusicWidgetState, reload: Bool = true) -> String? {
        guard let url else { return "Widget sharing is unavailable. Check the App Group on both targets." }
        do {
            let data = try JSONEncoder().encode(state)
            guard data.count < 512_000 else { return "The current music snapshot is too large to share." }
            try data.write(to: url, options: .atomic)
            if reload { WidgetCenter.shared.reloadTimelines(ofKind: kind) }
            return nil
        } catch { return "Could not share music with the widget: \(error.localizedDescription)" }
    }
}

@MainActor
enum NativeWidgetActions {
    static var perform: ((String, String, String) async -> Void)?
}

struct MusicPlaybackIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Control Noch playback"
    @Parameter(title: "Command") var command: String
    @Parameter(title: "Session") var session: String
    @Parameter(title: "Track") var track: String
    init() { }
    init(_ command: String, state: MusicWidgetState) { self.command = command; session = state.session; track = state.track }
    func perform() async throws -> some IntentResult {
        for _ in 0..<20 {
            if await NativeWidgetActions.perform != nil { break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        if let action = await NativeWidgetActions.perform { await action(command, session, track) }
        // A temporarily unavailable app handler must not erase a valid song.
        return .result()
    }
}
