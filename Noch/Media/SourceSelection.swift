import Foundation

enum MusicSource: String, CaseIterable, Identifiable {
    case automatic, system, browser, appleMusic, spotify
    var id: String { rawValue }
    var title: String {
        switch self {
        case .automatic: "Automatic"
        case .system: "System Now Playing"
        case .browser: "Chrome / web players"
        case .appleMusic: "Apple Music"
        case .spotify: "Spotify"
        }
    }
    var symbol: String {
        switch self {
        case .automatic, .system: "waveform"
        case .browser: "globe"
        case .appleMusic: "music.note"
        case .spotify: "dot.radiowaves.left.and.right"
        }
    }
}

/// Pure arbitration: a newly playing source wins, paused updates never steal
/// selection from a playing source, and explicit source choice always wins.
struct SourceSelection {
    private(set) var snapshots: [MusicSource: MediaSessionSnapshot] = [:]
    private(set) var selected: MusicSource?
    var preference: MusicSource = .automatic

    mutating func receive(_ snapshot: MediaSessionSnapshot?, from source: MusicSource) {
        guard snapshot?.isValid != false else { return }
        if let snapshot, let current = snapshots[source], current.sessionID == snapshot.sessionID,
           snapshot.sequence <= current.sequence { return }
        let wasPlaying = snapshots[source]?.status == .playing
        snapshots[source] = snapshot
        if preference != .automatic { selected = snapshots[preference] == nil ? nil : preference; return }
        if snapshots[.system]?.track != nil { selected = .system; return }
        if snapshot?.status == .playing && (!wasPlaying || selected == nil || snapshots[selected!]?.status != .playing) {
            selected = source
        } else if selected == nil || snapshots[selected!]?.track == nil {
            selected = MusicSource.allCases.first { snapshots[$0]?.status == .playing } ??
                MusicSource.allCases.first { snapshots[$0]?.track != nil }
        }
    }
    mutating func choose(_ source: MusicSource) {
        preference = source
        if source != .automatic { selected = snapshots[source] == nil ? nil : source }
        else if snapshots[.system]?.track != nil { selected = .system }
        else if let playing = MusicSource.allCases.first(where: { snapshots[$0]?.status == .playing }) { selected = playing }
        else if selected == nil { selected = MusicSource.allCases.first { snapshots[$0]?.track != nil } }
    }
    var snapshot: MediaSessionSnapshot? { selected.flatMap { snapshots[$0] } }
}
