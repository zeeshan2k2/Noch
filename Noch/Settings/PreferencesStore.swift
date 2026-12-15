import ServiceManagement
import SwiftUI
import Observation

@MainActor @Observable
final class PreferencesStore {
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
