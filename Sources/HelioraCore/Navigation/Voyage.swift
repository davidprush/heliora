import Foundation
import simd

public enum VoyagePhase: String, Codable, Sendable {
    case waiting, departure, cruise, approach, flyby, capture
    public var title: String {
        switch self {
        case .waiting: "Waiting for the burn"
        case .departure: "Departure burn"
        case .cruise: "Coasting"
        case .approach: "Approach"
        case .flyby: "Burn at closest pass"
        case .capture: "Capture burn"
        }
    }
}

/// A trip in progress. The flight computer steers it, burns, and corrects the course on the way.
public struct Voyage: Codable, Hashable, Sendable {
    /// What a pass of a planet really did.
    public struct Pass: Codable, Hashable, Sendable {
        public var body: BodyID
        /// Closest distance from the centre in km, and when.
        public var closest: Double
        public var time: SimulationTime
        /// Velocity against the planet far away, before and after, and around the Sun when the ship crossed its sphere.
        public var incoming, outgoing, sunBefore, sunAfter: Vec3
        public var burn: Double
        public var turn: Double { acos((incoming.normalizedOrZero.dot(outgoing.normalizedOrZero)).clamped(-1, 1)) }
    }
    public var plan: VoyagePlan
    public var phase = VoyagePhase.waiting
    public var leg = 0
    /// When the flight computer next has something to do.
    public var nextEvent: SimulationTime
    /// Set once the ignition time is worked out.
    public var isReady = false
    /// Corrections still to come on this leg.
    public var corrections: [SimulationTime] = []
    /// A small correction that remains to be burned, in km/s.
    public var correction: Vec3?
    /// Velocity against the planet that the present burn aims at, far away.
    public var wanted = Vec3.zero
    /// km/s used so far: all burns, and corrections alone.
    public var spent = 0.0, trimmed = 0.0
    /// Speed the departure burn took, and the velocity it gave far from the planet.
    public var departureBurn = 0.0, departureExcess = Vec3.zero
    public var passes: [Pass] = []
    public var started: SimulationTime
    public var approachStep = 0

    public init(plan: VoyagePlan, at now: SimulationTime) { self.plan = plan; started = now; nextEvent = now }
    public var from: BodyID { plan.bodies[leg] }
    public var to: BodyID { plan.bodies[leg + 1] }
    public var isLastLeg: Bool { leg == plan.bodies.count - 2 }
    public var isBurning: Bool { phase == .departure || phase == .flyby || phase == .capture || correction != nil }
    /// Fixes stated for people.
    public var nextTitle: String {
        if correction != nil { return "Course correction" }
        switch phase {
        case .waiting: return isReady ? "Departure burn" : "Burn planning"
        case .departure: return "Departure burn"
        case .cruise:
            if plan.kind == .rendezvous { return corrections.isEmpty ? "Braking" : "Course correction" }
            return corrections.isEmpty ? "Arrival at \(to.name)" : "Course correction"
        case .approach: return approachStep >= 3 ? (isLastLeg ? "Capture burn" : "Closest pass") : "Course correction"
        case .flyby: return "Closest pass"
        case .capture: return "Capture burn"
        }
    }
}

/// How a finished trip went.
public struct VoyageReport: Hashable, Sendable {
    public var voyage: Voyage
    public var arrival: SimulationTime
    /// Lowest and highest points of the orbit it ended in, from the centre.
    public var periapsis, apoapsis: Double
}

/// Corrections by forecast: fly on in the full field, see where the ship ends, and change the velocity to close the gap.
public enum CourseCorrection {
    /// The change of velocity that brings the ship to an offset from the target at a date. The target's own pull is left out, so the offset is that of the straight way in.
    public static func solve(_ start: FreeBody, at now: SimulationTime, arrival: SimulationTime, target: BodyID, offset: Vec3, rounds: Int = 5, limit: Double = 5) -> (change: Vec3, miss: Double)? {
        solve(start, at: now, arrival: arrival, target: target, offset: offset, rounds: rounds, limit: limit, field: nil)
    }
    static func solve(_ start: FreeBody, at now: SimulationTime, arrival: SimulationTime, target: BodyID, offset: Vec3, rounds: Int = 5, limit: Double = 5, field: ForceField?) -> (change: Vec3, miss: Double)? {
        let dt = arrival - now, mu = Catalog.body(start.reference).mu
        guard dt > 60 else { return nil }
        var change = Vec3.zero, miss = Double.infinity, best = (change: Vec3.zero, miss: Double.infinity)
        for _ in 0..<rounds {
            var s = start
            s.local.velocity += change
            let gap = gap(s, at: now, arrival: arrival, target: target, offset: offset, field: field)
            miss = gap.length
            if miss < best.miss { best = (change, miss) }
            if miss < 1 { break }
            guard var step = answer(gap, from: s.local, mu: mu, seconds: dt) else { return nil }
            if step.length > limit { step *= limit / step.length }
            change += step
        }
        guard best.miss.isFinite, best.change.length < limit else { return nil }
        return best
    }

