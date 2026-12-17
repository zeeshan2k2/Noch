import Foundation

/// A visual mix of measured audio bands, rather than a left-to-right spectrum.
/// Shared energy lets every bar follow bass-heavy music; different blends and
/// response times retain movement across the whole indicator without fake beats.
struct AudioBarMotion {
    private(set) var levels = [Double](repeating: 0, count: 4)
    private static let mixes: [[Double]] = [
        [0.20, 0.15, 0.45, 0.20],
        [0.40, 0.25, 0.15, 0.20],
        [0.20, 0.25, 0.20, 0.35],
        [0.25, 0.40, 0.15, 0.20]
    ]
    private static let attack = [0.85, 0.70, 0.60, 0.80]
    private static let release = [0.22, 0.28, 0.18, 0.25]

    mutating func update(bands: [Double]) -> [Double] {
        let input = (0..<4).map { index -> Double in
            guard bands.indices.contains(index), bands[index].isFinite else { return 0 }
            return min(1, max(0, bands[index]))
        }
        let energy = sqrt(input.reduce(0) { $0 + $1 * $1 } / 4)
        for index in 0..<4 {
            let blend = zip(input, Self.mixes[index]).reduce(0) { $0 + $1.0 * $1.1 }
            let target = min(1, 1.35 * (0.35 * energy + 0.65 * blend))
            let response = target > levels[index] ? Self.attack[index] : Self.release[index]
            levels[index] += (target - levels[index]) * response
            if levels[index] < 0.0001 { levels[index] = 0 }
        }
        return levels
    }
}
