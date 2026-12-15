import Foundation
import Darwin

// Browser relay. stdout is reserved exclusively for framed Chrome messages.
struct Configuration: Decodable { let socketPath: String; let extensionID: String }
func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data(("Noch: " + message + "\n").utf8))
    exit(1)
}
let directory = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
// Bundled helper reads app-owned configuration in its sandbox container.
// Adjacent config remains supported by development scripts and protocol tests.
let appURL = directory.deletingLastPathComponent().deletingLastPathComponent()
let configURL: URL
if appURL.pathExtension == "app", let bundleID = Bundle(url: appURL)?.bundleIdentifier {
    configURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Containers/\(bundleID)/Data/Library/Application Support/Nochy/bridge.json")
} else { configURL = directory.appendingPathComponent("config.json") }
guard let data = try? Data(contentsOf: configURL),
      let config = try? JSONDecoder().decode(Configuration.self, from: data),
      CommandLine.arguments.count > 1,
      CommandLine.arguments[1] == "chrome-extension://\(config.extensionID)/" else { fail("Invalid extension origin or configuration. Open Noch and finish Chrome setup.") }
var address = sockaddr_un()
address.sun_family = sa_family_t(AF_UNIX)
let pathBytes = Array(config.socketPath.utf8) + [0]
guard pathBytes.count <= MemoryLayout.size(ofValue: address.sun_path) else { fail("Socket path is too long.") }
withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: pathBytes) }
let peer = socket(AF_UNIX, SOCK_STREAM, 0)
guard peer >= 0 else { fail("Could not create relay socket.") }
let connected = withUnsafePointer(to: &address) { pointer in
    pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        Darwin.connect(peer, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
    }
}
guard connected == 0 else { fail("Noch is unavailable. Open the app and check the configured socket path.") }
var uid = uid_t(0), gid = gid_t(0)
guard getpeereid(peer, &uid, &gid) == 0, uid == getuid() else { fail("Socket belongs to a different user.") }
var noSignal: Int32 = 1
setsockopt(peer, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout<Int32>.size))
var timeout = timeval(tv_sec: 4, tv_usec: 0)
setsockopt(peer, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
func writeAll(_ fd: Int32, _ data: Data) -> Bool {
    data.withUnsafeBytes { raw in
        var offset = 0
        while offset < raw.count {
            let count = Darwin.write(fd, raw.baseAddress!.advanced(by: offset), raw.count - offset)
            if count <= 0 { return false }; offset += count
        }
        return true
    }
}
var buffers = [Data(), Data()]
while true {
    var descriptors = [pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0),
                       pollfd(fd: peer, events: Int16(POLLIN), revents: 0)]
    guard poll(&descriptors, 2, 15000) > 0 else { break }
    for index in 0..<2 {
        let descriptor = descriptors[index]
        if descriptor.revents & Int16(POLLHUP | POLLERR | POLLNVAL) != 0 { close(peer); exit(0) }
        guard descriptor.revents & Int16(POLLIN) != 0 else { continue }
        var bytes = [UInt8](repeating: 0, count: 8192)
        let count = Darwin.read(descriptor.fd, &bytes, bytes.count)
        guard count > 0 else { close(peer); exit(0) }
        buffers[index].append(contentsOf: bytes.prefix(count))
        while buffers[index].count >= 4 {
            let size = buffers[index].prefix(4).enumerated().reduce(UInt32(0)) { $0 | UInt32($1.element) << ($1.offset * 8) }
            guard size > 0 && size <= 65536 else { fail("Invalid frame size.") }
            guard buffers[index].count >= Int(size) + 4 else { break }
            let frame = Data(buffers[index].prefix(Int(size) + 4))
            guard let json = try? JSONSerialization.jsonObject(with: frame.dropFirst(4)) as? [String: Any],
                  json["version"] as? Int == 1 else { fail("Invalid protocol version.") }
            guard writeAll(index == 0 ? peer : STDOUT_FILENO, frame) else { exit(0) }
            buffers[index].removeFirst(Int(size) + 4)
        }
        guard buffers[index].count <= 65540 else { fail("Oversized frame.") }
    }
}
close(peer)
