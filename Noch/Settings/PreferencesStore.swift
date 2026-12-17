import ServiceManagement
import SwiftUI
import Observation

@MainActor @Observable
final class PreferencesStore {
    var widgetAppearance: WidgetAppearance {
        didSet {
            if let data = try? JSONEncoder().encode(widgetAppearance) { UserDefaults.standard.set(data, forKey: "widgetAppearance") }
            if let error = MusicWidgetStorage.writeAppearance(widgetAppearance) { NativeWidgetStatus.shared.message = error }
        }
    }
    var waveAppearance: WaveAppearance {
        didSet {
            if let data = try? JSONEncoder().encode(waveAppearance) { UserDefaults.standard.set(data, forKey: "waveAppearance") }
        }
    }
    var browserFallbackEnabled: Bool {
        didSet { UserDefaults.standard.set(browserFallbackEnabled, forKey: "browserFallbackEnabled") }
    }
    var isEnabled: Bool {
        didSet { UserDefaults.standard.set(isEnabled, forKey: "isEnabled") }
    }
    var preferredSource: MusicSource {
        didSet { UserDefaults.standard.set(preferredSource.rawValue, forKey: "preferredSource") }
    }
    var appleMusicEnabled: Bool {
        didSet { UserDefaults.standard.set(appleMusicEnabled, forKey: "appleMusicEnabled") }
    }
    var spotifyEnabled: Bool {
        didSet { UserDefaults.standard.set(spotifyEnabled, forKey: "spotifyEnabled") }
    }
    var audioReactiveBars: Bool {
        didSet { UserDefaults.standard.set(audioReactiveBars, forKey: "audioReactiveBars") }
    }
    var playbackBars: Bool {
        didSet { UserDefaults.standard.set(playbackBars, forKey: "playbackBars") }
    }
    private(set) var loginStatus = "Off"
    private(set) var loginEnabled = false
    var loginError: String?
    init() {
        widgetAppearance = UserDefaults.standard.data(forKey: "widgetAppearance").flatMap { try? JSONDecoder().decode(WidgetAppearance.self, from: $0) } ?? WidgetAppearance()
        if let data = UserDefaults.standard.data(forKey: "waveAppearance"),
           let saved = try? JSONDecoder().decode(WaveAppearance.self, from: data), saved.isValid {
            waveAppearance = saved
        } else { waveAppearance = WaveAppearance() }
        audioReactiveBars = UserDefaults.standard.object(forKey: "audioReactiveBars") as? Bool ?? true
        browserFallbackEnabled = UserDefaults.standard.bool(forKey: "browserFallbackEnabled")
        isEnabled = UserDefaults.standard.object(forKey: "isEnabled") as? Bool ?? true
        if UserDefaults.standard.bool(forKey: "systemDetectionDefaultV1") {
            preferredSource = MusicSource(rawValue: UserDefaults.standard.string(forKey: "preferredSource") ?? "") ?? .automatic
        } else {
            // Earlier builds' source picker was not system detection. Start the
            // upgraded product on the new automatic path once, then respect choices.
            preferredSource = .automatic
            UserDefaults.standard.set("automatic", forKey: "preferredSource")
            UserDefaults.standard.set(true, forKey: "systemDetectionDefaultV1")
        }
        appleMusicEnabled = UserDefaults.standard.bool(forKey: "appleMusicEnabled")
        spotifyEnabled = UserDefaults.standard.bool(forKey: "spotifyEnabled")
        playbackBars = UserDefaults.standard.object(forKey: "playbackBars") as? Bool ?? true
        refreshLoginStatus()
    }
    func refreshLoginStatus() {
        switch SMAppService.mainApp.status {
        case .enabled: loginStatus = "On"; loginEnabled = true
        case .requiresApproval: loginStatus = "Approval required in System Settings"; loginEnabled = true
        case .notRegistered: loginStatus = "Off"; loginEnabled = false
        case .notFound: loginStatus = "App registration unavailable"; loginEnabled = false
        @unknown default: loginStatus = "Unknown registration status"; loginEnabled = false
        }
    }
    func setLoginEnabled(_ enabled: Bool) {
        loginError = nil
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch { loginError = error.localizedDescription }
        refreshLoginStatus()
    }
}
