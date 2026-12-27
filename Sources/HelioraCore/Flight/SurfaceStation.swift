import Foundation
import simd

/// Weather and light at a place on the ground, for a ship on its gear or a walker beside it.
public struct SurfaceStation: Hashable, Sendable {
    /// Weight of things at rest in m/s², with the turn of the world taken off.
    public var gravity: Double
    /// Kelvin.
    public var temperature: Double
    /// Bar, zero without air.
    public var pressure: Double
    /// Height of the Sun over a level horizon in degrees.
    public var sun: Double
    /// Height of the ground in km.
    public var ground: Double
    public var groundText: String { abs(ground) < 0.0005 ? "Sea level" : (ground < 0 ? "−" : "") + (abs(ground) < 10 ? String(format: "%.0f m", abs(ground) * 1000) : String(format: "%.1f km", abs(ground))) }

    public init(_ id: BodyID, at d: Vec3, time: SimulationTime, sky: EphemerisSnapshot) {
        let body = Catalog.body(id), field = GroundModel.of(id), h = field?.field == nil ? 0 : field!.height(d), r = body.radius + h, turn = body.spin.radians / Astro.day
        ground = h
        gravity = (body.mu / (r * r) - turn * turn * r * (d.x * d.x + d.y * d.y)) * 1000
        pressure = AtmosphereProfile.of(id)?.pressure(at: h) ?? 0
        let place = body.orientation(at: time).act(d), from = sky[id].position, light = (-(from + place * r)).normalizedOrZero
        sun = asin(place.dot(light).clamped(-1, 1)).degrees
        temperature = SurfaceStation.temperature(id, latitude: asin(d.z.clamped(-1, 1)), height: h, sun: sin(sun.radians), distance: from.length / Astro.au)
    }

    /// Air holds heat and thins it out with height. Bare ground follows the Sun, down to the cold of its night.
    static func temperature(_ id: BodyID, latitude: Double, height: Double, sun s: Double, distance: Double) -> Double {
        let up = max(s, 0)
        switch id {
        case .venus: return 737 - 7.9 * height
        case .earth: return 300 - 42 * pow(sin(latitude), 2) - 6.5 * max(height, 0) + 9 * (up - 0.35)
        case .mars: return 188 + 92 * pow(up, 0.6) * cos(latitude) - 1.0 * height
        case .titan: return 93.7 - 0.9 * max(height, 0)
        case .pluto: return 38 + 9 * up
        case .triton: return 37 + 2 * up
        default:
            let night: Double = switch id { case .moon: 95; case .mercury: 100; case .io: 90; case .europa: 60; case .ganymede, .callisto: 75; case .enceladus: 45; case .phobos, .deimos: 130; case .ceres, .vesta: 100; case .iapetus: 60; case .halley, .encke, .churyumov: 110; default: 55 }
            // Sunlight on ground that takes in most of it and shines the heat back out.
            let dark: Double = switch id { case .moon, .mercury: 0.91; case .enceladus: 0.19; case .europa: 0.38; case .io: 0.42; case .ganymede: 0.60; case .callisto: 0.80; case .mimas, .tethys, .dione, .rhea: 0.45; default: 0.85 }
            return max(night, pow(1361 / (distance * distance) * dark * up / (0.95 * Astro.stefanBoltzmann), 0.25))
        }
    }
}
