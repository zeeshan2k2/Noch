import AppKit

struct NotchGeometry: Equatable {
    static let expandedContentHeight: CGFloat = 148
    static let expandedArtworkSide: CGFloat = 52
    static let horizontalPadding: CGFloat = 16
    static let contentTopPadding: CGFloat = 10
    let screenFrame: CGRect
    let scale: CGFloat
    let notchWidth: CGFloat
    let topInset: CGFloat
    let centerX: CGFloat
    var hasNotch: Bool { topInset > 0 && notchWidth > 0 }
    var compactSize: CGSize {
        CGSize(width: hasNotch ? notchWidth + 84 : 112,
               height: hasNotch ? max(24, topInset - 0.25) : 34)
    }
    var expandedSize: CGSize { CGSize(width: max(380, compactSize.width), height: topInset + Self.expandedContentHeight) }
    var panelFrame: CGRect {
        CGRect(x: aligned(centerX - expandedSize.width / 2),
               y: aligned(screenFrame.maxY - expandedSize.height),
               width: expandedSize.width, height: expandedSize.height)
    }
    func aligned(_ value: CGFloat) -> CGFloat { (value * max(scale, 1)).rounded() / max(scale, 1) }

    func surfaceFrame(size: CGSize) -> CGRect {
        CGRect(x: centerX - size.width / 2, y: screenFrame.maxY - size.height, width: size.width, height: size.height)
    }
    var hardwareFrame: CGRect {
        CGRect(x: centerX - notchWidth / 2, y: screenFrame.maxY - topInset, width: notchWidth, height: topInset)
    }
    func isHardwarePoint(_ point: CGPoint) -> Bool {
        hasNotch && point.x >= hardwareFrame.minX && point.x <= hardwareFrame.maxX &&
            point.y >= hardwareFrame.minY && point.y <= hardwareFrame.maxY
    }
    func containsSurface(_ point: CGPoint, size: CGSize, includeHardware: Bool) -> Bool {
        if isHardwarePoint(point) { return includeHardware }
        let rect = surfaceFrame(size: size)
        guard point.x >= rect.minX, point.x <= rect.maxX, point.y >= rect.minY, point.y <= rect.maxY else { return false }
        let fraction = min(1, max(0, (size.height - compactSize.height) / max(1, expandedSize.height - compactSize.height)))
        let radius: CGFloat = 15 + 7 * fraction
        return point.y > rect.maxY - radius || CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil).contains(point)
    }

    @MainActor static func preferred() -> NotchGeometry? {
        let screen = NSScreen.screens.first { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return false }
            return CGDisplayIsBuiltin(number.uint32Value) != 0 && screen.safeAreaInsets.top > 0
        } ?? NSScreen.screens.first
        guard let screen else { return nil }
        let left = screen.auxiliaryTopLeftArea
        let right = screen.auxiliaryTopRightArea
        let width = (left != nil && right != nil) ? max(0, right!.minX - left!.maxX) : 0
        return NotchGeometry(screenFrame: screen.frame, scale: screen.backingScaleFactor,
                             notchWidth: width, topInset: width > 0 ? screen.safeAreaInsets.top : 0,
                             centerX: screen.frame.midX)
    }
}

/// Pointer-opened players close on exit; keyboard/menu-opened players arm on entry.
struct NotchPointerPolicy {
    private(set) var hasEntered = false
    mutating func begin(pointerInside: Bool) { hasEntered = pointerInside }
    mutating func shouldDismiss(pointerInside: Bool, interacting: Bool, switchingSpace: Bool) -> Bool {
        if pointerInside { hasEntered = true }
        return hasEntered && !pointerInside && !interacting && !switchingSpace
    }
}
