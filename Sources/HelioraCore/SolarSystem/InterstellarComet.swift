import Foundation
import simd

/// Live flyby telemetry for a hyperbolic interstellar visitor (e > 1.0).
public struct InterstellarCometTelemetry: Equatable, Sendable {
    public var designation: String
    public var name: String
    public var eccentricity: Double
    public var perihelionAU: Double
    public var heliocentricDistanceAU: Double
    public var speedKmS: Double
    public var escapeSpeedKmS: Double
    public var hyperbolicExcessKmS: Double
    public var isUnbound: Bool { eccentricity > 1.0 && speedKmS > escapeSpeedKmS }
    public var comaRadiusKm: Double
    public var ionTailLengthKm: Double
    public var dustTailLengthKm: Double
}

/// Hyperbolic extrasolar comet 2I/2549 Borealis on an unbound e = 1.62 flyby through the inner-to-mid Solar System.
/// Kept outside the 36-body N-body gravity table so historical replay digests remain bit-identical.
public struct InterstellarComet: Sendable {
    public let name: String
    public let designation: String
    public let radiusKm: Double
    /// Perihelion distance in km.
    public let perihelionKm: Double
    /// Hyperbolic eccentricity strictly > 1.0.
    public let eccentricity: Double
    public let inclinationRad: Double
    public let ascendingNodeRad: Double
    public let argumentOfPeriapsisRad: Double
    /// Perihelion passage time relative to J2549 epoch (seconds).
    public let perihelionTime: SimulationTime

    /// Semi-major axis a = -q / (e - 1) < 0 for a hyperbolic orbit.
    public var semiMajorAxisKm: Double {
        -perihelionKm / (eccentricity - 1.0)
    }

    /// Hyperbolic excess velocity v_infinity = sqrt(mu / |a|) in km/s.
    public var hyperbolicExcessKmS: Double {
        sqrt(Astro.sunMu / abs(semiMajorAxisKm))
    }

    /// Featured 1.13.0 interstellar comet visitor passing near perihelion in June 2549.
    public static let borealis2549 = InterstellarComet(
        name: "Interstellar Comet 2I/2549 Borealis",
        designation: "2I/2549 Borealis",
        radiusKm: 4.8,
        perihelionKm: 0.88 * Astro.au,
        eccentricity: 1.62,
        inclinationRad: 41.6.radians,
        ascendingNodeRad: 218.0.radians,
        argumentOfPeriapsisRad: 128.5.radians,
        perihelionTime: SimulationTime.campaignStart + 18.0 * Astro.day
    )

    public init(
        name: String,
        designation: String,
        radiusKm: Double,
        perihelionKm: Double,
        eccentricity: Double,
        inclinationRad: Double,
        ascendingNodeRad: Double,
        argumentOfPeriapsisRad: Double,
        perihelionTime: SimulationTime
    ) {
        self.name = name
        self.designation = designation
        self.radiusKm = radiusKm
        self.perihelionKm = perihelionKm
        self.eccentricity = max(1.05, eccentricity)
        self.inclinationRad = inclinationRad
        self.ascendingNodeRad = ascendingNodeRad
        self.argumentOfPeriapsisRad = argumentOfPeriapsisRad
        self.perihelionTime = perihelionTime
    }

    /// Solves the hyperbolic Kepler equation M = e * sinh(H) - H for H via Newton-Raphson.
    public static func solveHyperbolicAnomaly(meanAnomaly M: Double, eccentricity e: Double) -> Double {
        var H = asinh(M / max(e, 1.01))
        for _ in 0..<14 {
            let f = e * sinh(H) - H - M
            let fp = e * cosh(H) - 1.0
            let step = f / max(fp, 1e-12)
            H -= step
            if abs(step) < 1e-12 { break }
        }
        return H
    }

