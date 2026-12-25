import Foundation
import simd

/// An impulse in the orbit frame at a chosen time. The burn is centred on that time.
public struct ManeuverNode: Codable, Hashable, Sendable, Identifiable {
    public var id = UUID()
    public var time: SimulationTime
    public var prograde: Double
    public var normal: Double
    public var radial: Double
    public init(time: SimulationTime, prograde: Double = 0, normal: Double = 0, radial: Double = 0) {
        self.time = time; self.prograde = prograde; self.normal = normal; self.radial = radial
    }
    public var deltaV: Double { Vec3(prograde, normal, radial).length }

    public static func frame(_ s: StateVector) -> (prograde: Vec3, normal: Vec3, radial: Vec3) {
        let p = s.velocity.normalizedOrZero, n = s.position.cross(s.velocity).normalizedOrZero
        return (p, n, p.cross(n))
    }
    public func vector(in s: StateVector) -> Vec3 {
        let f = ManeuverNode.frame(s)
        return prograde * f.prograde + normal * f.normal + radial * f.radial
    }
}

public struct HohmannTransfer: Sendable {
    public var departureBurn, arrivalBurn, timeOfFlight, phaseAngle: Double
    public var total: Double { abs(departureBurn) + abs(arrivalBurn) }

    /// Two-impulse transfer between circular orbits in one plane.
    public init(from r1: Double, to r2: Double, mu: Double) {
        let a = (r1 + r2) / 2
        departureBurn = sqrt(mu * (2 / r1 - 1 / a)) - sqrt(mu / r1)
        arrivalBurn = sqrt(mu / r2) - sqrt(mu * (2 / r2 - 1 / a))
        timeOfFlight = .pi * sqrt(a * a * a / mu)
        phaseAngle = .pi - timeOfFlight * sqrt(mu / (r2 * r2 * r2))
    }
}

public enum TransferKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case torch, ballistic
    public var id: String { rawValue }
    public var title: String { self == .torch ? "Torch flip-and-burn" : "Ballistic (Lambert)" }
}

/// A complete trip between two bodies.
public struct TransferPlan: Sendable {
    public var kind: TransferKind
    public var origin: BodyID
    public var destination: BodyID
    public var departure: SimulationTime
    public var arrival: SimulationTime
    /// Leaving the parking orbit at the origin, and entering one at the destination, in km/s.
    public var departureDeltaV: Double
    public var arrivalDeltaV: Double
    /// Positions relative to the frame body, from departure to arrival.
    public var path: [Vec3]
    public var frame: BodyID
    /// Conic flown by a ballistic trip.
    public var elements: OrbitalElements?
    public var departureExcess: Double
    public var arrivalExcess: Double
    /// Index in the path where a torch ship turns around.
    public var flipIndex: Int?
    public var timeOfFlight: Double { arrival - departure }
    public var total: Double { departureDeltaV + arrivalDeltaV }
}

public enum TransferPlanner {
    /// Burn from a circular parking orbit to a given speed at infinity.
    public static func escapeBurn(excess: Double, mu: Double, radius: Double) -> Double { sqrt(excess * excess + 2 * mu / radius) - sqrt(mu / radius) }

    /// The body both ends orbit: the shared planet for a moon trip, otherwise the Sun.
    public static func commonFrame(_ a: BodyID, _ b: BodyID) -> BodyID {
        func chain(_ id: BodyID) -> [BodyID] { [id] + (Catalog.body(id).parent.map(chain) ?? []) }
        let other = chain(b)
        return chain(a).first { other.contains($0) } ?? .sol
    }

    static func parkingRadius(_ id: BodyID) -> Double { let b = Catalog.body(id); return b.radius + max(b.radius * 0.065, 20) }

    private static func relative(_ id: BodyID, to frame: BodyID, at t: SimulationTime) -> StateVector {
        // The frame body itself is left from, or reached at, a high orbit that leads the other end.
        Ephemeris.state(of: id, at: t) - Ephemeris.state(of: frame, at: t)
    }

