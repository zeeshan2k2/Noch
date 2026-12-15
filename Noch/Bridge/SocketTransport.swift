import Foundation
import Darwin

/// One same-user peer; a private AF_UNIX socket, never a TCP listener.
final class SocketTransport: @unchecked Sendable {
    private let lock = NSLock()
    private var running = false
    private var outgoing = [Data]()
    private let queue = DispatchQueue(label: "Noch.local-bridge", qos: .utility)
    let path: String
    let receive: @Sendable (Data?) -> Void
    let report: @Sendable (String) -> Void

    init(path: String, receive: @escaping @Sendable (Data?) -> Void, report: @escaping @Sendable (String) -> Void) {
        self.path = path; self.receive = receive; self.report = report
    }
    func start() {
        lock.lock(); running = true; lock.unlock()
        queue.async { [self] in serve() }
    }
    func stop() { lock.lock(); running = false; outgoing.removeAll(); lock.unlock() }
    func send(_ data: Data) {
        lock.lock(); defer { lock.unlock() }
        if running && outgoing.count < 8 { outgoing.append(data) }
    }
    private var isRunning: Bool { lock.lock(); defer { lock.unlock() }; return running }
    private func nextOutgoing() -> Data? {
        lock.lock(); defer { lock.unlock() }
        return outgoing.isEmpty ? nil : outgoing.removeFirst()
    }
    private func clearOutgoing() { lock.lock(); outgoing.removeAll(); lock.unlock() }

    private func serve() {
        let listener = socket(AF_UNIX, SOCK_STREAM, 0)
        guard listener >= 0 else { report("Could not create local bridge socket."); return }
        defer { close(listener) }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8) + [0]
        guard bytes.count <= MemoryLayout.size(ofValue: address.sun_path) else { report("Bridge socket path is too long."); return }
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in buffer.copyBytes(from: bytes) }
        // Do not replace a live endpoint owned by another app instance.
        var inUse = false
        for attempt in 0..<8 {
            let probe = socket(AF_UNIX, SOCK_STREAM, 0)
            inUse = withUnsafePointer(to: &address) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.connect(probe, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) == 0
                }
            }
            close(probe)
            if !inUse { break }
            guard isRunning else { return }
            if attempt < 7 { Thread.sleep(forTimeInterval: 0.25) }
        }
        guard !inUse else { report("Another Noch instance owns the bridge. Quit it first."); return }
        unlink(path)
        let bound = withUnsafePointer(to: &address) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(listener, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard bound == 0 else { report("Cannot open the local bridge (errno \(errno)). Check the app container and sandbox configuration."); return }
        chmod(path, 0o600)
        defer { unlink(path) }
        guard listen(listener, 1) == 0 else { report("Cannot listen for the browser bridge."); return }
        while isRunning {
            var descriptor = pollfd(fd: listener, events: Int16(POLLIN), revents: 0)
            guard poll(&descriptor, 1, 250) > 0 else { continue }
            let peer = accept(listener, nil, nil)
            guard peer >= 0 else { continue }
            var uid = uid_t(0), gid = gid_t(0)
            guard getpeereid(peer, &uid, &gid) == 0, uid == getuid() else { close(peer); continue }
            var noSignal: Int32 = 1
            setsockopt(peer, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout<Int32>.size))
            var timeout = timeval(tv_sec: 2, tv_usec: 0)
            setsockopt(peer, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
            clearOutgoing()
            report("Browser bridge connected; waiting for YouTube Music.")
            relay(peer)
            close(peer)
            clearOutgoing()
            receive(nil)
            report("Browser disconnected. Waiting for reconnect.")
        }
    }

    private func relay(_ peer: Int32) {
        var buffer = Data()
        var lastMessage = ProcessInfo.processInfo.systemUptime
        while isRunning {
            while let data = nextOutgoing() {
                var size = UInt32(data.count).littleEndian
                var frame = withUnsafeBytes(of: &size) { Data($0) }; frame.append(data)
                let success = frame.withUnsafeBytes { raw -> Bool in
                    var offset = 0
                    while offset < raw.count {
                        let count = Darwin.write(peer, raw.baseAddress!.advanced(by: offset), raw.count - offset)
                        if count <= 0 { return false }; offset += count
                    }
                    return true
                }
                if !success { return }
            }
            var descriptor = pollfd(fd: peer, events: Int16(POLLIN), revents: 0)
            let ready = poll(&descriptor, 1, 100)
            if ready < 0 || descriptor.revents & Int16(POLLHUP | POLLERR | POLLNVAL) != 0 { return }
            if ready > 0 {
                var bytes = [UInt8](repeating: 0, count: 8192)
                let count = Darwin.read(peer, &bytes, bytes.count)
                guard count > 0 else { return }
                buffer.append(contentsOf: bytes.prefix(count))
                while buffer.count >= 4 {
                    let size = buffer.prefix(4).enumerated().reduce(UInt32(0)) { $0 | UInt32($1.element) << ($1.offset * 8) }
                    guard size > 0 && size <= 65536 else { report("Browser sent an invalid or oversized message."); return }
                    guard buffer.count >= 4 + Int(size) else { break }
                    receive(Data(buffer.dropFirst(4).prefix(Int(size))))
                    buffer.removeFirst(4 + Int(size))
                    lastMessage = ProcessInfo.processInfo.systemUptime
                }
                guard buffer.count <= 65540 else { return }
            }
            if ProcessInfo.processInfo.systemUptime - lastMessage > 12 { return }
        }
    }
}