    /// Heliocentric ecliptic position and velocity at the given simulation time.
    public func state(at time: SimulationTime) -> StateVector {
        let absA = abs(semiMajorAxisKm)
        let n = sqrt(Astro.sunMu / (absA * absA * absA))
        let M = n * (time - perihelionTime)
        let H = Self.solveHyperbolicAnomaly(meanAnomaly: M, eccentricity: eccentricity)

        let coshH = cosh(H)
        let sinhH = sinh(H)
        let rootE = sqrt(eccentricity * eccentricity - 1.0)

        // Perifocal position & velocity.
        let xP = absA * (eccentricity - coshH)
        let yP = absA * rootE * sinhH
        let r = absA * (eccentricity * coshH - 1.0)
        let factor = sqrt(Astro.sunMu * absA) / max(r, 1.0)
        let vxP = -factor * sinhH
        let vyP = factor * rootE * coshH

        let pos = perifocalToEcliptic(Vec3(xP, yP, 0))
        let vel = perifocalToEcliptic(Vec3(vxP, vyP, 0))
        return StateVector(position: pos, velocity: vel)
    }

    /// Dual cyan-teal ion tail + curved golden-white dust tail + coma around the hyperbolic nucleus.
    public func tails(at time: SimulationTime) -> CometTails {
        let s = state(at: time)
        let r = s.position.length
        let au = r / Astro.au
        let baseSub = CometTails.sublimation(atAU: au)
        // Extrasolar CO/H2O-rich outgassing yields a vivid cyan-teal coma and crisp dual tails.
        let activity = max(0.32, baseSub * 1.45)
        let strength = min(1.85, activity.squareRoot())
        let coma = 125_000.0 * strength
        let antiSun = s.position.normalizedOrZero
        let ionDir = (antiSun * (CometTails.solarWind * 1.15) - s.velocity).normalizedOrZero
        let ion = ionDir * (4.4e7 * strength)

        let retro = (-s.velocity).normalizedOrZero
        let dustDir = (antiSun * 0.68 + retro * 0.56).normalizedOrZero
        let dust = dustDir * (3.1e7 * strength)
        let dustBend = (retro * 0.78 - antiSun * 0.14).normalizedOrZero * (1.25e7 * strength)
        return CometTails(activity: activity, coma: coma, ion: ion, dust: dust, dustBend: dustBend)
    }

    /// Samples a hyperbolic trajectory arc centered around the given time for 3D Metal visualization.
    public func trajectoryArc(around time: SimulationTime, spanDays: Double = 90.0, count: Int = 72) -> [Vec3] {
        let n = max(8, count)
        let halfSpan = spanDays * 0.5 * Astro.day
        return (0...n).map { i in
            let u = Double(i) / Double(n)
            let t = time + (-halfSpan + u * (2.0 * halfSpan))
            return state(at: t).position
        }
    }

    /// Live telemetry readout for HUD and unit tests.
    public func telemetry(at time: SimulationTime) -> InterstellarCometTelemetry {
        let s = state(at: time)
        let r = s.position.length
        let v = s.velocity.length
        let vEsc = sqrt(2.0 * Astro.sunMu / max(r, 1.0))
        let t = tails(at: time)
        return InterstellarCometTelemetry(
            designation: designation,
            name: name,
            eccentricity: eccentricity,
            perihelionAU: perihelionKm / Astro.au,
            heliocentricDistanceAU: r / Astro.au,
            speedKmS: v,
            escapeSpeedKmS: vEsc,
            hyperbolicExcessKmS: hyperbolicExcessKmS,
            comaRadiusKm: t.coma,
            ionTailLengthKm: t.ion.length,
            dustTailLengthKm: t.dust.length
        )
    }

    private func perifocalToEcliptic(_ p: Vec3) -> Vec3 {
        let cO = cos(ascendingNodeRad), sO = sin(ascendingNodeRad)
        let ci = cos(inclinationRad), si = sin(inclinationRad)
        let cw = cos(argumentOfPeriapsisRad), sw = sin(argumentOfPeriapsisRad)

        let p1 = Vec3(cO * cw - sO * sw * ci, sO * cw + cO * sw * ci, sw * si)
        let p2 = Vec3(-cO * sw - sO * cw * ci, -sO * sw + cO * cw * ci, cw * si)
        return p1 * p.x + p2 * p.y
    }
}
