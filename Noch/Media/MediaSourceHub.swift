import Foundation
import Observation

@MainActor @Observable
final class MediaSourceHub: MediaProvider {
    var onSnapshot: ((MediaSessionSnapshot?) -> Void)?
    var onConnection: ((String) -> Void)?
    private(set) var messages: [MusicSource: String] = [:]
    private(set) var selectedSource: MusicSource?
    private(set) var preferredSource: MusicSource
    private var providers: [MusicSource: any MediaProvider] = [:]
    private var selection = SourceSelection()
    private var active = false
    private let preferences: PreferencesStore

    init(preferences: PreferencesStore) {
        self.preferences = preferences
        preferredSource = preferences.preferredSource
        selection.choose(preferredSource)
    }
    func start() {
        active = true
        add(SystemMediaProvider(), source: .system)
        if preferences.browserFallbackEnabled { add(BrowserMediaProvider(), source: .browser) }
        if preferences.appleMusicEnabled { add(ScriptedMediaProvider(source: .appleMusic), source: .appleMusic) }
        if preferences.spotifyEnabled { add(ScriptedMediaProvider(source: .spotify), source: .spotify) }
        publish()
    }
    private func add(_ provider: any MediaProvider, source: MusicSource) {
        guard providers[source] == nil else { return }
        providers[source] = provider
        provider.onSnapshot = { [weak self] snapshot in
            guard let self, self.active else { return }
            self.selection.receive(snapshot, from: source)
            self.publish()
        }
        provider.onConnection = { [weak self] message in
            guard let self, self.active else { return }
            self.messages[source] = message
            self.publish()
        }
        provider.start()
    }
    func retryDetection() {
        (providers[.system] as? SystemMediaProvider)?.retry()
    }
    func enableBrowserFallback() {
        preferences.browserFallbackEnabled = true
        if active { add(BrowserMediaProvider(), source: .browser) }
    }
    func enableNative(_ source: MusicSource) {
        guard source == .appleMusic || source == .spotify else { return }
        if source == .appleMusic { preferences.appleMusicEnabled = true }
        else { preferences.spotifyEnabled = true }
        guard active else { return }
        if let provider = providers[source] as? ScriptedMediaProvider { provider.retry() }
        else { add(ScriptedMediaProvider(source: source), source: source) }
    }
    func choose(_ source: MusicSource) {
        preferredSource = source
        preferences.preferredSource = source
        selection.choose(source)
        publish()
    }
    func stop() {
        active = false
        for provider in providers.values { provider.stop() }
        providers.removeAll()
        messages.removeAll()
        selection = SourceSelection()
        selection.choose(preferredSource)
        selectedSource = nil
        onSnapshot = nil; onConnection = nil
    }
    private func publish() {
        selectedSource = selection.selected
        let message: String
        if let source = selectedSource { message = messages[source] ?? "Connected to \(source.title)" }
        else if preferredSource != .automatic { message = messages[preferredSource] ?? "Connect \(preferredSource.title) below." }
        else { message = messages[.system] ?? "Listening for music from your apps…" }
        onConnection?(message)
        onSnapshot?(selection.snapshot)
    }
    func send(_ request: CommandRequest) async throws -> CommandResult {
        guard let source = selection.selected, let provider = providers[source],
              selection.snapshot?.sessionID == request.sessionID,
              selection.snapshot?.track?.id == request.trackID else { throw MediaError.staleSession }
        return try await provider.send(request)
    }
}
