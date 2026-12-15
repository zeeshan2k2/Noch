import Foundation

@main
struct WidgetChecks {
    static func main() throws {
        let date = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let state = MusicWidgetState(date: date, title: "Fixture song", artist: "Fixture artist", session: "fixture-session", track: "fixture-track", playing: true, position: 30, duration: 180, commands: ["pause", "next"], artwork: Data([1, 2, 3]))
        let decoded = try JSONDecoder().decode(MusicWidgetState.self, from: JSONEncoder().encode(state))
        precondition(decoded.isFresh(at: date.addingTimeInterval(119)))
        let fresh = decoded.displayed(at: date.addingTimeInterval(60))
        precondition(fresh.playing && fresh.commands == state.commands && fresh.notice == nil)
        let stale = decoded.displayed(at: date.addingTimeInterval(120))
        precondition(!stale.playing && stale.commands.isEmpty && stale.notice != nil)
        precondition(stale.title == state.title && stale.artist == state.artist && stale.artwork == state.artwork)
        precondition(stale.position == state.position && stale.session == state.session && stale.track == state.track)
        precondition(!decoded.isFresh(at: date.addingTimeInterval(-10)))
        precondition(!MusicWidgetState.empty.isFresh(at: .now))
        // Earlier app builds have no optional notice field.
        var legacy = try JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as! [String: Any]
        legacy.removeValue(forKey: "notice")
        let restored = try JSONDecoder().decode(MusicWidgetState.self, from: JSONSerialization.data(withJSONObject: legacy))
        precondition(restored.title == state.title && restored.notice == nil)
        print("Widget checks passed: fresh controls, stale artwork retention, frozen progress and snapshot compatibility.")
    }
}
