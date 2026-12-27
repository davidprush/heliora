import Foundation
import simd

/// A curated survey waypoint in the main asteroid belt (Ceres / Vesta / Belt Relay Outpost).
public struct BeltSurveyWaypoint: Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var body: BodyID
    public var altitudeKm: Double
    public var description: String

    public static let all: [BeltSurveyWaypoint] = [
        BeltSurveyWaypoint(id: "ceres-dawn", title: "Ceres Dawn Survey", body: .ceres, altitudeKm: 320, description: "Occator crater brine deposits and tumbling belt boulders."),
        BeltSurveyWaypoint(id: "vesta-ridge", title: "Vesta Rheasilvia Ridge", body: .vesta, altitudeKm: 210, description: "Giant southern impact basin and exposed metallic core ejecta."),
        BeltSurveyWaypoint(id: "belt-outpost", title: "Belt Outpost 2549", body: .ceres, altitudeKm: 880, description: "Main-belt survey relay surrounded by sunlit silicate & Fe-Ni asteroids.")
    ]
}

/// Deterministic local cluster of instanced tumbling asteroids around a belt body or waypoint.
public struct LocalAsteroidCluster: Sendable {
    public struct Rock: Sendable {
        /// Offset in kilometres around the cluster anchor.
        public var offsetKm: SIMD3<Float>
        /// Radius in kilometres.
        public var radiusKm: Float
        /// Spin axis and angular speed (rad/s).
        public var spinAxis: SIMD3<Float>
        public var spinRate: Float
        /// Specular glint factor (0.2...1.0; higher for Fe-Ni metallic rocks).
        public var glint: Float
        public var seed: Float
    }

    public let rocks: [Rock]

    public init(count: Int = 96, spreadKm: Float = 160, seed: UInt64 = 254911) {
        var rng = SeededRandom(seed: seed)
        var list: [Rock] = []
        list.reserveCapacity(count)
        for i in 0..<count {
            let theta = Float(rng.range(0, 2 * .pi))
            let z = Float(rng.range(-0.65, 0.65))
            let r = spreadKm * Float(0.24 + 0.76 * pow(rng.unit(), 0.65))
            let xy = sqrt(max(0.01, 1 - z * z))
            let pos = SIMD3<Float>(cos(theta) * xy * r, sin(theta) * xy * r, z * r * 0.55)
            let radius = Float(0.18 + pow(rng.unit(), 2.4) * 2.8)
            let ax = normalize(SIMD3<Float>(Float(rng.range(-1, 1)), Float(rng.range(-1, 1)), Float(rng.range(-1, 1)) + 0.01))
            let rate = Float(rng.range(0.08, 0.45))
            let glint = Float(0.25 + 0.75 * pow(rng.unit(), 1.6))
            list.append(Rock(offsetKm: pos, radiusKm: radius, spinAxis: ax, spinRate: rate, glint: glint, seed: Float(i) * 1.73))
        }
        self.rocks = list
    }
}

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
