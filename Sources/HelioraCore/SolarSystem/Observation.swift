import Foundation

/// What the crew can say about something in the sky from where the ship is.
public struct Observation: Sendable, Hashable {
    /// Kilometres from the ship, and from the Sun.
    public var range: Double, sunDistance: Double
    /// Angle Sun, object, ship in radians: 0 is fully lit, π is backlit. Nil for the Sun.
    public var phase: Double?
    /// Apparent width in arcseconds. Zero for a point in space.
    public var angularDiameter: Double

    /// Seconds that light takes to reach the ship.
    public var lightTime: Double { range / Observation.speedOfLight }
    /// Lit share of the visible disc.
    public var litShare: Double? { phase.map { (1 + cos($0)) / 2 } }

    public static let speedOfLight = 299_792.458
    public static let arcsecond = Double.pi / 648_000

    /// The body that stands in front of a point, if there is one. Positions are heliocentric.
    public static func blocker(of point: Vec3, from observer: Vec3, in sky: EphemerisSnapshot, except id: BodyID? = nil) -> BodyID? {
        let to = point - observer, far = to.length, ray = to / max(far, 1e-9), left = id.map { Catalog.position(of: $0) } ?? -1
        for (i, b) in Catalog.pulls.enumerated() where i != left {
            let c = sky.states[i].position - observer, along = c.dot(ray)
            if along > 0, along < far, c.lengthSquared - along * along < b.radius * b.radius { return Catalog.bodies[i].id }
        }
        return nil
    }

    /// Positions are heliocentric.
    public init(of point: Vec3, radius: Double = 0, from observer: Vec3, isSun: Bool = false) {
        let d = point - observer
        range = d.length; sunDistance = point.length
        phase = isSun ? nil : Observation.phaseAngle(at: point, from: observer)
        angularDiameter = Observation.angularDiameter(radius: radius, range: range)
    }
    public init(of id: BodyID, from observer: Vec3, in sky: EphemerisSnapshot) {
        self.init(of: sky[id].position, radius: Catalog.body(id).radius, from: observer, isSun: id == .sol)
    }

    public static func phaseAngle(at point: Vec3, from observer: Vec3) -> Double {
        let sun = -point, ship = observer - point
        return atan2(sun.cross(ship).length, sun.dot(ship))
    }
    /// Width of a sphere's visible disc in arcseconds. From inside or on the surface it fills half the sky.
    public static func angularDiameter(radius: Double, range: Double) -> Double {
        radius <= 0 ? 0 : 2 * asin(min(1, radius / max(range, 1e-9))) / arcsecond
    }
}

/// The ship's optical telescope: a real mirror with a real limit.
public struct Telescope: Sendable, Hashable {
    /// Mirror width in metres.
    public static let aperture = 1.0
    public static let wavelength = 550e-9
    /// Vertical field of the unaided view in degrees. Magnification is counted from it.
    public static let baseField = 46.0
    public static let maximumMagnification = 20_000.0

    public var magnification: Double
    public init(magnification: Double) { self.magnification = magnification.clamped(1, Telescope.maximumMagnification) }

    /// Vertical field of view in radians.
    public var field: Double { 2 * atan(tan(Telescope.baseField.radians / 2) / magnification) }
    public var fieldArcseconds: Double { field / Observation.arcsecond }
    /// The Rayleigh limit: the closest two points that the mirror can tell apart, in arcseconds.
    public static var resolution: Double { 1.22 * wavelength / aperture / Observation.arcsecond }
    public static func resolves(_ arcseconds: Double) -> Bool { arcseconds > resolution }

    /// The power at which something this wide fills a share of the field.
    public static func fitting(arcseconds: Double, share: Double = 0.62) -> Telescope {
        let wanted = max(arcseconds * Observation.arcsecond / share, 1e-9)
        return Telescope(magnification: tan(baseField.radians / 2) / tan(min(wanted, baseField.radians) / 2))
    }
}
