import Foundation
import simd

/// Every classical element of an orbit, with the energy, the angular momentum and the vector that points at the lowest point.
public struct OrbitReport: Hashable, Sendable {
    public var body: BodyID
    public var elements: OrbitalElements
    /// Height of the lowest and highest points over the mean radius in km. The highest is infinite on an open orbit.
    public var periapsisAltitude, apoapsisAltitude: Double
    /// km²/s² for each kilogram.
    public var energy: Double
    /// km²/s, ecliptic axes.
    public var momentum: Vec3
    /// Points to the periapsis, as long as the eccentricity.
    public var eccentricity: Vec3
    /// Tilt against the body's own equator, in radians.
    public var equatorialInclination: Double
    public var radius, speed: Double
    /// Angle of the path over the local horizon in radians.
    public var flightPathAngle: Double

    public init(local s: StateVector, around id: BodyID) {
        let b = Catalog.body(id), r = s.position.length
        body = id
        elements = OrbitalElements(state: s, mu: b.mu)
        periapsisAltitude = elements.periapsis - b.radius
        apoapsisAltitude = elements.isBound ? elements.apoapsis - b.radius : .infinity
        energy = s.velocity.lengthSquared / 2 - b.mu / r
        momentum = s.position.cross(s.velocity)
        eccentricity = s.velocity.cross(momentum) / b.mu - s.position / r
        equatorialInclination = acos((momentum.normalizedOrZero.dot(b.pole)).clamped(-1, 1))
        radius = r; speed = s.velocity.length
        flightPathAngle = asin((s.position.normalizedOrZero.dot(s.velocity.normalizedOrZero)).clamped(-1, 1))
    }
    /// True anomaly, or the angle from the node on a round orbit, in degrees.
    public var anomaly: Double { elements.trueAnomaly.degrees }
}

/// Where a craft passes overhead.
public enum GroundTrack {
    public struct Point: Hashable, Sendable {
        public var time: SimulationTime
        /// Degrees north and east.
        public var latitude, longitude: Double
        /// Kilometres over the mean radius.
        public var altitude: Double
        public var direction: Vec3 { Landmark.direction(latitude: latitude, longitude: longitude) }
    }
    public static func point(_ local: Vec3, over body: Body, at t: SimulationTime) -> Point {
        let d = body.orientation(at: t).inverse.act(local).normalizedOrZero, p = Landmark.latitudeLongitude(d)
        return Point(time: t, latitude: p.latitude, longitude: p.longitude, altitude: local.length - body.radius)
    }
    /// The track over a number of turns, from a share of a turn before now, with the slow turn of the orbit when the bulge counts. An open orbit is followed for a day on each side at most.
    public static func trace(_ s: StateVector, around id: BodyID, at now: SimulationTime, turns: Double = 3, before: Double = 0.25, samplesPerTurn: Int = 180, oblate: Bool = false) -> [Point] {
        let body = Catalog.body(id), el = OrbitalElements(state: s, mu: body.mu)
        let turn = el.isBound ? el.period : min(Astro.day, 20 * sqrt(pow(s.position.length, 3) / body.mu)), n = max(2, Int((turns + before) * Double(samplesPerTurn)))
        let drift = oblate ? OrbitDrift(s, around: id)?.path(from: s) : nil
        return (0...n).map { k in
            let dt = turn * (Double(k) / Double(n) * (turns + before) - before)
            return point((drift?(dt) ?? Kepler.propagate(s, mu: body.mu, seconds: dt)).position, over: body, at: now + dt)
        }
    }
    /// Splits a track where it crosses the edge of the map.
    public static func strips(_ track: [Point]) -> [[Point]] {
        var out: [[Point]] = [], run: [Point] = []
        for p in track { if let l = run.last, abs(l.longitude - p.longitude) > 180 { out.append(run); run = [] }; run.append(p) }
        if !run.isEmpty { out.append(run) }
        return out
    }
}
