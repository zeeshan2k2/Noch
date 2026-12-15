import AppKit
import Observation

@MainActor @Observable
final class BrowserConnectionSetup {
    static let extensionID = "lgkacdnehcnfjljklhiaeebnnjpkkhff"
    var message = "Add the Noch extension, then finish the connection below."
    var error: String?
    private(set) var registered = UserDefaults.standard.bool(forKey: "browserBridgeRegistered")
    private var extensionURL: URL? { Bundle.main.url(forResource: "NochBrowserExtension", withExtension: nil) }
    private var helperURL: URL { Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/nochy-host") }
    private var configURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Nochy/bridge.json")
    }
    static var chromeHostDirectory: URL {
        let home = getpwuid(getuid()).flatMap { $0.pointee.pw_dir }.map { String(cString: $0) } ?? NSHomeDirectory()
        return URL(fileURLWithPath: home).appendingPathComponent("Library/Application Support/Google/Chrome/NativeMessagingHosts")
    }
    func showExtension() {
        guard let extensionURL else { error = "The browser extension is missing from this app. Rebuild the Noch scheme in Xcode."; return }
        NSWorkspace.shared.activateFileViewerSelecting([extensionURL])
    }
    func copyExtensionPath() {
        guard let extensionURL else { error = "The bundled browser extension could not be found."; return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(extensionURL.path, forType: .string)
        message = "Folder path copied. In Chrome, choose Load unpacked; press ⇧⌘G to paste this path."
    }
    func openExtensions() {
        guard let url = URL(string: "chrome://extensions"),
              let chrome = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome") else {
            error = "Install Google Chrome to connect browser music."; return
        }
        NSWorkspace.shared.open([url], withApplicationAt: chrome, configuration: NSWorkspace.OpenConfiguration())
    }
    func refreshConfiguration() {
        guard registered else { return }
        do { try writeConfiguration() }
        catch { self.error = "Could not update browser connection: \(error.localizedDescription)" }
    }
    private func writeConfiguration() throws {
        let directory = configURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let data = try JSONSerialization.data(withJSONObject: ["socketPath": BrowserMediaProvider.socketPath,
                                                               "extensionID": Self.extensionID])
        try data.write(to: configURL, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: configURL.path)
    }
    func registerBridge() {
        error = nil
        guard FileManager.default.isExecutableFile(atPath: helperURL.path), extensionURL != nil else {
            error = "This copy is missing the bundled bridge. Rebuild and run the Noch scheme in Xcode."; return
        }
        let panel = NSOpenPanel()
        panel.title = "Connect Noch to Chrome"
        panel.message = "Choose Chrome’s NativeMessagingHosts folder. If it does not exist, create a folder with that name inside the Chrome folder shown here. Noch adds only its own connection file."
        panel.prompt = "Connect"
        panel.canChooseFiles = false; panel.canChooseDirectories = true
        panel.canCreateDirectories = true; panel.allowsMultipleSelection = false
        panel.directoryURL = Self.chromeHostDirectory
        guard panel.runModal() == .OK, let directory = panel.url else { return }
        guard directory.standardizedFileURL == Self.chromeHostDirectory.standardizedFileURL else {
            error = "Choose Library/Application Support/Google/Chrome/NativeMessagingHosts inside your home folder."; return
        }
        let access = directory.startAccessingSecurityScopedResource()
        defer { if access { directory.stopAccessingSecurityScopedResource() } }
        do {
            try writeConfiguration()
            let manifest: [String: Any] = ["name":"com.nochy.bridge", "description":"Noch browser music connection",
                "path":helperURL.path, "type":"stdio", "allowed_origins":["chrome-extension://\(Self.extensionID)/"]]
            let data = try JSONSerialization.data(withJSONObject: manifest, options: .prettyPrinted)
            try data.write(to: directory.appendingPathComponent("com.nochy.bridge.json"))
            let bookmark = try directory.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
            UserDefaults.standard.set(bookmark, forKey: "chromeHostDirectoryBookmark")
            UserDefaults.standard.set(true, forKey: "browserBridgeRegistered")
            registered = true
            message = "Connection file saved. Reload the Noch extension and your music tab. The song and cover will appear when playback starts."
        } catch { self.error = "Could not finish Chrome setup: \(error.localizedDescription)" }
    }
    func removeBridge() {
        error = nil
        guard let data = UserDefaults.standard.data(forKey: "chromeHostDirectoryBookmark") else { return }
        do {
            var stale = false
            let directory = try URL(resolvingBookmarkData: data, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &stale)
            guard directory.standardizedFileURL == Self.chromeHostDirectory.standardizedFileURL else { return }
            let access = directory.startAccessingSecurityScopedResource()
            defer { if access { directory.stopAccessingSecurityScopedResource() } }
            let file = directory.appendingPathComponent("com.nochy.bridge.json")
            if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
            if FileManager.default.fileExists(atPath: configURL.path) { try FileManager.default.removeItem(at: configURL) }
            UserDefaults.standard.removeObject(forKey: "chromeHostDirectoryBookmark")
            UserDefaults.standard.set(false, forKey: "browserBridgeRegistered")
            registered = false
            message = "Chrome connection removed. Remove the extension in Chrome if you no longer use it."
        } catch { self.error = "Could not remove the Chrome connection: \(error.localizedDescription)" }
    }
}
