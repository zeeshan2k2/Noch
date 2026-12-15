import AppKit
import SwiftUI

private final class PlayerPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class NotchPanelController {
    private let playback: PlaybackStore
    private let presentation: NotchPresentationStore
    private let panel: PlayerPanel
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var hitTimer: Timer?
    private var notificationTokens: [NSObjectProtocol] = []
    private var workspaceTokens: [NSObjectProtocol] = []
    private var renderedSize: CGSize = .zero
    private var pointerPolicy = NotchPointerPolicy()
    private var collapseTask: Task<Void, Never>?
    private var hideTask: Task<Void, Never>?
    private var spaceTransitionUntil: TimeInterval = 0
    var openSettings: (() -> Void)?

    init(playback: PlaybackStore, presentation: NotchPresentationStore, preferences: PreferencesStore) {
        self.playback = playback; self.presentation = presentation
        panel = PlayerPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.animationBehavior = .none
        panel.hidesOnDeactivate = false; panel.canHide = false
        panel.isReleasedWhenClosed = false; panel.isMovable = false
        panel.isExcludedFromWindowsMenu = true
        panel.contentView = NSHostingView(rootView: NotchPlayerView(playback: playback, presentation: presentation,
            preferences: preferences, expand: { [weak self] in self?.expand() },
            openSettings: { [weak self] in self?.openSettings?() },
            surfaceSizeChanged: { [weak self] size in self?.renderedSize = size; self?.updateHitRegion() }))
        let mouseEvents: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .mouseMoved, .leftMouseDragged, .leftMouseUp]
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mouseEvents) { [weak self] event in
            MainActor.assumeIsolated { _ = self?.handle(event) }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mouseEvents.union(.keyDown)) { [weak self] event in
            let consumed = MainActor.assumeIsolated { () -> Bool in
                guard let self else { return false }
                if event.type == .keyDown && event.keyCode == 53 && self.presentation.expanded {
                    self.collapse(); return true
                }
                return self.handle(event)
            }
            return consumed ? nil : event
        }
        notificationTokens.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.updateGeometry() } })
        let workspace = NSWorkspace.shared.notificationCenter
        workspaceTokens.append(workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateGeometry() }
        })
        workspaceTokens.append(workspace.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.playback.suspend(); self?.collapse() }
        })
        workspaceTokens.append(workspace.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.spaceTransitionUntil = ProcessInfo.processInfo.systemUptime + 0.5
                self.collapseTask?.cancel(); self.collapseTask = nil
                self.updateGeometry()
                if self.playback.hasTrack || self.presentation.expanded { self.panel.orderFrontRegardless() }
            }
        })
        updateGeometry()
    }
    func updateGeometry() {
        // Screen inventories can be transiently empty during a display/Space change.
        // Preserve the existing window instead of ordering it out and recreating it.
        guard let geometry = NotchGeometry.preferred() else { return }
        if presentation.geometry != geometry { presentation.geometry = geometry }
        if panel.frame != geometry.panelFrame { panel.setFrame(geometry.panelFrame, display: false) }
        refreshVisibility()
    }
    func refreshVisibility() {
        // Track changes/source updates never decide whether an opened player closes.
        guard playback.hasTrack || presentation.expanded else {
            if hideTask == nil { hidePanel() }
            return
        }
        hideTask?.cancel(); hideTask = nil
        if !panel.isVisible { panel.orderFrontRegardless() }
        startPointerTracking()
    }
    private func startPointerTracking() {
        if hitTimer == nil {
            let timer = Timer(timeInterval: 1 / 30, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateHitRegion() }
            }
            // Continue tracking while native slider/button tracking is active.
            RunLoop.main.add(timer, forMode: .common)
            hitTimer = timer
        }
        updateHitRegion()
    }
    func expand() {
        hideTask?.cancel(); hideTask = nil
        collapseTask?.cancel(); collapseTask = nil
        pointerPolicy.begin(pointerInside: pointerInsideExpanded())
        presentation.expanded = true
        if !panel.isVisible { panel.orderFrontRegardless() }
        startPointerTracking()
        panel.makeKey()
    }
    func collapse() {
        guard presentation.expanded else { return }
        collapseTask?.cancel(); collapseTask = nil
        presentation.isInteracting = false
        presentation.expanded = false
        panel.resignKey()
        // Let the SwiftUI silhouette finish shrinking before hiding an empty panel.
        if !playback.hasTrack {
            hideTask?.cancel()
            hideTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(380))
                guard !Task.isCancelled, let self else { return }
                self.hideTask = nil
                if !self.presentation.expanded && !self.playback.hasTrack { self.hidePanel() }
            }
        }
        updateHitRegion()
    }
    private func hidePanel() {
        panel.orderOut(nil)
        hitTimer?.invalidate(); hitTimer = nil
        collapseTask?.cancel(); collapseTask = nil
    }
    private func pointerInsideExpanded() -> Bool {
        presentation.geometry.containsSurface(NSEvent.mouseLocation, size: presentation.geometry.expandedSize, includeHardware: true)
    }
    private func updateHitRegion() {
        let size = renderedSize == .zero ? presentation.visibleSize : renderedSize
        // Hardware clicks are observed by the mouse monitors, not an invisible window.
        let onVisiblePixels = presentation.geometry.containsSurface(NSEvent.mouseLocation, size: size, includeHardware: false)
        panel.ignoresMouseEvents = !onVisiblePixels && !presentation.isInteracting
        guard presentation.expanded else { return }
        let switching = ProcessInfo.processInfo.systemUptime < spaceTransitionUntil
        let dismiss = pointerPolicy.shouldDismiss(pointerInside: pointerInsideExpanded(),
            interacting: presentation.isInteracting, switchingSpace: switching)
        if dismiss && collapseTask == nil {
            collapseTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(90))
                guard !Task.isCancelled, let self else { return }
                self.collapseTask = nil
                if self.presentation.expanded && !self.pointerInsideExpanded() && !self.presentation.isInteracting &&
                    ProcessInfo.processInfo.systemUptime >= self.spaceTransitionUntil { self.collapse() }
            }
        } else if !dismiss { collapseTask?.cancel(); collapseTask = nil }
    }
    @discardableResult private func handle(_ event: NSEvent) -> Bool {
        if event.type == .leftMouseDown && !presentation.expanded && playback.hasTrack &&
            presentation.geometry.isHardwarePoint(NSEvent.mouseLocation) {
            expand(); return true
        }
        updateHitRegion()
        // Buttons, timeline and artwork clicks inside the player never collapse it.
        return false
    }
    func stop() {
        hideTask?.cancel(); collapseTask?.cancel()
        hitTimer?.invalidate()
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        for token in notificationTokens { NotificationCenter.default.removeObserver(token) }
        for token in workspaceTokens { NSWorkspace.shared.notificationCenter.removeObserver(token) }
        panel.orderOut(nil)
    }
}
