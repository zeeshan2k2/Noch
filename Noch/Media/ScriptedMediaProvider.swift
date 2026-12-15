import AppKit

/// Uses the applications' scripting interfaces. Never sends global media keys,
/// reads browser tabs or requests Accessibility. Consent starts with Connect.
@MainActor
final class ScriptedMediaProvider: MediaProvider {
    var onSnapshot: ((MediaSessionSnapshot?) -> Void)?
    var onConnection: ((String) -> Void)?
    private let source: MusicSource
    private let runner = AppleEventRunner()
    private var task: Task<Void, Never>?
    private var active = false
    private var blocked = false
    private var sequence = 0
    private var sessionID = UUID().uuidString
    private var latest: MediaSessionSnapshot?
    private var artworkID: String?
    private var artworkData: Data?
    private var bundleID: String { source == .appleMusic ? "com.apple.Music" : "com.spotify.client" }

    init(source: MusicSource) { self.source = source }
    func start() {
        active = true
        sessionID = "\(source.rawValue):\(UUID().uuidString)"
        task = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, active else { return }
                if !blocked { await refresh() }
                try? await Task.sleep(for: .seconds(1.5))
            }
        }
    }
    func retry() { blocked = false }
    func stop() {
        active = false; task?.cancel(); task = nil
        latest = nil; artworkData = nil
        onSnapshot = nil; onConnection = nil
    }
    private func refresh() async {
        guard NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil else {
            onConnection?("\(source.title) is not installed."); onSnapshot?(nil); return
        }
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty else {
            latest = nil; onSnapshot?(nil)
            onConnection?("Open \(source.title) and play a song."); return
        }
        do {
            let script = Self.snapshotScript(for: source)
            let fields = try await runner.fields(script)
            guard active, !Task.isCancelled else { return }
            guard var snapshot = Self.snapshot(fields: fields, source: source, sessionID: sessionID, sequence: sequence + 1) else {
                latest = nil; onSnapshot?(nil); onConnection?("\(source.title) connected. Play a song."); return
            }
            sequence += 1
            if source == .appleMusic, let trackID = snapshot.track?.id {
                if artworkID != trackID {
                    artworkID = trackID; artworkData = nil
                    let script = """
                    with timeout of 3 seconds
                        tell application id "com.apple.Music"
                            if (persistent ID of current track as text) is not "\(Self.escape(trackID))" then return ""
                            try
                                return raw data of artwork 1 of current track
                            on error
                                return ""
                            end try
                        end tell
                    end timeout
                    """
                    let downloaded = try? await runner.artwork(script)
                    guard active, !Task.isCancelled, artworkID == trackID else { return }
                    artworkData = downloaded
                }
                snapshot = MediaSessionSnapshot(version: snapshot.version, sessionID: snapshot.sessionID,
                    sequence: snapshot.sequence, track: snapshot.track.map {
                        Track(id: $0.id, title: $0.title, artist: $0.artist, artworkData: artworkData)
                    }, status: snapshot.status, position: snapshot.position, duration: snapshot.duration,
                    capabilities: snapshot.capabilities, sourceName: source.title)
            }
            guard snapshot.sequence > (latest?.sequence ?? -1) else { return }
            latest = snapshot
            onConnection?("Connected · \(source.title)")
            onSnapshot?(snapshot)
        } catch {
            guard active, !Task.isCancelled else { return }
            latest = nil; onSnapshot?(nil)
            if let error = error as? AppleEventFailure, error.code == -1743 || error.code == -10004 {
                blocked = true
                onConnection?("Allow Noch to access \(source.title) in System Settings → Privacy & Security → Automation, then click Connect again.")
            } else { onConnection?("\(source.title): \(error.localizedDescription)") }
        }
    }

    func send(_ request: CommandRequest) async throws -> CommandResult {
        guard active, let latest, latest.sessionID == request.sessionID,
              let trackID = request.trackID, latest.track?.id == trackID else { throw MediaError.staleSession }
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty else { throw MediaError.disconnected }
        let identity = source == .appleMusic ? "persistent ID" : "id"
        let action: String
        switch request.command {
        case .play: action = "play"
        case .pause: action = "pause"
        case .next: action = "next track"
        case .previous: action = "previous track"
        case .seek: throw MediaError.unsupported
        }
        let script = """
        with timeout of 3 seconds
            tell application id "\(bundleID)"
                if (\(identity) of current track as text) is not "\(Self.escape(trackID))" then error "The track changed. Try again."
                \(action)
                return "handled"
            end tell
        end timeout
        """
        _ = try await runner.fields(script)
        guard active else { throw MediaError.disconnected }
        await refresh()
        return CommandResult(requestID: request.requestID, sessionID: request.sessionID, success: true, error: nil)
    }

    private static func escape(_ string: String) -> String {
        string.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ")
    }
    static func snapshot(fields: [String], source: MusicSource, sessionID: String, sequence: Int) -> MediaSessionSnapshot? {
        guard fields.count >= 6, !fields[0].isEmpty, !fields[1].isEmpty,
              let status = PlaybackStatus(rawValue: fields[3]), status == .playing || status == .paused else { return nil }
        let position = Double(fields[4]).flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        let rawDuration = Double(fields[5])
        let duration = rawDuration.flatMap { $0.isFinite && $0 > 0 ? $0 / (source == .spotify ? 1000 : 1) : nil }
        let art = fields.count > 6 ? URL(string: fields[6]) : nil
        let snapshot = MediaSessionSnapshot(version: 1, sessionID: sessionID, sequence: sequence,
            track: Track(id: fields[0], title: fields[1], artist: fields[2], artworkURL: art),
            status: status, position: position, duration: duration, capabilities: Set(PlaybackCommand.allCases.filter { $0 != .seek }), sourceName: source.title)
        return snapshot.isValid ? snapshot : nil
    }
    private static func snapshotScript(for source: MusicSource) -> String {
        if source == .appleMusic {
            return """
            with timeout of 3 seconds
                tell application id "com.apple.Music"
                    if player state is stopped then return {}
                    set t to current track
                    return {persistent ID of t as text, name of t as text, artist of t as text, player state as text, player position as text, duration of t as text}
                end tell
            end timeout
            """
        }
        return """
        with timeout of 3 seconds
            tell application id "com.spotify.client"
                if player state is stopped then return {}
                set t to current track
                return {id of t as text, name of t as text, artist of t as text, player state as text, player position as text, duration of t as text, artwork url of t as text}
            end tell
        end timeout
        """
    }
}

