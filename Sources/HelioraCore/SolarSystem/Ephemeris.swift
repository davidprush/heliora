import Foundation
import simd

/// Where every body is at one moment, in the heliocentric ecliptic frame.
public struct EphemerisSnapshot: Sendable {
    public let time: SimulationTime
    /// Same order as Catalog.bodies.
    public let states: [StateVector]
    public subscript(_ id: BodyID) -> StateVector { states[Catalog.position(of: id)] }

    public init(time: SimulationTime) {
        self.time = time
        var all = [StateVector](repeating: StateVector(), count: Catalog.bodies.count)
        for i in Catalog.hosts.indices {
            let local = Ephemeris.tracks[i]?.state(at: time) ?? Ephemeris.localState(of: Catalog.bodies[i], at: time)
            // Parents come before their moons in the catalog.
            let host = Catalog.hosts[i]
            all[i] = host >= 0 ? all[host] + local : local
        }
        states = all
    }

    private init(time: SimulationTime, states: [StateVector]) { self.time = time; self.states = states }
    /// The sky a little later, with every body carried on in a straight line.
    func drifted(to t: SimulationTime) -> EphemerisSnapshot { EphemerisSnapshot(time: t, states: advanced(by: t - time)) }

    /// Straight-line motion, for the short substeps inside one frame.
    public func advanced(by dt: Double) -> [StateVector] {
        states.map { StateVector(position: $0.position + $0.velocity * dt, velocity: $0.velocity) }
    }

    /// The body whose sphere of influence contains the point: the smallest sphere wins.
    public func dominantBody(at point: Vec3) -> BodyID {
        var best = BodyID.sol, bestRadius = Double.infinity
        // The Sun has no parent. Everything goes to it that no other body holds.
        for i in Catalog.hosts.indices where Catalog.hosts[i] >= 0 {
            let soi = Ephemeris.sphereOfInfluence[i]
            if soi < bestRadius, (states[i].position - point).lengthSquared < soi * soi { best = Catalog.bodies[i].id; bestRadius = soi }
        }
        return best
    }
}

public enum Ephemeris {
    /// Laplace sphere of influence for each catalog entry. Very small moons, whose true sphere is below or just above
    /// their surface, get five radii and at least 60 km so that a ship can hold station beside them.
    public static let sphereOfInfluence: [Double] = Catalog.bodies.map { body in
        guard let parent = body.parent else { return .infinity }
        // A comet's sphere shrinks as it nears the Sun. The smallest one is used all the way round.
        let distance = body.kind == .comet ? body.semiMajorAxis * (1 - body.eccentricity) : body.semiMajorAxis
        return max(distance * pow(body.mu / Catalog.body(parent).mu, 0.4), max(body.radius * 5, 60))
    }

    public static func state(of id: BodyID, at time: SimulationTime) -> StateVector {
        let body = Catalog.body(id), local = localState(of: body, at: time)
        return body.parent.map { state(of: $0, at: time) + local } ?? local
    }

    /// An orbit that never changes shape, with everything about it that does not depend on the date worked out once.
    /// The sums are those of `localState`, in the same order, so both give the same bits.
    struct Track: Sendable {
        let a, e, root, mean, rate, period, epoch: Double
        let p, q: Vec3
        let frame: simd_double3x3?

        init?(_ body: Body) {
            let node, arg, i: Double
            switch body.orbit {
            case .fixed, .planet: return nil
            case .moon(let m):
                (a, e, period, epoch, mean) = (m.a, m.e, m.period, 0, m.meanAnomaly.radians)
                (i, node, arg) = (m.inclination.radians, m.node.radians, m.periapsis.radians)
                frame = m.eclipticFrame ? nil : Catalog.body(body.parent!).equatorFrame
            case .small(let s):
                (a, e, period, epoch, mean) = (s.a * Astro.au, s.e, s.period, SimulationTime(julianDate: s.epoch).seconds, s.meanAnomaly.radians)
                (i, node, arg) = (s.inclination.radians, s.node.radians, s.periapsis.radians)
                frame = nil
            }
            rate = 2 * .pi / (period * Astro.day); root = sqrt(1 - e * e)
            (p, q) = OrbitalElements(semiMajorAxis: a, eccentricity: e, inclination: i, ascendingNode: node, argumentOfPeriapsis: arg, trueAnomaly: 0, mu: 1).basis
        }

