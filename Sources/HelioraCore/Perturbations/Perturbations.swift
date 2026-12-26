import Foundation
import simd

/// What sunlight can push on: the area that faces the Sun for each kilogram, and how much of the light bounces back.
public struct CraftSurface: Codable, Hashable, Sendable {
    /// m²/kg.
    public var areaToMass: Double
    /// 1 takes up all light, 2 sends all of it straight back.
    public var reflectivity: Double
    public init(areaToMass: Double, reflectivity: Double) { self.areaToMass = areaToMass; self.reflectivity = reflectivity }
    /// From a lead ball to a gossamer sail.
    public static let areas = 0.001...100.0, reflectivities = 1.0...2.0
    public var isValid: Bool { CraftSurface.areas.contains(areaToMass) && CraftSurface.reflectivities.contains(reflectivity) }
}

/// The small forces beside plain gravity. An engine starts with all of them off, so flights recorded by earlier versions stay as they were.
public struct Perturbations: Codable, Hashable, Sendable {
    /// Gravity of the bulge around each body's equator.
    public var oblateness: Bool
    /// Push of sunlight.
    public var sunlight: Bool
    public var ship: CraftSurface, probe: CraftSurface

    public init(oblateness: Bool = false, sunlight: Bool = false, ship: CraftSurface = Perturbations.meridian, probe: CraftSurface = CraftSurface(areaToMass: 0.02, reflectivity: 1.3)) {
        self.oblateness = oblateness; self.sunlight = sunlight; self.ship = ship; self.probe = probe
    }
    /// ISV Meridian with its radiators out.
    public static let meridian = CraftSurface(areaToMass: 0.01, reflectivity: 1.3)
    public static let none = Perturbations()
    /// What a new crew starts with: the planets have their true shape, and sunlight is a choice.
    public static let standard = Perturbations(oblateness: true)
    public var isActive: Bool { oblateness || sunlight }
    public var isValid: Bool { ship.isValid && probe.isValid }
}

/// The equatorial bulge of the bodies whose gravity has been measured, as the second zonal harmonic J2.
///
/// Sources, each with the reference radius of its own solution: Mercury MESSENGER, Venus Magellan, Earth EGM2008, Moon GRAIL, Mars GMM-3,
/// Jupiter Juno, Saturn Cassini Grand Finale, Uranus and Neptune Jacobson, Io to Callisto Galileo (Anderson and others), Titan and Enceladus Iess and others,
/// Dione Zannoni and others, Rhea Tortora and others, Ceres and Vesta Dawn. Bodies without a published value are treated as round.
public enum Oblateness {
    public struct Figure: Sendable {
        public var j2: Double
        /// Equatorial radius that the value belongs to, in km.
        public var radius: Double
        /// 1.5 J2 mu R², in km⁵/s².
        let strength: Double
        /// Spin axis in ecliptic axes.
        let pole: Vec3
        let bodyRadius: Double
    }
    private static let published: [BodyID: (j2: Double, radius: Double)] = [
        .sol: (2.2e-7, 695_700), .mercury: (5.0323e-5, 2440), .venus: (4.4044e-6, 6051), .earth: (1.082_626_68e-3, 6378.1363), .moon: (2.0330e-4, 1738), .mars: (1.955_45e-3, 3396),
        .jupiter: (1.469_657e-2, 71_492), .saturn: (1.629_057e-2, 60_330), .uranus: (3.5107e-3, 25_559), .neptune: (3.408_43e-3, 25_225),
        .io: (1.8459e-3, 1821.5), .europa: (4.355e-4, 1565), .ganymede: (1.2753e-4, 2631.2), .callisto: (3.27e-5, 2410.3),
        .titan: (3.3599e-5, 2575), .enceladus: (5.4352e-3, 252.1), .dione: (1.496e-3, 561.4), .rhea: (9.46e-4, 764.3),
        .ceres: (2.6499e-2, 470), .vesta: (7.1061e-2, 265)
    ]
    /// In the order of the catalog.
    static let table: [Figure?] = Catalog.bodies.map { b in
        published[b.id].map { Figure(j2: $0.j2, radius: $0.radius, strength: 1.5 * $0.j2 * b.mu * $0.radius * $0.radius, pole: b.pole, bodyRadius: b.radius) }
    }
    /// Nil when nobody has measured it.
    public static func of(_ id: BodyID) -> Figure? { table[Catalog.position(of: id)] }

