import AppKit
import Observation

@MainActor @Observable
final class PlaybackStore {
    private(set) var snapshot: MediaSessionSnapshot?
    private(set) var connectionMessage = "Listening for music from your apps…"
    private(set) var isPreview = false
    private(set) var isSending = false
    var commandError: String?
    private(set) var artwork: NSImage?
    private(set) var artworkMessage: String?
    private var provider: (any MediaProvider)?
    private var receivedAt = ProcessInfo.processInfo.systemUptime
    private var artworkTask: Task<Void, Never>?
    private var commandTask: Task<Void, Never>?
    private var sourceLossTask: Task<Void, Never>?
    private var sourceGeneration = UUID()
    private(set) var isAwaitingSource = false
    private let artworkLoader = ArtworkLoader()
    var onAvailabilityChanged: (() -> Void)?

    var hasTrack: Bool { snapshot?.track != nil }
    var isPlaying: Bool { snapshot?.status == .playing }
    var isPlaybackActive: Bool { isPlaying || snapshot?.status == .buffering }
    var position: Double? {
        snapshot?.interpolatedPosition(after: ProcessInfo.processInfo.systemUptime - receivedAt)
    }

    func connect(_ provider: any MediaProvider, preview: Bool = false) {
        sourceGeneration = UUID()
        self.provider?.stop()
        commandTask?.cancel()
        isSending = false
        isPreview = preview
        accept(nil)
        self.provider = provider
        let token = sourceGeneration
        provider.onSnapshot = { [weak self] next in
            guard let self, self.sourceGeneration == token else { return }
            self.receive(next)
        }
        provider.onConnection = { [weak self] message in
            guard let self, self.sourceGeneration == token else { return }
            self.connectionMessage = message
        }
        provider.start()
    }

    private func receive(_ next: MediaSessionSnapshot?) {
        if let next { accept(next); return }
        guard let current = snapshot, current.track != nil else { accept(nil); return }
        guard !isAwaitingSource else { return }
        let frozenPosition = position
        isAwaitingSource = true
        snapshot = MediaSessionSnapshot(version: current.version, sessionID: current.sessionID, sequence: current.sequence,
            track: current.track, status: .buffering, position: frozenPosition, duration: current.duration,
            capabilities: [], sourceName: current.sourceName, playbackRate: current.playbackRate)
        receivedAt = ProcessInfo.processInfo.systemUptime
        // Empty updates during skips and Space changes must not blink the window.
        sourceLossTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1000))
            guard !Task.isCancelled else { return }
            self?.accept(nil)
        }
        onAvailabilityChanged?()
    }

    func accept(_ next: MediaSessionSnapshot?) {
        if let next {
            guard next.isValid else { return }
            if let current = snapshot, current.sessionID == next.sessionID,
               next.sequence < current.sequence || (next.sequence == current.sequence && !isAwaitingSource) { return }
        }
        sourceLossTask?.cancel(); sourceLossTask = nil
        isAwaitingSource = false
        let changedTrack = snapshot?.track != next?.track
        if snapshot?.sessionID != next?.sessionID || snapshot?.track?.id != next?.track?.id {
            commandTask?.cancel()
            isSending = false
            commandError = nil
        }
        snapshot = next
        receivedAt = ProcessInfo.processInfo.systemUptime
        if changedTrack {
            artworkTask?.cancel()
            artwork = nil
            artworkMessage = nil
            if let track = next?.track, track.artworkURL != nil || track.artworkData != nil {
                artworkTask = Task { [weak self] in
                    guard let self else { return }
                    let image: NSImage?
                    if let data = track.artworkData { image = await artworkLoader.load(data: data) }
                    else if let url = track.artworkURL { image = await artworkLoader.load(url, origin: track.artworkOrigin) }
                    else { image = nil }
                    guard !Task.isCancelled, snapshot?.track == track else { return }
                    artwork = image
                    artworkMessage = image == nil ? "Artwork is unavailable for this track." : nil
                    onAvailabilityChanged?()
                }
            } else if next?.track != nil { artworkMessage = "The source did not provide artwork." }

        }
        onAvailabilityChanged?()
    }

    func canSend(_ command: PlaybackCommand) -> Bool {
        hasTrack && !isAwaitingSource && snapshot?.status != .unavailable && snapshot?.capabilities.contains(command) == true && !isSending &&
            (command != .seek || (snapshot?.duration ?? 0) > 0)
    }

    func seek(to seconds: Double) { send(.seek, position: seconds) }

    func send(_ command: PlaybackCommand, position target: Double? = nil) {
        guard canSend(command), let snapshot, let provider else { return }
        var seekTarget: Double?
        if command == .seek {
            guard let target, target.isFinite, let duration = snapshot.duration, duration > 0 else { return }
            seekTarget = min(duration, max(0, target))
        }
        let request = CommandRequest(version: 1, type: "command", requestID: UUID().uuidString,
                                     sessionID: snapshot.sessionID, trackID: snapshot.track?.id, command: command, position: seekTarget)
        isSending = true
        commandError = nil
        commandTask = Task { [weak self] in
            guard let self else { return }
            defer { if !Task.isCancelled { isSending = false } }
            do {
                let result = try await provider.send(request)
                guard !Task.isCancelled else { return }
                guard result.requestID == request.requestID, result.sessionID == request.sessionID else {
                    throw MediaError.staleSession
                }
                if !result.success { throw MediaError.commandFailed(result.error ?? "The source did not accept the command.") }
                // An acknowledgment is not proof of a playback change.
                let deadline = ProcessInfo.processInfo.systemUptime + 3
                while !Task.isCancelled {
                    guard let current = self.snapshot, current.sessionID == request.sessionID else { throw MediaError.disconnected }
                    let confirmed: Bool
                    switch command {
                    case .play: confirmed = current.status == .playing || current.status == .buffering
                    case .pause: confirmed = current.status == .paused
                    case .seek:
                        confirmed = current.track?.id == request.trackID && current.position.map { abs($0 - (request.position ?? 0)) <= 2 } == true
                    case .next: confirmed = current.track?.id != request.trackID
                    case .previous:
                        confirmed = current.track?.id != request.trackID ||
                            (current.position ?? .infinity) < (snapshot.position ?? 0) - 0.5
                    }
                    if confirmed { break }
                    guard ProcessInfo.processInfo.systemUptime < deadline else {
                        throw MediaError.commandFailed("The source accepted the command but did not confirm a playback change.")
                    }
                    try await Task.sleep(for: .milliseconds(100))
                }
            } catch {
                if !Task.isCancelled { commandError = error.localizedDescription }
            }
        }
    }

    func disconnect(message: String = "Noch is off. Turn it on to show your music.") {
        sourceGeneration = UUID()
        provider?.stop(); provider = nil
        commandTask?.cancel(); artworkTask?.cancel()
        isSending = false; isPreview = false
        connectionMessage = message
        accept(nil)
    }

    func suspend() { accept(nil) }
}

