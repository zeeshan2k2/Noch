import SwiftUI

struct WaveColor: Codable, Equatable {
    var red: Double
    var green: Double
    var blue: Double
    var color: Color { Color(.sRGB, red: red, green: green, blue: blue, opacity: 1) }
    var isValid: Bool { [red, green, blue].allSatisfy { $0.isFinite && (0...1).contains($0) } }
    init(red: Double, green: Double, blue: Double) { self.red = red; self.green = green; self.blue = blue }
    init(_ color: Color) {
        let rgb = NSColor(color).usingColorSpace(.sRGB) ?? .systemOrange
        red = min(1, max(0, rgb.redComponent)); green = min(1, max(0, rgb.greenComponent)); blue = min(1, max(0, rgb.blueComponent))
    }
    static let orange = WaveColor(red: 1, green: 0.58, blue: 0.12)
    static let palette = [WaveColor(red: 0.64, green: 0.35, blue: 1), .orange,
                          WaveColor(red: 0.24, green: 0.58, blue: 1), WaveColor(red: 1, green: 0.32, blue: 0.62)]
    func blended(with next: WaveColor, fraction: Double) -> WaveColor {
        WaveColor(red: red + (next.red - red) * fraction, green: green + (next.green - green) * fraction, blue: blue + (next.blue - blue) * fraction)
    }
}

enum WaveColorMode: String, Codable, CaseIterable, Identifiable {
    case solid, multicolor, cycle
    var id: String { rawValue }
    var title: String {
        switch self { case .solid: "Solid"; case .multicolor: "Multicolor"; case .cycle: "Color Cycle" }
    }
}

struct WaveAppearance: Codable, Equatable {
    var mode: WaveColorMode = .solid
    var solid = WaveColor.orange
    var palette = WaveColor.palette
    /// Duration of one complete trip through the palette.
    var cycleDuration: Double = 8
    var isValid: Bool { solid.isValid && palette.count == 4 && palette.allSatisfy(\.isValid) && cycleDuration.isFinite && (4...24).contains(cycleDuration) }
    func barColor(_ index: Int, time: Double, animate: Bool) -> WaveColor {
        switch mode {
        case .solid: return solid
        case .multicolor: return palette[index % palette.count]
        case .cycle:
            guard animate, time.isFinite else { return palette[0] }
            let phase = max(0, time).truncatingRemainder(dividingBy: cycleDuration) / cycleDuration * Double(palette.count)
            let current = Int(phase) % palette.count
            let fraction = phase - floor(phase)
            let eased = fraction * fraction * (3 - 2 * fraction)
            return palette[current].blended(with: palette[(current + 1) % palette.count], fraction: eased)
        }
    }
}
