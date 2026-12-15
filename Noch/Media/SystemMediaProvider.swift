import AppKit

@MainActor
final class SystemMediaProvider: MediaProvider {
    var onSnapshot: ((MediaSessionSnapshot?) -> Void)?
    var onConnection: ((String) -> Void)?
    private var stream: SystemAdapterProcess?
    private let requests = SystemAdapterRequest()
    private var latest: SystemMediaPayload?
    private var lastSnapshot: MediaSessionSnapshot?
    private var sequence = 0
    private var generation = UUID()
    private var active = false
    private var retries = 0
    private var retryTask: Task<Void, Never>?
    private var startupWatchdog: Task<Void, Never>?
    private var startedAt: TimeInterval = 0
    private var workspaceTokens: [NSObjectProtocol] = []
    private let script: URL?
    private let framework: URL?

    init(script: URL? = Bundle.main.url(forResource: "mediaremote-adapter", withExtension: "pl"),
         framework: URL? = Bundle.main.privateFrameworksURL?.appendingPathComponent("MediaRemoteAdapter.framework")) {
        self.script = script; self.framework = framework
    }
    func start() {
        guard !active else { return }
        active = true
        let center = NSWorkspace.shared.notificationCenter
        workspaceTokens.append(center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.suspend() }
        })
        workspaceTokens.append(center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.retry() }
        })
        launch()
    }
    func retry() {
        guard active else { return }
        suspend(); retries = 0; launch()
    }
    private func suspend() {
        generation = UUID()
        retryTask?.cancel(); retryTask = nil
        startupWatchdog?.cancel(); startupWatchdog = nil
        requests.cancel()
        stream?.stop(); stream = nil
        latest = nil; lastSnapshot = nil; onSnapshot?(nil)
    }
    func stop() {
        active = false
        suspend()
        for token in workspaceTokens { NSWorkspace.shared.notificationCenter.removeObserver(token) }
        workspaceTokens.removeAll()
        onSnapshot = nil; onConnection = nil
    }
    private func launch() {
        guard active, let script, let framework,
              FileManager.default.fileExists(atPath: script.path),
              FileManager.default.fileExists(atPath: framework.appendingPathComponent("MediaRemoteAdapter").path) else {
            onConnection?("Automatic detector is missing from this build. Rebuild the Noch scheme in Xcode."); return
        }
        generation = UUID(); let token = generation
        startedAt = ProcessInfo.processInfo.systemUptime
        onConnection?("Listening for music from your apps…")
        let stream = SystemAdapterProcess(script: script, framework: framework) { [weak self] event in
            Task { @MainActor in
                guard let self, self.active, self.generation == token else { return }
                self.handle(event)
            }
        }
        self.stream = stream
        stream.start()
        startupWatchdog = Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled, let self, self.active, self.generation == token else { return }
            self.generation = UUID()
            self.stream?.stop()
            self.latest = nil; self.lastSnapshot = nil; self.onSnapshot?(nil)
            self.onConnection?("The system playback detector did not respond. Click Retry Detection.")
        }
    }
    private func handle(_ event: SystemAdapterEvent) {
        startupWatchdog?.cancel(); startupWatchdog = nil
        switch event {
        case .payload(let payload):
            publish(payload)
        case .failed(let message):
            generation = UUID(); requests.cancel()
            latest = nil; lastSnapshot = nil; onSnapshot?(nil); onConnection?(message)
        case .exited(let status):
            generation = UUID(); requests.cancel()
            latest = nil; lastSnapshot = nil; onSnapshot?(nil)
            if ProcessInfo.processInfo.systemUptime - startedAt > 30 { retries = 0 }
            guard retries < 3 else {
                onConnection?("Automatic detection stopped (\(status)). Click Retry Detection."); return
            }
            retries += 1
            onConnection?("Reconnecting automatic playback detection…")
            retryTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                self?.launch()
            }
        }
    }
    private func publish(_ payload: SystemMediaPayload) {
        sequence += 1
        guard var snapshot = payload.snapshot(sequence: sequence) else {
            // A transient empty source must not discard the one current cover.
            // It can only be reused if the exact source/track reappears.
            latest = nil
            onSnapshot?(nil)
            onConnection?("Automatic detection is on. Play music in YouTube Music or another media app.")
            return
        }
        latest = payload
        let application = payload.processIdentifier.flatMap { NSRunningApplication(processIdentifier: pid_t($0)) }
        let fallback = "System player"
        snapshot.sourceName = application?.localizedName ?? fallback
        // One-shot preflight reads may omit artwork. Preserve it only for the
        // exact same source and track; a track change always clears old art.
        if snapshot.sessionID == lastSnapshot?.sessionID, snapshot.track?.id == lastSnapshot?.track?.id,
           snapshot.track?.artworkData == nil {
            snapshot.track?.artworkData = lastSnapshot?.track?.artworkData
        }
        lastSnapshot = snapshot
        onConnection?("Detected automatically · \(snapshot.sourceName ?? fallback)")
        onSnapshot?(snapshot)
    }
    func send(_ request: CommandRequest) async throws -> CommandResult {
        guard active, let script, let framework, let observed = latest,
              observed.sourceID == request.sessionID, observed.trackID == request.trackID else { throw MediaError.staleSession }
        let token = generation
        let data = try await requests.run(script: script, framework: framework, arguments: ["get", "--micros"])
        guard active, token == generation else { throw MediaError.disconnected }
        guard let current = try JSONDecoder().decode(SystemMediaPayload?.self, from: data),
              current.sourceID == request.sessionID, current.trackID == request.trackID else { throw MediaError.staleSession }
        guard let commandID = current.commandID(for: request.command), let pid = current.processIdentifier, pid > 0 else { throw MediaError.unsupported }
        // Reconcile before sending, and avoid toggling a source already in the desired state.
        publish(current)
        if (request.command == .play && current.playing == true) || (request.command == .pause && current.playing == false) {
            return CommandResult(requestID: request.requestID, sessionID: request.sessionID, success: true, error: nil)
        }
        var environment = ["NOCH_EXPECTED_BUNDLE_ID": current.bundleIdentifier ?? "", "NOCH_EXPECTED_PID": String(pid),
            "NOCH_EXPECTED_TITLE": current.title ?? "", "NOCH_EXPECTED_ARTIST": current.artist ?? "",
            "NOCH_EXPECTED_ALBUM": current.album ?? "", "NOCH_EXPECTED_ITEM": current.contentItemIdentifier ?? ""]
        if request.command == .play { environment["NOCH_DESIRED_PLAYING"] = "1" }
        if request.command == .pause { environment["NOCH_DESIRED_PLAYING"] = "0" }
        let arguments: [String]
        if request.command == .seek {
            guard let target = request.position, target.isFinite,
                  let duration = current.durationMicros, duration.isFinite, duration > 0 else { throw MediaError.unsupported }
            let micros = min(duration, max(0, target * 1_000_000))
            guard micros <= Double(Int64.max) else { throw MediaError.unsupported }
            arguments = ["seek", String(Int64(micros.rounded()))]
        } else { arguments = ["send", String(commandID)] }
        _ = try await requests.run(script: script, framework: framework, arguments: arguments, environment: environment)
        guard active, token == generation else { throw MediaError.disconnected }
        return CommandResult(requestID: request.requestID, sessionID: request.sessionID, success: true, error: nil)
    }
}
