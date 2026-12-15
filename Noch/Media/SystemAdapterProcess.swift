import Foundation
import Darwin

enum SystemAdapterEvent: Sendable {
    case payload(SystemMediaPayload)
    case failed(String)
    case exited(Int32)
}

/// Pipe reads and JSON parsing run on a serial utility queue, not the UI thread.
final class SystemAdapterProcess: @unchecked Sendable {
    private let queue = DispatchQueue(label: "Noch.system-media", qos: .utility)
    private var process: Process?
    private var output: Pipe?
    private var errors: Pipe?
    private var framing = SystemMediaLineBuffer()
    private var stopped = false
    private var diagnostic = Data()
    private let script: URL
    private let framework: URL
    private let emit: @Sendable (SystemAdapterEvent) -> Void

    init(script: URL, framework: URL, emit: @escaping @Sendable (SystemAdapterEvent) -> Void) {
        self.script = script; self.framework = framework; self.emit = emit
    }
    func start() { queue.async { [self] in launch() } }
    func stop() { queue.async { [self] in stopped = true; terminate() } }
    private func terminate() {
        guard let process, process.isRunning else { return }
        process.terminate()
        queue.asyncAfter(deadline: .now() + 2) {
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
    }
    private func launch() {
        guard !stopped else { return }
        let process = Process(), output = Pipe(), errors = Pipe()
        self.process = process; self.output = output; self.errors = errors
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = [script.path, framework.path, "stream", "--no-diff", "--micros", "--debounce=150"]
        // Prevent environment-injected Perl code/modules; only bundled source is loaded.
        process.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LANG": "en_US.UTF-8"]
        process.standardOutput = output; process.standardError = errors
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let bytes = handle.availableData
            guard !bytes.isEmpty else { handle.readabilityHandler = nil; return }
            self?.queue.async { [weak self] in self?.consume(bytes) }
        }
        errors.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let bytes = handle.availableData
            guard !bytes.isEmpty else { handle.readabilityHandler = nil; return }
            self?.queue.async { [weak self] in
                guard let self else { return }
                self.diagnostic.append(bytes.suffix(8192))
                if self.diagnostic.count > 8192 { self.diagnostic.removeFirst(self.diagnostic.count - 8192) }
            }
        }
        process.terminationHandler = { [weak self] process in
            self?.queue.async { [weak self] in
                guard let self else { return }
                self.output?.fileHandleForReading.readabilityHandler = nil
                self.errors?.fileHandleForReading.readabilityHandler = nil
                guard !self.stopped else { return }
                self.emit(.exited(process.terminationStatus))
            }
        }
        do { try process.run() }
        catch { emit(.failed("Could not start automatic playback detection: \(error.localizedDescription)")) }
    }
    private func consume(_ bytes: Data) {
        guard !stopped else { return }
        do {
            for line in try framing.append(bytes) {
                let envelope = try SystemMediaStreamEnvelope.decode(line)
                emit(.payload(envelope.payload))
            }
        } catch {
            stopped = true
            emit(.failed(error.localizedDescription))
            terminate()
        }
    }
}

/// One-shot command requests have bounded output/time and no shell interpolation.
final class SystemAdapterRequest: @unchecked Sendable {
    private let queue = DispatchQueue(label: "Noch.system-media-command", qos: .utility)
    private let lock = NSLock()
    private var generation = 0
    private var activeProcess: Process?
    func cancel() {
        lock.lock(); defer { lock.unlock() }
        generation += 1
        if let activeProcess, activeProcess.isRunning { kill(activeProcess.processIdentifier, SIGKILL) }
    }
    private func currentGeneration() -> Int { lock.lock(); defer { lock.unlock() }; return generation }
    private func begin(_ process: Process, generation token: Int) throws {
        lock.lock(); defer { lock.unlock() }
        guard generation == token else { throw CancellationError() }
        try process.run()
        activeProcess = process
    }
    private func finish(_ process: Process) {
        lock.lock(); defer { lock.unlock() }
        if activeProcess === process { activeProcess = nil }
    }
    func run(script: URL, framework: URL, arguments: [String], environment: [String: String] = [:]) async throws -> Data {
        let token = currentGeneration()
        return try await withCheckedThrowingContinuation { continuation in
            queue.async {
                let process = Process(), output = Pipe(), errors = Pipe()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
                process.arguments = [script.path, framework.path] + arguments
                process.environment = ["PATH":"/usr/bin:/bin:/usr/sbin:/sbin", "LANG":"en_US.UTF-8"].merging(environment) { _, value in value }
                process.standardOutput = output; process.standardError = errors
                let collector = RequestOutputCollector(process: process)
                do {
                    try self.begin(process, generation: token)
                    defer { self.finish(process) }
                    let readers = DispatchGroup()
                    for (pipe, isError) in [(output, false), (errors, true)] {
                        readers.enter()
                        DispatchQueue.global(qos: .utility).async {
                            defer { readers.leave() }
                            do {
                                while let bytes = try pipe.fileHandleForReading.read(upToCount: 8192), !bytes.isEmpty {
                                    collector.append(bytes, error: isError)
                                }
                            } catch { collector.timeout() }
                        }
                    }
                    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 5) { collector.timeout() }
                    process.waitUntilExit()
                    readers.wait()
                    continuation.resume(with: collector.result())
                } catch { continuation.resume(throwing: error) }
            }
        }
    }
}

private final class RequestOutputCollector: @unchecked Sendable {
    private let lock = NSLock()
    private let process: Process
    private var output = Data(), errors = Data()
    private var failed = false
    init(process: Process) { self.process = process }
    func append(_ data: Data, error: Bool) {
        lock.lock(); defer { lock.unlock() }
        if error { errors.append(data.prefix(max(0, 8192 - errors.count))) }
        else if output.count + data.count <= SystemMediaLineBuffer.maximumBytes { output.append(data) }
        else { failed = true; if process.isRunning { process.terminate() } }
    }
    func timeout() {
        lock.lock(); defer { lock.unlock() }
        guard process.isRunning else { return }
        failed = true
        // Only this owned one-shot process is terminated.
        kill(process.processIdentifier, SIGKILL)
    }
    func result() -> Result<Data, Error> {
        lock.lock(); defer { lock.unlock() }
        if failed { return .failure(MediaError.commandFailed("System playback request timed out or exceeded its size limit.")) }
        if process.terminationStatus != 0 {
            return .failure(MediaError.commandFailed("System playback request failed (\(process.terminationStatus)). Try detection again."))
        }
        return .success(output)
    }
}
