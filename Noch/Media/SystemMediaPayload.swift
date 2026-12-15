import Foundation
import CryptoKit

struct SystemMediaPayload: Decodable, Sendable {
    struct SupportedCommand: Decodable, Sendable {
        let id: Int
        let enabled: Bool?
    }
    let bundleIdentifier: String?
    let parentApplicationBundleIdentifier: String?
    let processIdentifier: Int?
    let title: String?
    let artist: String?
    let album: String?
    let playing: Bool?
    let playbackRate: Double?
    let durationMicros: Double?
    let elapsedTimeMicros: Double?
    let timestampEpochMicros: Double?
    let artworkData: String?
    let contentItemIdentifier: String?
    let supportedCommands: [SupportedCommand]?

    var sourceID: String? {
        guard let bundleIdentifier, !bundleIdentifier.isEmpty, bundleIdentifier.count <= 200 else { return nil }
        return "system:\(bundleIdentifier):\(processIdentifier ?? 0)"
    }
    var trackID: String? {
        guard let sourceID, let title, !title.isEmpty else { return nil }
        // MediaRemote may replace an item UUID during a seek/reload without
        // changing the song. Keep UI identity stable; retain raw IDs separately
        // for the command helper's last-moment source verification.
        let catalogID = contentItemIdentifier.flatMap { UUID(uuidString: $0) == nil ? $0 : nil } ?? ""
        let identity = [sourceID, catalogID, title, artist ?? "", album ?? ""].joined(separator: "\u{1F}")
        return SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }.joined()
    }
    func commandID(for command: PlaybackCommand) -> Int? {
        let desired: Int
        switch command {
        case .play: desired = 0
        case .pause: desired = 1
        case .next: desired = 4
        case .previous: desired = 5
        case .seek: desired = 24
        }
        let enabled = Set((supportedCommands ?? []).filter { $0.enabled == true }.map(\.id))
        if enabled.contains(desired) { return desired }
        if (command == .play || command == .pause) && enabled.contains(2) { return 2 }
        return nil
    }
    func snapshot(sequence: Int, now: Date = Date()) -> MediaSessionSnapshot? {
        guard let session = sourceID, let trackID, let title, title.count <= 2048,
              (artist?.count ?? 0) <= 2048, let playing,
              playbackRate.map({ $0.isFinite && $0 >= 0 && $0 <= 16 }) ?? true else { return nil }
        let duration = durationMicros.flatMap { $0.isFinite && $0 > 0 ? $0 / 1_000_000 : nil }
        let rate = playbackRate ?? 1
        let status: PlaybackStatus = playing ? (rate == 0 ? .buffering : .playing) : .paused
        var position = elapsedTimeMicros.flatMap { $0.isFinite && $0 >= 0 ? $0 / 1_000_000 : nil }
        if status == .playing, let timestamp = timestampEpochMicros, timestamp.isFinite, let elapsed = position {
            let age = now.timeIntervalSince1970 - timestamp / 1_000_000
            // Refuse a stale/clock-shifted anchor instead of inventing a timeline.
            if age >= -2 && age <= 300 { position = max(0, elapsed + max(0, age) * rate) }
            else { position = nil }
        }
        if let elapsed = position, let duration { position = min(elapsed, duration) }
        var artwork: Data?
        if let encoded = artworkData, encoded.utf8.count <= 2_796_204 {
            let decoded = Data(base64Encoded: encoded)
            if let decoded, decoded.count <= 2 * 1024 * 1024 { artwork = decoded }
        }
        let snapshot = MediaSessionSnapshot(version: 1, sessionID: session, sequence: sequence,
            track: Track(id: trackID, title: title, artist: artist ?? "", artworkData: artwork),
            status: status, position: position, duration: duration,
            capabilities: (processIdentifier ?? 0) > 0 ? Set(PlaybackCommand.allCases.filter { commandID(for: $0) != nil && ($0 != .seek || duration != nil) }) : [],
            playbackRate: rate)
        return snapshot.isValid ? snapshot : nil
    }
}

struct SystemMediaStreamEnvelope: Decodable {
    let type: String
    let diff: Bool
    let payload: SystemMediaPayload
    static func decode(_ data: Data) throws -> SystemMediaStreamEnvelope {
        guard data.count <= SystemMediaLineBuffer.maximumBytes else { throw MediaError.commandFailed("Oversized system playback update.") }
        let envelope = try JSONDecoder().decode(Self.self, from: data)
        guard envelope.type == "data", !envelope.diff else { throw MediaError.commandFailed("Unsupported system playback update.") }
        return envelope
    }
}

/// Strictly bounded newline framing. Never accumulates an unbounded artwork line.
struct SystemMediaLineBuffer {
    static let maximumBytes = 4 * 1024 * 1024
    private var buffer = Data()
    mutating func append(_ bytes: Data) throws -> [Data] {
        var lines: [Data] = []
        for chunk in bytes.split(separator: 10, omittingEmptySubsequences: false).enumerated() {
            if chunk.offset > 0 {
                if !buffer.isEmpty { lines.append(buffer) }
                buffer.removeAll(keepingCapacity: true)
            }
            guard buffer.count + chunk.element.count <= Self.maximumBytes else { throw MediaError.commandFailed("System playback sent an oversized message.") }
            buffer.append(contentsOf: chunk.element)
        }
        return lines
    }
}
