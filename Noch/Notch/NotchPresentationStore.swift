import AppKit
import Observation

@MainActor @Observable
final class NotchPresentationStore {
    var expanded = false
    var isInteracting = false
    var geometry = NotchGeometry(screenFrame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                 scale: 2, notchWidth: 180, topInset: 32, centerX: 720)
    var visibleSize: CGSize { expanded ? geometry.expandedSize : geometry.compactSize }
}
