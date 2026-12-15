import Foundation

@MainActor
final class BrowserMediaProvider: MediaProvider {
    var onSnapshot: ((MediaSessionSnapshot?) -> Void)?
    var onConnection: ((String) -> Void)?
    private var transport: SocketTransport?
    private var pending: [String: CheckedContinuation<CommandResult, Error>] = [:]
    private var timeouts: [String: Task<Void, Never>] = [:]
    private var selectedSession: String?
    private var active = false
    private var generation = UUID()
    var onBridgeConnected: (() -> Void)?

    private struct Envelope: Decodable {
        let version: Int
        let type: String
        let snapshot: MediaSessionSnapshot?
        let result: CommandResult?
    }

    static var socketPath: String {
        FileManager.default.temporaryDirectory.appendingPathComponent("nochy-bridge/music.sock").path
    }

    func start() {
        active = true
        generation = UUID()
        let token = generation
        onConnection?("Connect Chrome below to show music from your browser.")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("nochy-bridge", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                     attributes: [.posixPermissions: 0o700])
            let transport = SocketTransport(path: directory.appendingPathComponent("music.sock").path,
                                            receive: { [weak self] data in
                Task { @MainActor in
                    guard let self, self.active, self.generation == token else { return }
                    self.receive(data)
                }
            }, report: { [weak self] message in
                Task { @MainActor in
                    guard let self, self.active, self.generation == token else { return }
                    if message.hasPrefix("Browser bridge connected") { self.onBridgeConnected?() }
                    self.onConnection?(message)
                }
            })
            self.transport = transport
            transport.start()
        } catch { onConnection?("Cannot prepare local bridge: \(error.localizedDescription)") }
    }

    func stop() {
        active = false
        transport?.stop(); transport = nil
        failPending()
        selectedSession = nil
        onSnapshot = nil; onConnection = nil
    }

    private func receive(_ data: Data?) {
        guard let data else {
            selectedSession = nil
            failPending()
            onSnapshot?(nil)
            return
        }
        guard data.count <= 65536, let message = try? JSONDecoder().decode(Envelope.self, from: data), message.version == 1 else {
            onConnection?("Browser bridge sent an unsupported message."); return
        }
        switch message.type {
        case "snapshot":
            guard let snapshot = message.snapshot, snapshot.isValid else { return }
            if selectedSession == nil { selectedSession = snapshot.sessionID }
            guard selectedSession == snapshot.sessionID else { return }
            onConnection?("Connected · \(snapshot.sourceName ?? "Chrome")")
            onSnapshot?(snapshot)
        case "disconnected":
            selectedSession = nil; failPending(); onSnapshot?(nil)
            onConnection?("Browser connected. Play music in a connected tab.")
        case "result":
            guard let result = message.result, result.sessionID == selectedSession else { return }
            timeouts.removeValue(forKey: result.requestID)?.cancel()
            pending.removeValue(forKey: result.requestID)?.resume(returning: result)
        case "heartbeat": break
        default: onConnection?("Unsupported browser bridge message type.")
        }
    }

    func send(_ request: CommandRequest) async throws -> CommandResult {
        guard active, selectedSession == request.sessionID, let transport else { throw MediaError.disconnected }
        let data = try JSONEncoder().encode(request)
        return try await withCheckedThrowingContinuation { continuation in
            pending[request.requestID] = continuation
            transport.send(data)
            timeouts[request.requestID] = Task { [weak self] in
                try? await Task.sleep(for: .seconds(4))
                guard !Task.isCancelled, let self else { return }
                pending.removeValue(forKey: request.requestID)?.resume(throwing: MediaError.commandFailed("The music source did not respond. Check the browser connection."))
                timeouts.removeValue(forKey: request.requestID)
            }
        }
    }

    private func failPending() {
        for task in timeouts.values { task.cancel() }; timeouts.removeAll()
        let continuations = pending.values; pending.removeAll()
        for continuation in continuations { continuation.resume(throwing: MediaError.disconnected) }
    }
}
