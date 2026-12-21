import AppKit

@MainActor
enum MenuBarIcon {
    static func make() -> NSImage {
        // Use the approved app-logo silhouette, not a separately drawn letter.
        let image = NSImage(named: "MenuBarLogo")?.copy() as? NSImage ?? NSImage(size: NSSize(width: 18, height: 18))
        image.size = NSSize(width: 18, height: 18)
        image.isTemplate = true
        image.accessibilityDescription = "Noch"
        return image
    }
}
