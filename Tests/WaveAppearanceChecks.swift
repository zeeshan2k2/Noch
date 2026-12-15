import Foundation

@main struct WaveAppearanceChecks {
    static func main() throws {
        var style = WaveAppearance()
        precondition(style.isValid && style.mode == .solid)
        precondition(style.barColor(3, time: 99, animate: true) == .orange)
        style.mode = .multicolor
        for index in 0..<4 { precondition(style.barColor(index, time: 100, animate: true) == style.palette[index]) }
        style.mode = .cycle
        let step = style.cycleDuration / 4
        for index in 0..<4 { precondition(style.barColor(0, time: Double(index) * step, animate: true) == style.palette[index]) }
        precondition(style.barColor(3, time: style.cycleDuration, animate: true) == style.palette[0])
        precondition(style.barColor(0, time: 100, animate: false) == style.palette[0])
        let blended = style.barColor(0, time: step / 2, animate: true)
        precondition(blended == style.palette[0].blended(with: style.palette[1], fraction: 0.5))
        style.palette[2] = WaveColor(red: 0.1, green: 0.2, blue: 0.3)
        style.cycleDuration = 15
        let restored = try JSONDecoder().decode(WaveAppearance.self, from: JSONEncoder().encode(style))
        precondition(restored == style && restored.isValid)
        style.palette = []
        precondition(!style.isValid)
        style.palette = WaveColor.palette; style.cycleDuration = 0
        precondition(!style.isValid)
        print("Wave appearance checks passed: solid/multicolor palettes, smooth cycle boundaries, static reduced-motion colors and persisted custom choices.")
    }
}
