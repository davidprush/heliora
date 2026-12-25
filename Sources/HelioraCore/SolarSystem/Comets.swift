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
