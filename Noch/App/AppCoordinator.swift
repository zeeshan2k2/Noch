import AppKit
import SwiftUI

@MainActor
final class AppCoordinator: NSObject, NSApplicationDelegate {
    let playback = PlaybackStore()
    let preferences = PreferencesStore()
    let presentation = NotchPresentationStore()
    let browserSetup = BrowserConnectionSetup()
    private lazy var sources = MediaSourceHub(preferences: preferences)
    private var nativeWidget: NativeWidgetPublisher?
    private var panelController: NotchPanelController?
    private var statusItem: NSStatusItem?
    private var controlWindow: NSWindow?
    private var previewItem: NSMenuItem?
    private var connectionItem: NSMenuItem?
    private var enabledItem: NSMenuItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        panelController = NotchPanelController(playback: playback, presentation: presentation, preferences: preferences)
        panelController?.openSettings = { [weak self] in self?.showControls() }
        playback.onAvailabilityChanged = { [weak self] in
            self?.panelController?.refreshVisibility()
            self?.nativeWidget?.refresh()
            if let self { AudioReactiveMeter.shared.configure(enabled: self.preferences.audioReactiveBars && self.preferences.playbackBars, playing: self.playback.isPlaying) }
            guard let self else { return }
            self.connectionItem?.title = !self.preferences.isEnabled ? "Noch is off" : self.playback.hasTrack ? "Music connected" : "Waiting for music"
        }
        createMenu()
        browserSetup.refreshConfiguration()
        if preferences.isEnabled { connectLive() }
        else { playback.disconnect() }
        nativeWidget = NativeWidgetPublisher(playback: playback)
        MusicWidgetStorage.writeAppearance(preferences.widgetAppearance)
        nativeWidget?.refresh()
        showControls()
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showControls(); return true
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    private func connectLive() {
        playback.connect(sources)
        previewItem?.title = "Demo Appearance"
    }
    private func setEnabled(_ enabled: Bool) {
        preferences.isEnabled = enabled
        if enabled { connectLive() }
        else { playback.disconnect(); panelController?.collapse() }
        enabledItem?.title = enabled ? "Turn Noch Off" : "Turn Noch On"
        statusItem?.button?.appearsDisabled = !enabled
        previewItem?.title = "Demo Appearance"
    }
    private func createMenu() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "waveform", accessibilityDescription: "Noch")
        item.button?.toolTip = "Noch — click to open controls"
        item.button?.target = self; item.button?.action = #selector(statusClicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        item.button?.appearsDisabled = !preferences.isEnabled
        let menu = NSMenu()
        let connection = NSMenuItem(title: "Waiting for music", action: nil, keyEquivalent: "")
        menu.addItem(connection); connectionItem = connection
        menu.addItem(.separator())
        add("Open Noch", selector: #selector(showControls), key: "", to: menu)
        enabledItem = add(preferences.isEnabled ? "Turn Noch Off" : "Turn Noch On", selector: #selector(toggleEnabled), key: "", to: menu)
        add("Open Notch Player", selector: #selector(openPlayer), key: "", to: menu)
        menu.addItem(.separator())
        previewItem = add("Demo Appearance", selector: #selector(togglePreview), key: "", to: menu)
        menu.addItem(.separator())
        add("Quit Noch", selector: #selector(quit), key: "q", to: menu)
        contextualMenu = menu
        statusItem = item
    }
    private var contextualMenu: NSMenu?
    @objc private func statusClicked() {
        if NSApp.currentEvent?.type == .rightMouseUp, let button = statusItem?.button, let menu = contextualMenu {
            menu.popUp(positioning: nil, at: CGPoint(x: 0, y: button.bounds.maxY), in: button)
        } else { showControls() }
    }
    @discardableResult private func add(_ title: String, selector: Selector, key: String, to menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: key)
        item.target = self; menu.addItem(item); return item
    }
    @objc private func toggleEnabled() { setEnabled(!preferences.isEnabled) }
    @objc private func openPlayer() {
        if !preferences.isEnabled { setEnabled(true) }
        panelController?.expand()
    }
    @objc private func togglePreview() {
        if playback.isPreview {
            if preferences.isEnabled { connectLive() } else { playback.disconnect() }
        } else {
            if !preferences.isEnabled { setEnabled(true) }
            playback.connect(MockMediaProvider(), preview: true)
            panelController?.expand()
        }
        previewItem?.title = playback.isPreview ? "Exit Demo" : "Demo Appearance"
    }
    @objc func showControls() {
        if controlWindow == nil {
            let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 620, height: 640),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            window.title = "Noch"
            window.isReleasedWhenClosed = false
            window.collectionBehavior = [.managed]
            window.contentMinSize = CGSize(width: 590, height: 570)
            window.contentView = NSHostingView(rootView: SettingsView(preferences: preferences, playback: playback,
                sources: sources, browserSetup: browserSetup, setEnabled: { [weak self] in self?.setEnabled($0) },
                showPlayer: { [weak self] in self?.openPlayer() }))
            window.center(); controlWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        controlWindow?.makeKeyAndOrderFront(nil)
    }
    @objc private func quit() { NSApp.terminate(nil) }
    func applicationWillTerminate(_ notification: Notification) { playback.disconnect(); panelController?.stop(); nativeWidget?.stop() }
}
