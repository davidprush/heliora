import Foundation
import HelioraCore
import simd

/// Sunlight that a world throws back at the ship: earthshine, the ochre of Mars, the amber of Jupiter and Saturn, the grey of the Moon.
struct PlanetGlow {
    /// Towards the middle of the light, which leans to the day side, and towards the middle of the world.
    var towards: Vec3, axis: Vec3
    /// Sine of the world's angular radius, and the share of the half sky it fills.
    var sine: Double
    var share: Double { sine * sine }
    /// Light on a surface that faces it when it fills the whole sky, against sunlight of 1, then the colour of its sunlit ground.
    var light: SIMD3<Float>, ground: SIMD3<Float>
    /// Brightness of its air at the rim.
    var rim: Float

    /// Share of sunlight that a round matt world returns at a phase angle, seen from far away: 1 when full, 1/π when half lit, 0 when new.
    static func phase(_ angle: Double) -> Double { (sin(angle) + (.pi - angle) * cos(angle)) / .pi }

    /// Mean colour of the sunlit side. Clouds and ice are in it.
    static func ground(_ id: BodyID) -> SIMD3<Float> {
        switch id {
        case .sol: .zero
        case .earth: [0.31, 0.40, 0.56]
        case .mars: [0.42, 0.215, 0.105]
        case .jupiter: [0.56, 0.44, 0.30]
        case .saturn: [0.56, 0.46, 0.29]
        case .moon: [0.155, 0.15, 0.142]
        case .venus: [0.80, 0.70, 0.48]
        case .mercury: [0.15, 0.138, 0.125]
        case .io: [0.62, 0.52, 0.24]
        case .titan: [0.32, 0.22, 0.09]
        case .europa, .enceladus: [0.66, 0.67, 0.68]
        default: BodyAppearance.of(id).tint * 0.45
        }
    }

    init(_ id: BodyID, from ship: Vec3, center: Vec3, radius: Double, sun: Vec3) {
        let to = center - ship, far = max(to.length, radius * 1.000_001)
        axis = to.normalizedOrZero
        sine = id == .sol ? 0 : min(0.999_9, radius / far)
        let height = -axis.dot(sun), angle = acos(height.clamped(-1, 1)), near = sine * sine
        // Low over the ground the light follows the height of the Sun. Far away it follows the phase.
        let lit = PlanetGlow.phase(angle) * (2.0 / 3) * (1 - near) + max(0, height) * near + 0.02 * near
        let side = (sun - axis * axis.dot(sun)).normalizedOrZero
        towards = (axis + side * (sine * 0.6 * (1 - height) / 2)).normalizedOrZero
        ground = PlanetGlow.ground(id)
        light = ground * Float(lit * 1.18 * 1.45)
        rim = BodyAppearance.of(id).air.map { min(1, $0.brightness) * (id == .earth ? 1.2 : 0.7) } ?? 0
    }

    /// The world that lights the ship most.
    static func strongest(at ship: Vec3, in sky: EphemerisSnapshot) -> PlanetGlow? {
        let sun = (-ship).normalizedOrZero
        var best: (PlanetGlow, Float)?
        for (i, b) in Catalog.bodies.enumerated() where b.id != .sol {
            let c = sky.states[i].position, far = (c - ship).length
            guard b.radius > far * 0.004 else { continue }
            let g = PlanetGlow(b.id, from: ship, center: c, radius: b.radius, sun: sun), power = simd_reduce_max(g.light) * Float(g.share)
            if power > best?.1 ?? -1 { best = (g, power) }
        }
        return best?.0
    }

    func apply(to frame: inout FrameUniforms) {
        frame.planetLight = SIMD4(towards.float, Float(share)); frame.planetColor = SIMD4(light, 0)
        frame.planetAxis = SIMD4(axis.float, Float(sine)); frame.planetAlbedo = SIMD4(ground, rim)
    }
}