@MainActor
final class DisconnectedMediaProvider: MediaProvider {
    var onSnapshot: ((MediaSessionSnapshot?) -> Void)?
    var onConnection: ((String) -> Void)?
    func start() {
        onConnection?("YouTube Music is not connected. Open Settings for setup.")
        onSnapshot?(nil)
    }
    func stop() { }
    func send(_ request: CommandRequest) async throws -> CommandResult { throw MediaError.disconnected }
}

@MainActor
final class MockMediaProvider: MediaProvider {
    var onSnapshot: ((MediaSessionSnapshot?) -> Void)?
    var onConnection: ((String) -> Void)?
    private var sequence = 0
    private var playing = true
    private var index = 0
    private var mockPosition: Double = 84
    private let tracks = [Track(id: "preview-1", title: "Night Drive", artist: "The Midnight"),
                          Track(id: "preview-2", title: "A very long track title that truncates naturally", artist: "Preview Artist")]
    func start() { onConnection?("Preview fixture • no music source is being controlled"); publish() }
    func stop() { onSnapshot = nil; onConnection = nil }
    private func publish() {
        sequence += 1
        onSnapshot?(MediaSessionSnapshot(version: 1, sessionID: "preview", sequence: sequence, track: tracks[index],
                                         status: playing ? .playing : .paused, position: mockPosition, duration: 240,
                                         capabilities: Set(PlaybackCommand.allCases)))
    }
    func send(_ request: CommandRequest) async throws -> CommandResult {
        switch request.command {
        case .play: playing = true
        case .pause: playing = false
        case .next, .previous: index = (index + 1) % tracks.count; mockPosition = 0
        case .seek:
            guard let position = request.position, position.isFinite else { throw MediaError.unsupported }
            mockPosition = min(240, max(0, position))
        }
        publish()
        return CommandResult(requestID: request.requestID, sessionID: request.sessionID, success: true, error: nil)
    }
}