    /// How far off the straight way in is from where it should be. A path that reaches the target's sphere is judged by the way it comes in,
    /// so the pull on the last stretch counts as help and is not fought. Any other path is judged by its distance at the arrival date.
    static func gap(_ s: FreeBody, at now: SimulationTime, arrival: SimulationTime, target: BodyID, offset: Vec3, field: ForceField? = nil) -> Vec3 {
        var entry: (time: SimulationTime, local: StateVector)?
        _ = NBody.fly(s, from: now, to: arrival, field: field) { t, b, _ in
            guard b.reference == target else { return true }
            entry = (t, b.local)
            return false
        }
        let mu = Catalog.body(target).mu
        if let entry {
            let into = OrbitReport.excess(entry.local, mu: mu, outbound: false), v = into.length
            if v > 0.05 {
                let s = into / v, b = s.cross(entry.local.position.cross(entry.local.velocity)) / v
                let pass = entry.time + OrbitalElements(state: entry.local, mu: mu).timeToPeriapsis
                return offset - b + into * (pass - arrival)
            }
        }
        let end = NBody.fly(s, from: now, to: arrival, without: target, field: field), sky = EphemerisSnapshot(time: arrival)
        return sky[target].position + offset - end.state(in: sky).position
    }

    /// How the end of a coast moves with the velocity at its start, turned around: the change that closes a gap.
    private static func answer(_ gap: Vec3, from s: StateVector, mu: Double, seconds dt: Double) -> Vec3? {
        func reach(_ dv: Vec3) -> Vec3 { Kepler.propagate(StateVector(position: s.position, velocity: s.velocity + dv), mu: mu, seconds: dt).position }
        let e = max(1e-6, min(1e-4, 100 / dt)), c = [Vec3(1, 0, 0), Vec3(0, 1, 0), Vec3(0, 0, 1)].map { (reach($0 * e) - reach($0 * -e)) / (2 * e) }, J = simd_double3x3(columns: (c[0], c[1], c[2]))
        // Damped, so a half turn around the Sun does not ask for an endless push out of the plane.
        let damping = 0.03 * dt, M = J * J.transpose + simd_double3x3(diagonal: Vec3(repeating: damping * damping)), step = J.transpose * (M.inverse * gap)
        return step.x.isFinite && step.y.isFinite && step.z.isFinite ? step : nil
    }

    /// Adjusts the velocity to leave a planet with, so the long pull of that planet and its neighbours is part of the burn and not left to corrections.
    public static func refine(_ wanted: Vec3, leaving body: BodyID, from point: Vec3, at t: SimulationTime, arrival: SimulationTime, target: BodyID, offset: Vec3) -> Vec3 {
        refine(wanted, leaving: body, from: point, at: t, arrival: arrival, target: target, offset: offset, field: nil)
    }
    static func refine(_ wanted: Vec3, leaving body: BodyID, from point: Vec3, at t: SimulationTime, arrival: SimulationTime, target: BodyID, offset: Vec3, field: ForceField?) -> Vec3 {
        let mu = Catalog.body(body).mu, dt = arrival - t
        guard dt > Astro.day, Catalog.body(body).parent == .sol else { return wanted }
        let home = Ephemeris.state(of: body, at: t)
        var w = wanted, best = (excess: wanted, miss: Double.infinity)
        for _ in 0..<6 {
            let start = FreeBody(local: StateVector(position: point, velocity: Kepler.escapeVelocity(at: point, excess: w, mu: mu)), reference: body)
            let gap = gap(start, at: t, arrival: arrival, target: target, offset: offset, field: field)
            if gap.length < best.miss { best = (w, gap.length) }
            guard gap.length > 2000, let step = answer(gap, from: StateVector(position: home.position, velocity: home.velocity + w), mu: Astro.sunMu, seconds: dt) else { break }
            w += step.length > 0.4 ? step * (0.4 / step.length) : step
        }
        return (best.excess - wanted).length < 1.5 ? best.excess : wanted
    }

    /// Offset from a planet that leads to a closest pass at a distance, on the side that a direction points to.
    public static func offset(speed: Double, incoming: Vec3, side: Vec3, periapsis: Double, mu: Double) -> Vec3 {
        let s = incoming.normalizedOrZero, across = (side - s * side.dot(s)).normalizedOrZero
        return (across.length < 0.5 ? s.anyPerpendicular : across) * (periapsis * sqrt(1 + 2 * mu / (periapsis * speed * speed)))
    }
}
