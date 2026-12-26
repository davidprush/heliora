import Foundation
import simd

public enum BodyID: String, CaseIterable, Codable, Sendable, Identifiable {
    case sol, mercury, venus, earth, mars, jupiter, saturn, uranus, neptune, pluto
    case moon, phobos, deimos, io, europa, ganymede, callisto
    case mimas, enceladus, tethys, dione, rhea, titan, iapetus
    case miranda, ariel, umbriel, titania, oberon, triton, charon
    // Added after 1.0.0. New bodies go at the end, because crew commands count positions in this list.
    case ceres, vesta, halley, encke, churyumov
    public var id: String { rawValue }
    /// Place in `allCases`.
    public var ordinal: Int { Int(unsafeBitCast(self, to: UInt8.self)) }
    /// Hashes the place and not the name. Bodies are looked up many times in every frame.
    public func hash(into h: inout Hasher) { h.combine(unsafeBitCast(self, to: UInt8.self)) }
    public var name: String {
        switch self {
        case .halley: "1P/Halley"
        case .encke: "2P/Encke"
        case .churyumov: "67P/C–G"
        default: rawValue.capitalized
        }
    }
    public var fullName: String { self == .churyumov ? "67P/Churyumov–Gerasimenko" : name }

    public static let planets: [BodyID] = [.mercury, .venus, .earth, .mars, .jupiter, .saturn, .uranus, .neptune]
    public static let moons: [BodyID] = Array(allCases[10..<31])
    public static let dwarfs: [BodyID] = [.pluto, .ceres, .vesta]
    public static let comets: [BodyID] = [.halley, .encke, .churyumov]
    /// Everything that circles the Sun itself.
    public static let heliocentric: [BodyID] = planets + dwarfs + comets
}

/// Mean elements in the heliocentric ecliptic frame and their change per Julian century (AU and degrees).
public struct PlanetaryElements: Sendable {
    var a, aDot, e, eDot, i, iDot, L, LDot, peri, periDot, node, nodeDot: Double
    var b = 0.0, c = 0.0, s = 0.0, f = 0.0
}

/// Mean elements of a moon in the equator frame of its planet, or in the ecliptic frame for the Moon and Iapetus.
public struct MoonElements: Sendable {
    var a, e, inclination, node, periapsis, meanAnomaly, period: Double
    var eclipticFrame = false
}

/// A fixed two-body orbit of the Sun for a small body: AU and degrees, with the mean anomaly at a Julian date.
public struct SmallBodyElements: Sendable {
    var a, e, inclination, node, periapsis, meanAnomaly, epoch: Double
    /// One revolution in days, by Kepler's third law.
    var period: Double { let r = a * Astro.au; return 2 * .pi * (r * r * r / Astro.sunMu).squareRoot() / Astro.day }
}

public enum BodyClass: String, Sendable, CaseIterable {
    case star, planet, dwarfPlanet, asteroid, moon, comet
    public var title: String {
        switch self {
        case .star: "Star"
        case .planet: "Planet"
        case .dwarfPlanet: "Dwarf planet"
        case .asteroid: "Asteroid"
        case .moon: "Moon"
        case .comet: "Periodic comet"
        }
    }
}

public enum OrbitModel: Sendable {
    case fixed
    case planet(PlanetaryElements)
    case moon(MoonElements)
    case small(SmallBodyElements)
}

public struct RingSystem: Sendable {
    public enum Kind: Int, Sendable { case dense = 0, threads, dust }
    /// Radii in units of the planet's mean radius.
    public var inner, outer, opacity: Double
    public var kind = Kind.dense
}

public struct Body: Sendable, Identifiable {
    public let id: BodyID
    public let parent: BodyID?
    /// Mean radius in km.
    public let radius: Double
    /// Gravitational parameter in km³/s².
    public let mu: Double
    /// North pole of rotation as J2000 right ascension and declination, in degrees.
    let poleRA, poleDec: Double
    /// One turn on its axis in seconds.
    public var dayLength: Double { spin == 0 ? 0 : abs(360 / spin) * Astro.day }
    /// Prime meridian angle at J2000 and its rate, in degrees and degrees per day.
    let meridian, spin: Double
    public let orbit: OrbitModel
    public let atmosphere: String
    public let temperature: Double
    public let ring: RingSystem?
    public let note: String

    public var name: String { id.name }
    public var kind: BodyClass {
        switch id {
        case .sol: .star
        case .pluto, .ceres: .dwarfPlanet
        case .vesta: .asteroid
        case .halley, .encke, .churyumov: .comet
        default: parent == .sol ? .planet : .moon
        }
    }
    /// The heading over a body's data, such as "Moon of Saturn".
    public var classTitle: String { kind == .moon ? "Moon of \(parent!.name)" : kind.title }
    public var surfaceGravity: Double { mu / (radius * radius) * 1000 }
    public var escapeVelocity: Double { sqrt(2 * mu / radius) }
    /// Length of one rotation in hours. Always positive; see isRetrograde.
    public var rotationHours: Double { abs(360 / spin) * 24 }
    public var hasAtmosphere: Bool { atmosphere != "None" }

    public var semiMajorAxis: Double {
        switch orbit {
        case .fixed: 0
        case .planet(let p): p.a * Astro.au
        case .moon(let m): m.a
        case .small(let s): s.a * Astro.au
        }
    }
    public var eccentricity: Double {
        switch orbit { case .fixed: 0; case .planet(let p): p.e; case .moon(let m): m.e; case .small(let s): s.e }
    }
    public var inclinationDegrees: Double {
        switch orbit { case .fixed: 0; case .planet(let p): abs(p.i); case .moon(let m): m.inclination; case .small(let s): s.inclination }
    }
    public var periodDays: Double {
        switch orbit {
        case .fixed: 0
        case .planet(let p): 360 / (p.LDot - p.periDot) * Astro.julianCentury
        case .moon(let m): m.period
        case .small(let s): s.period
        }
    }

    /// The pole as an ecliptic unit vector.
    public var pole: Vec3 {
        let ra = poleRA.radians, dec = poleDec.radians, tilt = 23.439_281.radians
        let q = Vec3(cos(dec) * cos(ra), cos(dec) * sin(ra), sin(dec))
        return Vec3(q.x, cos(tilt) * q.y + sin(tilt) * q.z, -sin(tilt) * q.y + cos(tilt) * q.z)
    }

    /// Axes of the equator frame: x at the ascending node of the equator, z at the pole.
    var equatorFrame: simd_double3x3 {
        let z = pole, eq = 23.439_281.radians
        // The IAU node is measured on the Earth's equator, whose own pole is tilted in the ecliptic frame.
        var x = Vec3(0, sin(eq), cos(eq)).cross(z)
        x = x.length < 1e-9 ? Vec3(1, 0, 0) : x.normalizedOrZero
        return simd_double3x3(columns: (x, z.cross(x), z))
    }

    /// Rotation from body-fixed axes to the ecliptic frame.
    public func orientation(at time: SimulationTime) -> simd_quatd {
        let turn = (meridian + (spin * time.seconds / Astro.day).truncatingRemainder(dividingBy: 360)).radians
        return (simd_quatd(equatorFrame) * simd_quatd(angle: turn, axis: Vec3(0, 0, 1))).normalized
    }
}