    /// Pull of the bulge at a point beside a body, in km/s² and ecliptic axes. The pull of the round body is not part of it.
    public static func acceleration(at local: Vec3, around id: BodyID) -> Vec3 { of(id).map { pull($0, at: local) } ?? .zero }
    @inline(__always) static func pull(_ f: Figure, at local: Vec3) -> Vec3 {
        let r = local.length, out = local / max(r, 1e-9), far = max(r, f.bodyRadius * 0.5), s = out.dot(f.pole)
        return (out * (5 * s * s - 1) - f.pole * (2 * s)) * (f.strength / (far * far * far * far))
    }
    /// Potential energy of the bulge for each kilogram, in km²/s².
    static func potential(_ f: Figure, at local: Vec3) -> Double {
        let r = local.length, s = local.dot(f.pole) / r
        return f.strength / (3 * r * r * r) * (3 * s * s - 1)
    }
}

/// Pressure of sunlight.
public enum SunPressure {
    /// N/m² at one astronomical unit on a black surface, and the sunlight there in W/m².
    public static let atEarth = 4.56e-6, fluxAtEarth = 1361.0
    /// Sunlight in W/m² at a distance from the Sun's centre in km.
    public static func flux(_ distance: Double) -> Double { let x = Astro.au / max(distance, Catalog.body(.sol).radius); return fluxAtEarth * x * x }
    /// Push in km/s², straight away from the Sun, for a craft in full sunlight at a heliocentric point.
    public static func acceleration(at point: Vec3, on craft: CraftSurface) -> Vec3 {
        let d = max(point.length, Catalog.body(.sol).radius), x = Astro.au / d
        return point / d * (atEarth * craft.reflectivity * craft.areaToMass / 1000 * x * x)
    }
}

/// The small forces on one craft, ready for the inner loop of a flight.
struct ForceField: Sendable {
    let oblateness: Bool
    /// Push of full sunlight at one astronomical unit in km/s². Zero when it is switched off.
    let push: Double

    init?(_ p: Perturbations, _ craft: CraftSurface) {
        guard p.isActive else { return nil }
        oblateness = p.oblateness
        push = p.sunlight ? SunPressure.atEarth * craft.reflectivity * craft.areaToMass / 1000 : 0
    }
    private init(oblateness: Bool, push: Double) { self.oblateness = oblateness; self.push = push }
    /// The same field in the dark.
    var withoutSunlight: ForceField? { oblateness ? ForceField(oblateness: true, push: 0) : nil }

    /// Everything beside plain gravity at a point near the reference body, in axes that fall with that body.
    func acceleration(at local: Vec3, bodies: [StateVector], reference: Int, without skip: Int? = nil) -> Vec3 {
        var a = Vec3.zero
        if oblateness { a += bulges(at: local, bodies: bodies, reference: reference, without: skip) }
        if push > 0 { a += light(at: bodies[reference].position + local, bodies: bodies) }
        return a
    }
    func bulges(at local: Vec3, bodies: [StateVector], reference: Int, without skip: Int? = nil) -> Vec3 {
        var a = Vec3.zero
        if reference != skip, let f = Oblateness.table[reference] { a = Oblateness.pull(f, at: local) }
        // Beside a moon the bulge of its planet acts as a tide.
        let host = Catalog.hosts[reference]
        if host > 0, host != skip, let f = Oblateness.table[host] {
            let origin = bodies[reference].position - bodies[host].position
            a += Oblateness.pull(f, at: origin + local) - Oblateness.pull(f, at: origin)
        }
        return a
    }
    func light(at point: Vec3, bodies: [StateVector]) -> Vec3 {
        let d = max(point.length, Catalog.pulls[0].radius), x = Astro.au / d, share = Eclipse.sunlight(at: point, states: bodies).view.share
        return share > 0 ? point / d * (push * x * x * share) : .zero
    }
    /// True when the forces are worth a step of their own beside the pull of the reference body.
    func matters(at local: Vec3, bodies: [StateVector], reference: Int) -> Bool {
        let r = local.length, own = Catalog.pulls[reference].mu / (r * r), sun = max((bodies[reference].position + local).length, 1), x = Astro.au / sun
        let bulge = oblateness ? (Oblateness.table[reference].map { 2 * $0.strength / (r * r * r * r) } ?? 0) + (Catalog.hosts[reference] > 0 ? bulges(at: local, bodies: bodies, reference: reference).length : 0) : 0
        return bulge + push * x * x > 1e-9 * own
    }
}
