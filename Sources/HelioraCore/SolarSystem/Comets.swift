import Foundation

/// A comet's coma and tails at one moment, worked out from its orbit and the Sun.
public struct CometTails: Sendable {
    /// Water sublimation compared with 1 AU, by the formula of Marsden and Sekanina. It climbs steeply towards perihelion.
    public var activity: Double
    /// Radius of the visible coma in km.
    public var coma: Double
    /// The ion tail as a vector from the nucleus, in km. The solar wind carries it straight away from the Sun, with a small lag.
    public var ion: Vec3
    /// The dust tail follows position(s) = dust × s + dustBend × s², for s from 0 to 1. It curves back along the orbit.
    public var dust: Vec3, dustBend: Vec3
    public var isActive: Bool { activity > 0.002 }

    public init(activity: Double, coma: Double, ion: Vec3, dust: Vec3, dustBend: Vec3) {
        self.activity = activity; self.coma = coma; self.ion = ion; self.dust = dust; self.dustBend = dustBend
    }

    public static let solarWind = 400.0
    /// Share of the Sun's pull that light pressure cancels for typical tail dust.
    public static let dustPressure = 0.5

    public static func sublimation(atAU r: Double) -> Double {
        let x = r / 2.808
        return 0.111_262 * pow(x, -2.15) * pow(1 + pow(x, 5.093), -4.6142)
    }

    public init(_ id: BodyID, state s: StateVector) {
        let r = s.position.length, au = r / Astro.au, body = Catalog.body(id), size = (body.radius / 5.5).squareRoot()
        activity = CometTails.sublimation(atAU: au) * size
        let strength = min(1.6, activity.squareRoot())
        coma = 90_000 * strength
        let out = s.position.normalizedOrZero
        ion = (out * CometTails.solarWind - s.velocity).normalizedOrZero * (3.8e7 * strength)
        // Grains let go some days ago now drift on wider orbits. Two of them fix the curve of the tail.
        let age = 42 * Astro.day * max(0.35, min(1.5, au)).squareRoot()
        func grain(_ seconds: Double) -> Vec3 {
            let then = Kepler.propagate(s, mu: Astro.sunMu, seconds: -seconds)
            return Kepler.propagate(then, mu: Astro.sunMu * (1 - CometTails.dustPressure), seconds: seconds).position - s.position
        }
        // Distance grows with the square of the age, so the halfway point left 0.7 of the time ago.
        let end = grain(age), half = grain(age * 0.5.squareRoot())
        dust = 4 * half - end
        dustBend = 2 * end - 4 * half
    }
    public init(_ id: BodyID, in sky: EphemerisSnapshot) { self.init(id, state: sky[id]) }

    public func dustPosition(_ s: Double) -> Vec3 { dust * s + dustBend * (s * s) }
}


/// Active great comet C/2549 Heliora on a 0.74 AU perihelion pass in June 2549.
/// Kept outside the 36-body N-body gravity table so historical replay digests remain bit-identical.
public struct ActiveComet: Sendable {
    public let name: String
    public let designation: String
    public let radiusKm: Double
    public let elements: OrbitalElements

    public static let heliora2549 = ActiveComet(
        name: "Comet C/2549 Heliora",
        designation: "C/2549 Heliora",
        radiusKm: 7.2,
        elements: OrbitalElements(
            semiMajorAxis: 2.85 * Astro.au,
            eccentricity: 0.74,
            inclination: 18.4.radians,
            ascendingNode: 112.5.radians,
            argumentOfPeriapsis: 64.0.radians,
            trueAnomaly: 0.08,
            mu: Astro.sunMu
        )
    )

    public func state(at time: SimulationTime) -> StateVector {
        let dt = time.seconds - SimulationTime.campaignStart.seconds
        let n = sqrt(Astro.sunMu / pow(elements.semiMajorAxis, 3))
        let M = 0.035 + n * dt
        var E = M + elements.eccentricity * sin(M)
        for _ in 0..<7 { E -= (E - elements.eccentricity * sin(E) - M) / (1 - elements.eccentricity * cos(E)) }
        let nu = 2 * atan2(sqrt(1 + elements.eccentricity) * sin(E / 2), sqrt(1 - elements.eccentricity) * cos(E / 2))
        var el = elements
        el.trueAnomaly = nu
        return el.state
    }

    public func tails(at time: SimulationTime) -> CometTails {
        let s = state(at: time)
        let r = s.position.length, au = max(0.3, r / Astro.au)
        let activity = CometTails.sublimation(atAU: au) * (radiusKm / 5.5).squareRoot() * 1.45
        let strength = min(2.2, activity.squareRoot())
        let coma = 115_000 * strength
        let out = s.position.normalizedOrZero
        let ionDir = (out * CometTails.solarWind - s.velocity).normalizedOrZero
        let ion = ionDir * (4_600_000 * strength)
        // Curved golden-white dust tail bending gracefully back along the comet's orbital wake.
        let vHat = s.velocity.normalizedOrZero
        let dust = (out * 0.72 - vHat * 0.69).normalizedOrZero * (3_400_000 * strength)
        let dustBend = (-vHat * 0.85 - out * 0.15).normalizedOrZero * (2_100_000 * strength)
        return CometTails(activity: activity, coma: coma, ion: ion, dust: dust, dustBend: dustBend)
    }
}
