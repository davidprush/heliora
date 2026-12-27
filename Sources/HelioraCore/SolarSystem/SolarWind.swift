import Foundation
import simd

/// An active coronal mass ejection (CME) and solar-storm state near the Sun and throughout the system.
public struct SolarCME: Hashable, Sendable {
    /// True when a CME eruption is expanding or a solar storm is sweeping past.
    public var isActive: Bool
    /// Ejection azimuth around the Sun in radians.
    public var azimuth: Double
    /// Expansion front in solar radii (1.0...6.0 near the Sun).
    public var expansionRadii: Double
    /// Flux multiplier relative to quiet solar wind (1.0...5.5).
    public var fluxMultiplier: Double
    /// Estimated unshielded hull radiation dose rate in mSv/h at the sampled position.
    public var radiationMSvPerHour: Double
    /// Polar aurora intensification multiplier (1.0...2.4).
    public var auroraBoost: Double
    public var title: String {
        if fluxMultiplier >= 3.2 { return "Severe CME Storm" }
        if isActive { return "Active CME" }
        return "Quiet Corona"
    }
}

/// The stream of charged particles from the Sun at one place, with what it does to a planet's lights.
/// The pattern is made up but keeps the habits of the real wind: it turns with the Sun, thins out with the square of the distance, has fast and slow streams and now and then a storm.
public struct SolarWind: Hashable, Sendable {
    /// km/s, particles in a cubic centimetre and pressure in nanopascals.
    public var speed: Double, density: Double, pressure: Double
    /// Strength of the lights from 0 to 1.
    public var activity: Double
    /// A storm is passing.
    public var isStorm: Bool
    /// Particle radiation dose rate in mSv/h at this point.
    public var radiationMSvPerHour: Double
    /// Aurora intensification factor driven by solar wind & CMEs (1.0...2.4).
    public var auroraBoost: Double

    /// The planetary index from 0 to 9 that goes with it.
    public var kp: Double { min(9, activity * 9) }
    public var title: String { isStorm ? "Storm" : speed > 560 ? "Fast stream" : activity > 0.45 ? "Unsettled" : "Quiet" }

    /// Turn of the Sun seen from space, in seconds, and the usual speed of the wind.
    public static let rotation = 25.38 * Astro.day, usual = 430.0

    public init(speed: Double, density: Double, pressure: Double, activity: Double, isStorm: Bool, radiationMSvPerHour: Double = 0.04, auroraBoost: Double = 1.0) {
        self.speed = speed; self.density = density; self.pressure = pressure; self.activity = activity; self.isStorm = isStorm
        self.radiationMSvPerHour = radiationMSvPerHour; self.auroraBoost = auroraBoost
    }

    /// Active CME eruption & storm envelope at a place in km from the Sun.
    public static func cme(at place: Vec3, time: SimulationTime, forcedStorm: Double = 0) -> SolarCME {
        let r = max(place.length, Catalog.body(.sol).radius), au = max(r / Astro.au, 0.01)
        let cycle = (time.seconds / (2.4 * Astro.day)).truncatingRemainder(dividingBy: 1)
        let natural = cycle < 0.35 ? sin(cycle / 0.35 * .pi) : 0.0
        let intensity = max(natural, forcedStorm.clamped(0, 1))
        let az = (time.seconds / (9.0 * Astro.day)).truncatingRemainder(dividingBy: 2 * .pi)
        let expansion = 1.15 + intensity * 3.8
        let flux = 1.0 + intensity * 4.2
        // Inverse-square radiation flux; quiet ~0.04 mSv/h at 1 AU, storm up to ~2.2 mSv/h at 1 AU.
        let dose = (0.04 + 2.1 * intensity * intensity) / (au * au)
        let boost = 1.0 + 1.35 * intensity
        return SolarCME(isActive: intensity > 0.18, azimuth: az, expansionRadii: expansion, fluxMultiplier: flux, radiationMSvPerHour: dose, auroraBoost: boost)
    }

    /// Wind at a place in km from the Sun.
    public static func at(_ place: Vec3, time: SimulationTime, forcedStorm: Double = 0) -> SolarWind {
        let r = max(place.length, Catalog.body(.sol).radius), au = r / Astro.au, left = time.seconds - r / usual
        let turn = atan2(place.y, place.x) - 2 * .pi * left / rotation
        // Two fast streams from the coronal holes sweep past in every turn of the Sun.
        let stream = pow(max(0, cos(2 * turn + 0.7 * sin(turn))), 3)
        var speed = 350 + 290 * stream, dense = 1 - 0.45 * stream, storm = forcedStorm.clamped(0, 1)
        let slot = 3.5 * Astro.day, first = Int((left / slot).rounded(.down))
        for k in first - 1...first {
            let h = chance(k); guard h < 0.30 else { continue }
            let since = (left - (Double(k) + 0.15 + 2 * h) * slot) / Astro.day; guard since > 0 else { continue }
            storm = max(storm, min(1, since / 0.12) * exp(-since / 0.9))
        }
        speed += 320 * storm; dense += 3.2 * storm
        let gust = 0.5 * sin(left / 2900) + 0.3 * sin(left / 1130 + 1.3) + 0.2 * sin(left / 410 + 4)
        let density = 6 * dense * (1 + 0.22 * gust) / (au * au), pressure = 1.6726e-6 * density * speed * speed
        // The field of the wind has to point against the planet's for its energy to get in, and it wanders.
        let field = 0.75 + 0.35 * sin(left / 7300 + 0.4) + 0.15 * sin(left / 1900)
        let cme = SolarWind.cme(at: place, time: time, forcedStorm: storm)
        let baseAct = 1 - exp(-0.34 * pressure * au * au * field)
        let act = min(1.0, baseAct * (1.0 + 0.45 * storm))
        return SolarWind(speed: speed, density: density, pressure: pressure, activity: act, isStorm: storm > 0.35, radiationMSvPerHour: cme.radiationMSvPerHour, auroraBoost: cme.auroraBoost)
    }
    public static func around(_ id: BodyID, in sky: EphemerisSnapshot, forcedStorm: Double = 0) -> SolarWind { at(sky[id].position, time: sky.time, forcedStorm: forcedStorm) }

    private static func chance(_ k: Int) -> Double {
        var h = UInt64(bitPattern: Int64(k)) &* 0x9E37_79B9_7F4A_7C15; h ^= h >> 29; h = h &* 0xBF58_476D_1CE4_E5B9; h ^= h >> 32
        return Double(h & 0xFF_FFFF) / 16_777_216
    }
}
