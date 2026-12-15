import AppKit

@main
struct CoreChecks {
    @MainActor static func main() async throws {
        let track = Track(id: "a", title: "Track", artist: "Artist")
        func snapshot(sequence: Int = 1, status: PlaybackStatus = .playing, position: Double? = 20,
                      duration: Double? = 100, session: String = "session", track: Track? = track) -> MediaSessionSnapshot {
            MediaSessionSnapshot(version: 1, sessionID: session, sequence: sequence, track: track,
                                 status: status, position: position, duration: duration, capabilities: [.play, .pause])
        }
        func check(_ condition: @autoclosure () -> Bool, _ message: String) {
            precondition(condition(), message)
        }
        check(snapshot().interpolatedPosition(after: 12) == 32, "Playing interpolation")
        check(snapshot().interpolatedPosition(after: 999) == 100, "Clamp to duration")
        check(snapshot(status: .paused).interpolatedPosition(after: 12) == 20, "Pause freezes clock")
        check(snapshot(status: .buffering).interpolatedPosition(after: 12) == 20, "Buffering freezes clock")
        check(snapshot(position: nil).interpolatedPosition(after: 12) == nil, "Unknown position remains unknown")
        check(snapshot(duration: nil).interpolatedPosition(after: 200) == 220, "Unknown duration")
        check(!snapshot(position: -.infinity).isValid, "Reject nonfinite position")
        check(!snapshot(duration: -1).isValid, "Reject negative duration")
        check(!snapshot(sequence: -1).isValid, "Reject negative sequence")
        check(!snapshot(session: "").isValid, "Reject missing session")
        let store = PlaybackStore()
        check(!store.hasTrack, "Production store starts empty")
        store.accept(snapshot(sequence: 5))
        store.accept(snapshot(sequence: 4, status: .paused))
        check(store.isPlaying, "Reject out-of-order updates")
        store.accept(snapshot(sequence: 5, status: .paused))
        check(store.isPlaying, "Reject duplicate sequence")
        check(!store.canSend(.next), "Reject unsupported command")
        store.accept(snapshot(sequence: 6, status: .unavailable))
        check(!store.canSend(.play), "Reject unavailable playback")
        store.accept(nil)
        check(!store.hasTrack && store.position == nil, "Disconnect clears stale timeline")
        store.accept(snapshot(sequence: 1, session: "new"))
        check(store.snapshot?.sessionID == "new", "Accept new session after reconnect")
        store.connect(MockMediaProvider(), preview: true)
        store.send(.pause)
        try await Task.sleep(for: .milliseconds(30))
        check(!store.isPlaying && !store.isSending, "Preview round trip reconciles source state")
        check(store.isPreview, "Preview clearly separate")
        store.connect(DisconnectedMediaProvider())
        check(!store.isPreview && !store.hasTrack, "Leaving preview clears fixture")
        check(ArtworkLoader.isAllowed(URL(string: "https://lh3.googleusercontent.com/art")!), "Provider artwork allowed")
        for url in ["http://lh3.googleusercontent.com/art", "https://evil.example/art", "https://lh3.googleusercontent.com.evil.test/art", "https://u:p@lh3.googleusercontent.com/a"] {
            check(!ArtworkLoader.isAllowed(URL(string: url)!), "Reject untrusted artwork")
        }
        let notched = NotchGeometry(screenFrame: CGRect(x: -1512, y: -200, width: 1512, height: 982),
                                    scale: 2, notchWidth: 180, topInset: 32, centerX: -756)
        check(notched.compactSize.width == 264, "Notch wings")
        check(notched.panelFrame.maxY == 782, "Top anchor on negative-coordinate display")
        check(notched.panelFrame.midX == -756, "Selected screen center")
        let fallback = NotchGeometry(screenFrame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
                                     scale: 1, notchWidth: 0, topInset: 0, centerX: 960)
        check(fallback.compactSize == CGSize(width: 112, height: 34), "Small non-notched island")
        check(fallback.expandedSize.height == 148, "Fallback expanded dimensions")
        store.connect(MockMediaProvider(), preview: true)
        store.disconnect()
        check(!store.hasTrack && !store.isPreview && !store.isSending, "Off clears the song and preview state")
        check(store.connectionMessage.contains("off"), "Off has a clear user-visible explanation")
        var selection = SourceSelection()
        selection.receive(snapshot(session: "browser"), from: .browser)
        selection.receive(snapshot(status: .paused, session: "music"), from: .appleMusic)
        check(selection.selected == .browser, "Paused native source must not steal active browser")
        selection.receive(snapshot(sequence: 2, session: "music"), from: .appleMusic)
        check(selection.selected == .appleMusic, "Newly playing source takes selection")
        selection.receive(snapshot(sequence: 2, session: "browser"), from: .browser)
        check(selection.selected == .appleMusic, "Concurrent playing polls do not oscillate")
        selection.receive(snapshot(sequence: 3, status: .paused, session: "browser"), from: .browser)
        selection.receive(snapshot(sequence: 2, session: "browser"), from: .browser)
        check(selection.snapshots[.browser]?.status == .paused, "Ignore stale updates before source arbitration")
        selection.choose(.browser)
        selection.receive(snapshot(sequence: 3, session: "music"), from: .appleMusic)
        check(selection.selected == .browser, "Explicit source is sticky")
        selection.receive(nil, from: .browser)
        check(selection.snapshot == nil, "Explicit source loss must not silently target another app")
        selection.choose(.automatic)
        check(selection.selected == .appleMusic, "Automatic recovers remaining source")
        let musicSnapshot = ScriptedMediaProvider.snapshot(fields: ["ABC123", "Song", "Artist", "playing", "12", "240"],
            source: .appleMusic, sessionID: "music", sequence: 1)
        check(musicSnapshot?.duration == 240 && musicSnapshot?.position == 12, "Music duration uses seconds")
        let spotifySnapshot = ScriptedMediaProvider.snapshot(fields: ["spotify:track:id", "Song", "Artist", "paused", "12", "240000", "https://i.scdn.co/art"],
            source: .spotify, sessionID: "spotify", sequence: 1)
        check(spotifySnapshot?.duration == 240 && spotifySnapshot?.sourceName == "Spotify", "Spotify milliseconds and source label")
        check(ScriptedMediaProvider.snapshot(fields: [], source: .spotify, sessionID: "s", sequence: 1) == nil, "Stopped native player has no fake track")
        check(ArtworkLoader.isAllowed(URL(string: "https://i.scdn.co/art")!), "Spotify cover origin")
        check(ArtworkLoader.isAllowed(URL(string: "https://music.example.com/art")!, origin: URL(string: "https://music.example.com")), "Selected site's same-origin artwork")
        check(!ArtworkLoader.isAllowed(URL(string: "https://127.0.0.1/art")!, origin: URL(string: "https://127.0.0.1")), "Reject local IP artwork")
        let payloadData = try JSONSerialization.data(withJSONObject: [
            "bundleIdentifier":"com.google.Chrome.app.test", "processIdentifier":123,
            "title":"Live track", "artist":"Artist", "album":"Album", "playing":true,
            "playbackRate":1.5, "durationMicros":240_000_000, "elapsedTimeMicros":20_000_000,
            "timestampEpochMicros":1_000_000_000, "contentItemIdentifier":"track-1",
            "artworkData":Data([1,2,3]).base64EncodedString(),
            "supportedCommands":[["id":0,"enabled":true],["id":1,"enabled":true],["id":4,"enabled":false]]
        ])
        let payload = try JSONDecoder().decode(SystemMediaPayload.self, from: payloadData)
        let system = payload.snapshot(sequence: 1, now: Date(timeIntervalSince1970: 1002))!
        check(system.position == 23 && system.duration == 240, "Anchor system timeline to source timestamp and rate")
        check(system.interpolatedPosition(after: 2) == 26, "Non-unit playback rate")
        check(system.track?.artworkData == Data([1,2,3]), "Inline system artwork")
        check(system.capabilities == [.play, .pause], "Only enabled system controls are exposed")
        check(payload.snapshot(sequence: 2, now: Date(timeIntervalSince1970: 5000))?.position == nil, "Stale source timestamp is not guessed")
        let noTrack = try JSONDecoder().decode(SystemMediaPayload.self, from: Data("{}".utf8))
        check(noTrack.snapshot(sequence: 1) == nil, "Empty system update clears source")
        let fallbackPayload = try JSONDecoder().decode(SystemMediaPayload.self, from: Data(#"{"bundleIdentifier":"app","title":"Song","playing":false,"supportedCommands":[{"id":2,"enabled":true}]}"#.utf8))
        check(fallbackPayload.commandID(for: .play) == 2 && fallbackPayload.commandID(for: .pause) == 2, "Advertised toggle fallback")
        check(fallbackPayload.commandID(for: .next) == nil, "Never invent skip capability")
        var lines = SystemMediaLineBuffer()
        let partialLines = try lines.append(Data("{\"type\": ".utf8))
        check(partialLines.isEmpty, "Fragmented source line")
        let completeLines = try lines.append(Data("1}\n{}\n".utf8))
        check(completeLines.count == 2 && String(data: completeLines[0], encoding: .utf8) == "{\"type\": 1}", "Ordered newline framing")
        do {
            _ = try lines.append(Data(repeating: 65, count: SystemMediaLineBuffer.maximumBytes + 1))
            preconditionFailure("Oversized source line accepted")
        } catch { }
        do {
            _ = try SystemMediaStreamEnvelope.decode(Data(#"{"type":"data","diff":true,"payload":{}}"#.utf8))
            preconditionFailure("Unexpected differential update accepted")
        } catch { }
        selection.receive(system, from: .system)
        check(selection.selected == .system, "Automatic chooses the OS Now Playing source")
        selection.receive(snapshot(sequence: 50, session: "music"), from: .appleMusic)
        check(selection.selected == .system, "Legacy adapters do not override the OS chosen source")
        selection.choose(.browser)
        check(selection.selected != .system, "Explicit advanced source remains intentional")
        let hardwarePoint = CGPoint(x: notched.centerX, y: notched.screenFrame.maxY - 8)
        check(notched.isHardwarePoint(hardwarePoint), "Recognize the physical notch's global coordinates")
        check(notched.containsSurface(hardwarePoint, size: notched.compactSize, includeHardware: true), "Notch event can activate player")
        check(!notched.containsSurface(hardwarePoint, size: notched.compactSize, includeHardware: false), "No invisible window click target over the camera")
        check(notched.containsSurface(CGPoint(x: notched.centerX, y: notched.screenFrame.maxY), size: notched.expandedSize, includeHardware: true), "Top-edge mouse coordinates are included")
        check(!notched.containsSurface(CGPoint(x: notched.centerX + 400, y: notched.screenFrame.maxY - 80), size: notched.expandedSize, includeHardware: true), "Do not claim unrelated menu-bar space")
        var pointer = NotchPointerPolicy()
        pointer.begin(pointerInside: true)
        check(!pointer.shouldDismiss(pointerInside: true, interacting: false, switchingSpace: false), "Controls inside retain player")
        check(!pointer.shouldDismiss(pointerInside: false, interacting: true, switchingSpace: false), "Scrub drag cannot close player mid-gesture")
        check(!pointer.shouldDismiss(pointerInside: false, interacting: false, switchingSpace: true), "Space transitions preserve expansion")
        check(pointer.shouldDismiss(pointerInside: false, interacting: false, switchingSpace: false), "Close after leaving the player")
        pointer.begin(pointerInside: false)
        check(!pointer.shouldDismiss(pointerInside: false, interacting: false, switchingSpace: false), "Keyboard/menu opening waits for pointer entry")
        _ = pointer.shouldDismiss(pointerInside: true, interacting: false, switchingSpace: false)
        check(pointer.shouldDismiss(pointerInside: false, interacting: false, switchingSpace: false), "Menu-opened player closes after a later exit")
        store.connect(MockMediaProvider(), preview: true)
        store.send(.pause)
        try await Task.sleep(for: .milliseconds(30))
        store.seek(to: 999)
        try await Task.sleep(for: .milliseconds(30))
        check(store.position == 240 && !store.isSending, "Seek clamps to source duration and confirms source state")
        store.seek(to: -50)
        try await Task.sleep(for: .milliseconds(30))
        check(store.position == 0, "Seek clamps the lower bound")
        store.seek(to: .nan)
        check(!store.isSending, "Reject non-finite seek before sending")
        let gapProvider = SourceGapFixture(initial: snapshot())
        store.connect(gapProvider)
        gapProvider.onSnapshot?(nil)
        let frozenPosition = store.position
        check(store.hasTrack && store.isAwaitingSource && !store.isPlaying, "Transient gap retains cover/track and freezes playback")
        check(!store.canSend(.pause), "Controls wait for source recovery")
        try await Task.sleep(for: .milliseconds(60))
        check(store.position == frozenPosition, "Transient source does not advance a fake timeline")
        gapProvider.onSnapshot?(snapshot(sequence: 2))
        check(store.hasTrack && store.isPlaying && !store.isAwaitingSource, "Track source recovers without a visibility gap")
        gapProvider.onSnapshot?(nil)
        try await Task.sleep(for: .milliseconds(300))
        gapProvider.onSnapshot?(nil)
        try await Task.sleep(for: .milliseconds(750))
        check(!store.hasTrack, "Repeated empty updates do not extend stale playback forever")
        let seekData = try JSONSerialization.data(withJSONObject: ["bundleIdentifier":"app", "processIdentifier":123,
            "title":"Song", "playing":false, "durationMicros":120_000_000,
            "supportedCommands":[["id":24,"enabled":true]]])
        let seekPayload = try JSONDecoder().decode(SystemMediaPayload.self, from: seekData)
        check(seekPayload.snapshot(sequence: 1)?.capabilities.contains(.seek) == true, "Advertised seek plus known duration enables scrubbing")
        let unknownSeek = try JSONDecoder().decode(SystemMediaPayload.self, from: Data(#"{"bundleIdentifier":"app","processIdentifier":123,"title":"Song","playing":false,"supportedCommands":[{"id":24,"enabled":true}]}"#.utf8))
        check(unknownSeek.snapshot(sequence: 1)?.capabilities.contains(.seek) == false, "Unknown duration stays read-only")
        let uuidItemA = try JSONDecoder().decode(SystemMediaPayload.self, from: Data(#"{"bundleIdentifier":"app","title":"Song","artist":"Artist","playing":false,"contentItemIdentifier":"55D109B3-C41F-4078-A49F-FF4B3C43ADFB"}"#.utf8))
        let uuidItemB = try JSONDecoder().decode(SystemMediaPayload.self, from: Data(#"{"bundleIdentifier":"app","title":"Song","artist":"Artist","playing":false,"contentItemIdentifier":"65D109B3-C41F-4078-A49F-FF4B3C43ADFB"}"#.utf8))
        check(uuidItemA.trackID == uuidItemB.trackID, "Regenerated system item UUID does not reset the same song's artwork/player")
        print("Core checks passed: pointer bounds, notch activation, compact geometry, source-gap recovery, seeking, system snapshots and timeline/state validation.")
    }
}

@MainActor
private final class SourceGapFixture: MediaProvider {
    var onSnapshot: ((MediaSessionSnapshot?) -> Void)?
    var onConnection: ((String) -> Void)?
    let initial: MediaSessionSnapshot
    init(initial: MediaSessionSnapshot) { self.initial = initial }
    func start() { onSnapshot?(initial) }
    func stop() { onSnapshot = nil; onConnection = nil }
    func send(_ request: CommandRequest) async throws -> CommandResult { throw MediaError.unsupported }
}