        func state(at time: SimulationTime) -> StateVector {
            let turns = ((time.seconds - epoch) / Astro.day / period).truncatingRemainder(dividingBy: 1)
            let E = Kepler.eccentricAnomaly(mean: mean + 2 * .pi * turns, eccentricity: e), c = cos(E), s = sin(E), speed = rate * a / (1 - e * c)
            let at = a * (c - e) * p + a * root * s * q, v = speed * (-s * p + root * c * q)
            return frame.map { StateVector(position: $0 * at, velocity: $0 * v) } ?? StateVector(position: at, velocity: v)
        }
    }
    static let tracks: [Track?] = Catalog.bodies.map(Track.init)

    /// State relative to the parent body, in ecliptic axes.
    public static func localState(of body: Body, at time: SimulationTime) -> StateVector {
        switch body.orbit {
        case .fixed:
            return StateVector()
        case .planet(let p):
            let T = time.centuries, a = (p.a + p.aDot * T) * Astro.au, e = p.e + p.eDot * T
            let peri = p.peri + p.periDot * T, node = p.node + p.nodeDot * T
            let mean = p.L + p.LDot * T - peri + p.b * T * T + p.c * cos((p.f * T).radians) + p.s * sin((p.f * T).radians)
            let rate = (p.LDot - p.periDot).radians / (Astro.julianCentury * Astro.day)
            return place(a: a, e: e, i: (p.i + p.iDot * T).radians, node: node.radians, arg: (peri - node).radians, mean: mean.radians, rate: rate)
        case .moon(let m):
            let turns = (time.seconds / Astro.day / m.period).truncatingRemainder(dividingBy: 1)
            let s = place(a: m.a, e: m.e, i: m.inclination.radians, node: m.node.radians, arg: m.periapsis.radians, mean: m.meanAnomaly.radians + 2 * .pi * turns,
                          rate: 2 * .pi / (m.period * Astro.day))
            if m.eclipticFrame { return s }
            let frame = Catalog.body(body.parent!).equatorFrame
            return StateVector(position: frame * s.position, velocity: frame * s.velocity)
        case .small(let s):
            let turns = ((time.seconds - SimulationTime(julianDate: s.epoch).seconds) / Astro.day / s.period).truncatingRemainder(dividingBy: 1)
            return place(a: s.a * Astro.au, e: s.e, i: s.inclination.radians, node: s.node.radians, arg: s.periapsis.radians, mean: s.meanAnomaly.radians + 2 * .pi * turns,
                         rate: 2 * .pi / (s.period * Astro.day))
        }
    }

    private static func place(a: Double, e: Double, i: Double, node: Double, arg: Double, mean: Double, rate: Double) -> StateVector {
        let E = Kepler.eccentricAnomaly(mean: mean, eccentricity: e), root = sqrt(1 - e * e)
        let shape = OrbitalElements(semiMajorAxis: a, eccentricity: e, inclination: i, ascendingNode: node, argumentOfPeriapsis: arg, trueAnomaly: 0, mu: 1)
        let (p, q) = shape.basis, speed = rate * a / (1 - e * cos(E))
        return StateVector(position: a * (cos(E) - e) * p + a * root * sin(E) * q, velocity: speed * (-sin(E) * p + root * cos(E) * q))
    }

    /// Orbit outline relative to the parent, starting and ending at the body, with more points near it.
    public static func orbitPath(of body: Body, at time: SimulationTime, segments: Int) -> [Vec3] {
        guard let parent = body.parent else { return [] }
        let s = localState(of: body, at: time)
        // The rate comes from the published period, so use the matching mu to keep the ellipse closed.
        let n = 2 * .pi / (body.periodDays * Astro.day), a = body.semiMajorAxis
        _ = parent
        let el = OrbitalElements(state: s, mu: n * n * a * a * a)
        if el.eccentricity > 0.5 {
            // Long ellipses are drawn by eccentric anomaly, which spaces the points evenly at both ends.
            let e = el.eccentricity, here = 2 * atan2(sqrt(1 - e) * sin(el.trueAnomaly / 2), sqrt(1 + e) * cos(el.trueAnomaly / 2)), (p, q) = el.basis
            return (0...segments).map { k in
                let E = here + .pi * (Double(k) / Double(segments) * 2 - 1)
                return a * (cos(E) - e) * p + a * sqrt(1 - e * e) * sin(E) * q
            }
        }
        return (0...segments).map { k in
            let u = Double(k) / Double(segments) * 2 - 1
            return el.position(atTrueAnomaly: el.trueAnomaly + .pi * u * (0.25 + 0.75 * u * u))
        }
    }
}
