import AppKit

@main
struct SystemProcessChecks {
    @MainActor static func main() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("noch-process-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let script = directory.appendingPathComponent("fixture.pl")
        try #"""
        use strict;
        use warnings;
        $| = 1;
        my $mode = $ARGV[1] // '';
        if ($mode eq 'read') { print STDERR 'e' x 20000; print '{"ok":true}'; }
        elsif ($mode eq 'large') { print 'a' x (4 * 1024 * 1024 + 1024); }
        elsif ($mode eq 'slow') { sleep 20; print '{}'; }
        elsif ($mode eq 'stream') {
            print '{"type":"data","diff":false,"payload":{"bundleIdentifier":"com.Noch.Fixture","processIdentifier":123,"title":"Fixture","artist":"Test","playing":true}}' . "\n";
            sleep 20;
        }
        """#.write(to: script, atomically: true, encoding: .utf8)
        let requests = SystemAdapterRequest()
        let output = try await requests.run(script: script, framework: directory, arguments: ["read"])
        precondition(String(data: output, encoding: .utf8) == #"{"ok":true}"#, "stderr must drain without corrupting stdout")
        do {
            _ = try await requests.run(script: script, framework: directory, arguments: ["large"])
            preconditionFailure("Oversized request output accepted")
        } catch { }
        let slow = Task { try await requests.run(script: script, framework: directory, arguments: ["slow"]) }
        try await Task.sleep(for: .milliseconds(150))
        requests.cancel()
        do { _ = try await slow.value; preconditionFailure("Cancelled request completed") }
        catch { }
        // The provider is exercised against a deterministic local script rather
        // than a real player. These checks never send a playback command.
        let framework = directory.appendingPathComponent("MediaRemoteAdapter.framework")
        try FileManager.default.createDirectory(at: framework, withIntermediateDirectories: true)
        try Data().write(to: framework.appendingPathComponent("MediaRemoteAdapter"))
        let provider = SystemMediaProvider(script: script, framework: framework)
        var latest: MediaSessionSnapshot?
        var updates = 0
        provider.onSnapshot = { latest = $0; updates += 1 }
        provider.start()
        for _ in 0..<20 {
            if latest != nil { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        precondition(latest?.track?.title == "Fixture", "Event stream did not publish its source")
        provider.stop()
        precondition(latest == nil, "Off must clear the live source")
        let countAtStop = updates
        try await Task.sleep(for: .milliseconds(150))
        precondition(updates == countAtStop, "Stopped provider emitted another update")
        print("System process checks passed: bounded output, stderr drainage, cancellation, stream delivery and clean stop.")
    }
}
