import Foundation

@main struct AudioBarMotionChecks {
    static func main() {
        var silent = AudioBarMotion()
        precondition(silent.update(bands: [0, 0, 0, 0]) == [0, 0, 0, 0])
        // Music dominated by any one band must still animate the entire indicator.
        for band in 0..<4 {
            var motion = AudioBarMotion()
            var input = [Double](repeating: 0, count: 4)
            input[band] = 0.9
            var levels = motion.update(bands: input)
            precondition(levels.allSatisfy { $0 > 0.15 && $0 <= 1 })
            for _ in 0..<12 { levels = motion.update(bands: input) }
            precondition(levels.min()! / levels.max()! > 0.55)
            precondition(levels.max()! - levels.min()! > 0.02)
            let peak = levels
            levels = motion.update(bands: [0, 0, 0, 0])
            precondition(zip(levels, peak).allSatisfy { $0 < $1 })
            for _ in 0..<80 { levels = motion.update(bands: [0, 0, 0, 0]) }
            precondition(levels == [0, 0, 0, 0])
        }
        var malformed = AudioBarMotion()
        precondition(malformed.update(bands: [.nan, .infinity, -1]).allSatisfy { $0 == 0 })
        precondition(malformed.update(bands: [100, 100, 100, 100]).allSatisfy { $0.isFinite && (0...1).contains($0) })
        print("Audio bar motion checks passed: balanced bass/treble response across all bars, varied movement, silence decay and bounded inputs.")
    }
}
