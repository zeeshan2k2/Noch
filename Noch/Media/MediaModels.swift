import Foundation

struct Track: Codable, Equatable, Sendable {
    let id: String
    let title: String
    let artist: String
    var artworkURL: URL?
    var artworkOrigin: URL?
    var artworkData: Data?
}

enum PlaybackStatus: String, Codable, Sendable {
    case playing, paused, buffering, unavailable
}

enum PlaybackCommand: String, Codable, CaseIterable, Sendable {
    case play, pause, previous, next, seek
}

struct MediaSessionSnapshot: Codable, Equatable, Sendable {
    let version: Int
    let sessionID: String
    let sequence: Int
    var track: Track?
    let status: PlaybackStatus
    let position: Double?
    let duration: Double?
    let capabilities: Set<PlaybackCommand>
    var sourceName: String?
    var playbackRate: Double?

    var isValid: Bool {
        version == 1 && !sessionID.isEmpty && sessionID.count <= 256 && sequence >= 0 &&
        (position.map { $0.isFinite && $0 >= 0 } ?? true) &&
        (duration.map { $0.isFinite && $0 > 0 } ?? true) &&
        (playbackRate.map { $0.isFinite && $0 >= 0 && $0 <= 16 } ?? true) &&
        (track.map { !$0.id.isEmpty && $0.id.count <= 512 && $0.title.count <= 2048 && $0.artist.count <= 2048 && ($0.artworkData?.count ?? 0) <= 2 * 1024 * 1024 } ?? true)
    }

    func interpolatedPosition(after seconds: Double) -> Double? {
        guard let position else { return nil }
        let value = max(0, position + (status == .playing ? max(0, seconds) * (playbackRate ?? 1) : 0))
        return duration.map { min(value, $0) } ?? value
    }
}

struct CommandRequest: Codable, Sendable {
    let version: Int
    let type: String
    let requestID: String
    let sessionID: String
    let trackID: String?
    let command: PlaybackCommand
    var position: Double?
}

struct CommandResult: Codable, Sendable {
    let requestID: String
    let sessionID: String
    let success: Bool
    let error: String?
}

@MainActor
protocol MediaProvider: AnyObject {
    var onSnapshot: ((MediaSessionSnapshot?) -> Void)? { get set }
    var onConnection: ((String) -> Void)? { get set }
    func start()
    func stop()
    func send(_ request: CommandRequest) async throws -> CommandResult
}

enum MediaError: LocalizedError {
    case disconnected, unsupported, staleSession, commandFailed(String)
    var errorDescription: String? {
        switch self {
        case .disconnected: "The music source is disconnected."
        case .unsupported: "This control is unavailable in the music source."
        case .staleSession: "The track changed. Try the control again."
        case .commandFailed(let message): message
        }
    }
}
