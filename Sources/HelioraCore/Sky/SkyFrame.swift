import Foundation
import simd

/// Turns the coordinates of star catalogues into the directions of this simulator: x to the equinox of J2000, z to the pole of the ecliptic.
public enum SkyFrame {
    /// Tilt of the Earth's equator to the ecliptic at J2000, in degrees.
    public static let obliquity = 23.439_291_1
    private static let ce = cos(obliquity.radians), se = sin(obliquity.radians)

    private static func ball(_ a: Double, _ b: Double) -> Vec3 { let x = a.radians, y = b.radians; return Vec3(cos(y) * cos(x), cos(y) * sin(x), sin(y)) }
    private static func angles(_ d: Vec3) -> (Double, Double) { let a = atan2(d.y, d.x).degrees; return (a < 0 ? a + 360 : a, asin((d.z / max(d.length, 1e-300)).clamped(-1, 1)).degrees) }

    /// From right ascension and declination in degrees.
    public static func direction(ra: Double, dec: Double) -> Vec3 { let q = ball(ra, dec); return Vec3(q.x, q.y * ce + q.z * se, q.z * ce - q.y * se) }
    /// From ecliptic longitude and latitude in degrees.
    public static func direction(longitude: Double, latitude: Double) -> Vec3 { ball(longitude, latitude) }
    public static func equatorial(_ d: Vec3) -> (ra: Double, dec: Double) { let a = angles(Vec3(d.x, d.y * ce - d.z * se, d.y * se + d.z * ce)); return (a.0, a.1) }
    public static func ecliptic(_ d: Vec3) -> (longitude: Double, latitude: Double) { let a = angles(d); return (a.0, a.1) }
    public static let celestialPole = direction(ra: 0, dec: 90)

    // The galactic system: its north pole, and the galactic longitude of the celestial pole.
    public static let galacticPole = direction(ra: 192.859_48, dec: 27.128_25)
    private static let axes: (x: Vec3, y: Vec3) = {
        let u = (celestialPole - galacticPole * celestialPole.dot(galacticPole)).normalizedOrZero, v = galacticPole.cross(u), l = 122.931_92.radians
        return (u * cos(l) - v * sin(l), u * sin(l) + v * cos(l))
    }()
    /// Directions of galactic longitude 0 and 90 degrees. The first is the middle of the Milky Way.
    public static var galacticCentre: Vec3 { axes.x }
    public static var galacticEast: Vec3 { axes.y }
    public static func direction(galacticLongitude l: Double, latitude b: Double) -> Vec3 { let q = ball(l, b); return axes.x * q.x + axes.y * q.y + galacticPole * q.z }
    public static func galactic(_ d: Vec3) -> (longitude: Double, latitude: Double) { let a = angles(Vec3(d.dot(axes.x), d.dot(axes.y), d.dot(galacticPole))); return (a.0, a.1) }

    /// Angle between two directions in degrees. It stays exact when they nearly agree.
    public static func separation(_ a: Vec3, _ b: Vec3) -> Double { atan2(a.cross(b).length, a.dot(b)).degrees }

    /// 5h 34.5m and +22° 01′.
    public static func text(ra: Double) -> String { let m = ((ra < 0 ? ra + 360 : ra) * 4 * 10).rounded() / 10, h = Int(m / 60) % 24; return String(format: "%dh %04.1fm", h, m - Double(Int(m / 60)) * 60) }
    public static func text(dec: Double) -> String { let m = Int((abs(dec) * 60).rounded()); return String(format: "%@%d° %02d′", dec < 0 ? "−" : "+", m / 60, m % 60) }
}

/// What is drawn over the starry sky. All of it starts switched off.
public struct SkyOverlays: Codable, Hashable, Sendable {
    /// Stick figures and names of the 88 constellations.
    public var constellations = false
    /// Right ascension and declination.
    public var equatorial = false
    /// Ecliptic longitude and latitude.
    public var ecliptic = false
    /// Names of bright stars and deep-sky objects.
    public var names = false
    public init(constellations: Bool = false, equatorial: Bool = false, ecliptic: Bool = false, names: Bool = false) { self.constellations = constellations; self.equatorial = equatorial; self.ecliptic = ecliptic; self.names = names }
    private enum CodingKeys: String, CodingKey { case constellations, equatorial, ecliptic, names }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read(_ k: CodingKeys) throws -> Bool { try c.decodeIfPresent(Bool.self, forKey: k) ?? false }
        constellations = try read(.constellations); equatorial = try read(.equatorial); ecliptic = try read(.ecliptic); names = try read(.names)
    }
    public static let all = SkyOverlays(constellations: true, equatorial: true, ecliptic: true, names: true), none = SkyOverlays()
    public var isEmpty: Bool { self == .none }
}
