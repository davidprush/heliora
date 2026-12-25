import Foundation

/// A repeatable sample of the main belt between 2.1 and 3.3 AU, with the Kirkwood gaps left open.
public struct AsteroidBelt: Sendable {
    public let batch: OrbitBatch
    /// Relative size of each rock, 0 to 1.
    public let sizes: [Float]
    /// Resonances with Jupiter that clear the belt, in AU.
    public static let gaps = [2.50, 2.825, 2.958]

    /// Positions come out in AU.
    public init(count: Int = 6000, seed: UInt64 = 2549) {
        var random = SeededRandom(seed: seed), batch = OrbitBatch(), sizes: [Float] = []
        while batch.count < count {
            let a = 2.7 + 0.55 * (random.unit() + random.unit() - 1) * 1.15
            guard a > 2.08, a < 3.32, !AsteroidBelt.gaps.contains(where: { abs($0 - a) < 0.018 }) else { continue }
            let year = 2 * Double.pi * sqrt(a * a * a / (Astro.sunMu / pow(Astro.au, 3)))
            batch.append(semiMajorAxis: a, eccentricity: 0.02 + 0.17 * random.unit() * random.unit() * 2, inclination: (random.unit() * random.unit() * 22).radians,
                         node: random.range(0, 2 * .pi), periapsis: random.range(0, 2 * .pi), meanAnomaly: random.range(0, 2 * .pi), meanMotion: 2 * .pi / year)
            sizes.append(Float(pow(random.unit(), 3)))
        }
        self.batch = batch
        self.sizes = sizes
    }
}