    /// One ballistic trip with fixed dates.
    public static func ballistic(from a: BodyID, to b: BodyID, departure: SimulationTime, flight: Double, samples: Int = 0) -> TransferPlan? {
        let frame = commonFrame(a, b)
        guard a != b else { return nil }
        let mu = Catalog.body(frame).mu, arrival = departure + flight
        var s1 = relative(a, to: frame, at: departure), s2 = relative(b, to: frame, at: arrival)
        let r1 = parkingRadius(a), r2 = parkingRadius(b)
        // Trips to or from the frame body start on a circular orbit opposite the other end.
        func opposite(_ other: StateVector, radius: Double) -> StateVector {
            let out = -other.position.normalizedOrZero, n = other.position.cross(other.velocity).normalizedOrZero
            let tilted = (out + 0.05 * n.cross(out)).normalizedOrZero
            return StateVector(position: tilted * radius, velocity: n.cross(tilted) * sqrt(mu / radius))
        }
        if a == frame { s1 = opposite(s2, radius: r1) }
        if b == frame { s2 = opposite(s1, radius: r2) }
        let normal = (a == frame ? s2 : s1).position.cross((a == frame ? s2 : s1).velocity)
        guard let v = Kepler.lambert(from: s1.position, to: s2.position, seconds: flight, mu: mu, normal: normal) else { return nil }
        let out = (v.departure - s1.velocity).length, into = (v.arrival - s2.velocity).length
        let start = StateVector(position: s1.position, velocity: v.departure)
        let path = samples > 1 ? (0..<samples).map { Kepler.propagate(start, mu: mu, seconds: flight * Double($0) / Double(samples - 1)).position } : []
        return TransferPlan(kind: .ballistic, origin: a, destination: b, departure: departure, arrival: arrival,
                            departureDeltaV: a == frame ? out : escapeBurn(excess: out, mu: Catalog.body(a).mu, radius: r1),
                            arrivalDeltaV: b == frame ? into : escapeBurn(excess: into, mu: Catalog.body(b).mu, radius: r2),
                            path: path, frame: frame, elements: OrbitalElements(state: start, mu: mu), departureExcess: out, arrivalExcess: into, flipIndex: nil)
    }

    /// Cheapest ballistic trip that leaves within the next synodic period.
    public static func bestBallistic(from a: BodyID, to b: BodyID, after now: SimulationTime, samples: Int = 160) -> TransferPlan? {
        let frame = commonFrame(a, b)
        guard a != b else { return nil }
        func orbit(_ id: BodyID) -> (radius: Double, period: Double)? {
            var body = Catalog.body(id)
            guard id != frame else { return nil }
            while let p = body.parent, p != frame { body = Catalog.body(p) }
            return (body.semiMajorAxis, body.periodDays * Astro.day)
        }
        let oa = orbit(a), ob = orbit(b), mu = Catalog.body(frame).mu
        let hohmann = HohmannTransfer(from: oa?.radius ?? parkingRadius(a), to: ob?.radius ?? parkingRadius(b), mu: mu).timeOfFlight
        var window = (oa?.period ?? ob?.period ?? hohmann)
        if let p = oa?.period, let q = ob?.period { window = min(1 / max(abs(1 / p - 1 / q), 1e-12), 20 * min(p, q)) }
        var best: TransferPlan?
        func search(_ starts: ClosedRange<Double>, _ flights: ClosedRange<Double>, _ n: Int, _ m: Int) {
            for i in 0...n {
                for j in 0...m {
                    let t = starts.lowerBound + (starts.upperBound - starts.lowerBound) * Double(i) / Double(n)
                    let f = flights.lowerBound + (flights.upperBound - flights.lowerBound) * Double(j) / Double(m)
                    if t >= 0, f > 0, let p = ballistic(from: a, to: b, departure: now + t, flight: f), p.total < best?.total ?? .infinity { best = p }
                }
            }
        }
        search(0...window, 0.45 * hohmann...1.45 * hohmann, 72, 28)
        for scale in [1.0 / 60, 1.0 / 500] {
            guard let b0 = best else { return nil }
            let t = b0.departure - now, f = b0.timeOfFlight
            search(t - window * scale...t + window * scale, f - hohmann * scale * 2...f + hohmann * scale * 2, 12, 12)
        }
        return best.flatMap { ballistic(from: a, to: b, departure: $0.departure, flight: $0.timeOfFlight, samples: samples) }
    }

    /// Continuous-thrust trip. The path is the guidance law's own solution without gravity.
    public static func torch(from a: BodyID, to b: BodyID, departure: SimulationTime, ship: ShipSpecification, propellant: Double, samples: Int = 160) -> TransferPlan {
        let s = Ephemeris.state(of: a, at: departure)
        let t = TorchTransfer.plan(from: s.position, target: b, at: departure, ship: ship, propellant: propellant)
        let goal = t.goal(), T = t.arrival - departure, d = goal.position - s.position
        let start = 6 / (T * T) * (d - s.velocity * T) - 2 / T * (goal.velocity - s.velocity)
        let end = -6 / (T * T) * (d - s.velocity * T) + 4 / T * (goal.velocity - s.velocity)
        let path = (0..<samples).map { k -> Vec3 in
            let u = T * Double(k) / Double(samples - 1)
            return s.position + s.velocity * u + start * u * u / 2 + (end - start) * u * u * u / (6 * T)
        }
        let flip = start.length / max(start.length + end.length, 1e-30)
        // Integral of a thrust that falls in a line to zero and rises again on the other side.
        return TransferPlan(kind: .torch, origin: a, destination: b, departure: departure, arrival: t.arrival, departureDeltaV: start.length * T * flip / 2,
                            arrivalDeltaV: end.length * T * (1 - flip) / 2, path: path, frame: .sol, elements: nil, departureExcess: 0, arrivalExcess: 0,
                            flipIndex: Int(flip * Double(samples - 1)))
    }
}