private struct AppleEventFailure: LocalizedError {
    let code: Int
    let message: String
    var errorDescription: String? { "\(message) (\(code))" }
}

/// All NSAppleScript instances are constructed/used on one dedicated queue.
private final class AppleEventRunner: @unchecked Sendable {
    private let queue = DispatchQueue(label: "Noch.native-media-events", qos: .utility)
    func fields(_ source: String) async throws -> [String] {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    let value = try self.execute(source)
                    if value.numberOfItems > 0 {
                        continuation.resume(returning: (1...value.numberOfItems).map { value.atIndex($0)?.stringValue ?? "" })
                    } else { continuation.resume(returning: []) }
                } catch { continuation.resume(throwing: error) }
            }
        }
    }
    func artwork(_ source: String) async throws -> Data? {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    let value = try self.execute(source)
                    let data = value.data
                    continuation.resume(returning: data.count <= 2 * 1024 * 1024 && !data.isEmpty ? data : nil)
                } catch { continuation.resume(throwing: error) }
            }
        }
    }
    private func execute(_ source: String) throws -> NSAppleEventDescriptor {
        guard let script = NSAppleScript(source: source) else { throw AppleEventFailure(code: -1, message: "Could not create music connection.") }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if let error { throw AppleEventFailure(code: error[NSAppleScript.errorNumber] as? Int ?? -1,
                                              message: error[NSAppleScript.errorMessage] as? String ?? "Music connection failed.") }
        return result
    }
}
