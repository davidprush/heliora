import Foundation
import simd

public enum VoyageKind: String, Codable, CaseIterable, Sendable {
    case lambert, hohmann, assist, rendezvous
    public var title: String {
        switch self {
        case .lambert: "Lambert transfer"
        case .hohmann: "Hohmann transfer"
        case .assist: "Gravity assist"
        case .rendezvous: "Rendezvous"
        }
    }
}

/// One ballistic arc between two bodies that orbit the Sun.
public struct VoyageLeg: Hashable, Sendable {
    public var from, to: BodyID
    public var departure, arrival: SimulationTime
    /// Ship velocity at both ends, around the Sun.
    public var start, end: Vec3
    /// Velocity against the planet at both ends, far from its pull.
    public var excessOut, excessIn: Vec3
    public var origin: Vec3

    public init?(from a: BodyID, to b: BodyID, departure: SimulationTime, arrival: SimulationTime) {
        self.init(from: a, Ephemeris.state(of: a, at: departure), to: b, Ephemeris.state(of: b, at: arrival), departure: departure, arrival: arrival)
    }
    init?(from a: BodyID, _ s1: StateVector, to b: BodyID, _ s2: StateVector, departure: SimulationTime, arrival: SimulationTime) {
        guard arrival > departure, let v = Kepler.lambert(from: s1.position, to: s2.position, seconds: arrival - departure, mu: Astro.sunMu, normal: s1.position.cross(s1.velocity)) else { return nil }
        from = a; to = b; self.departure = departure; self.arrival = arrival
        start = v.departure; end = v.arrival; excessOut = v.departure - s1.velocity; excessIn = v.arrival - s2.velocity; origin = s1.position
    }
    /// Characteristic energy of the departure in km²/s².
    public var c3: Double { excessOut.lengthSquared }
    public func state(at t: SimulationTime) -> StateVector { Kepler.propagate(StateVector(position: origin, velocity: start), mu: Astro.sunMu, seconds: t - departure) }
    public func path(_ samples: Int = 160) -> [Vec3] { (0..<samples).map { state(at: departure + (arrival - departure) * Double($0) / Double(samples - 1)).position } }
}

/// Dates and bodies of a trip that the flight computer can fly. The arcs between them follow from the dates.
public struct VoyagePlan: Codable, Hashable, Sendable {
    public var kind: VoyageKind
    /// Origin, bodies passed on the way, destination.
    public var bodies: [BodyID]
    /// One date for each body.
    public var times: [SimulationTime]
    /// Closest pass at each body on the way, then the radius of the arrival orbit, in km from the centre.
    public var radii: [Double]
    /// Set for a rendezvous.
    public var station: StationID?

    public init(kind: VoyageKind, bodies: [BodyID], times: [SimulationTime], radii: [Double], station: StationID? = nil) {
        self.kind = kind; self.bodies = bodies; self.times = times; self.radii = radii; self.station = station
    }
    /// A direct trip.
    public init(_ kind: VoyageKind = .lambert, from a: BodyID, to b: BodyID, departure: SimulationTime, arrival: SimulationTime) {
        self.init(kind: kind, bodies: [a, b], times: [departure, arrival], radii: [VoyagePlan.arrivalRadius(b)])
    }

    /// Bodies that a voyage can start from, pass and reach. Smaller ones have too little pull to be captured by.
    public static let places: [BodyID] = [.mercury, .venus, .earth, .mars, .ceres, .vesta, .jupiter, .saturn, .uranus, .neptune, .pluto]
    /// A round orbit wide enough for an unhurried capture burn.
    public static func arrivalRadius(_ id: BodyID) -> Double { let s = ShipSpecification(); return TorchTransfer.parkingRadius(for: id, acceleration: s.acceleration(propellant: s.propellantCapacity)) }
    /// The lowest safe pass: over the air and high terrain, and outside Saturn's rings.
    public static func lowestPass(_ id: BodyID) -> Double { let b = Catalog.body(id); return b.ring.map { $0.kind == .dense ? b.radius * 2.45 : b.radius * 1.12 } ?? b.radius + max(b.radius * 0.05, 300) }
    public static func parkingRadius(_ id: BodyID) -> Double { TransferPlanner.parkingRadius(id) }

    public var origin: BodyID { bodies.first ?? .earth }
    public var destination: BodyID { bodies.last ?? .earth }
    public var departure: SimulationTime { times.first ?? .campaignStart }
    public var arrival: SimulationTime { times.last ?? .campaignStart }
    public var duration: Double { arrival - departure }
    public var isValid: Bool {
        guard bodies.count >= 2, times.count == bodies.count, radii.count == bodies.count - 1, zip(times, times.dropFirst()).allSatisfy({ $0 < $1 }) else { return false }
        guard times.allSatisfy({ $0.seconds.isFinite && (2000...3000).contains(2000 + $0.centuries * 100) }), radii.allSatisfy({ $0.isFinite && $0 > 0 }) else { return false }
        return kind == .rendezvous || (bodies.allSatisfy(VoyagePlan.places.contains) && zip(bodies, bodies.dropFirst()).allSatisfy { $0 != $1 })
    }
    public func leg(_ i: Int) -> VoyageLeg? {
        guard kind != .rendezvous, bodies.indices.contains(i + 1), times.indices.contains(i + 1) else { return nil }
        return VoyageLeg(from: bodies[i], to: bodies[i + 1], departure: times[i], arrival: times[i + 1])
    }
    public var legs: [VoyageLeg] { (0..<max(0, bodies.count - 1)).compactMap(leg) }

    /// What the trip should cost, with burns at the parking orbits and at each closest pass.
    public func budget(parking: Double? = nil) -> VoyageBudget? {
        let legs = legs
        guard legs.count == bodies.count - 1, let first = legs.first, let last = legs.last else { return nil }
        var passes: [FlybyEstimate] = []
        for i in 0..<(legs.count - 1) { passes.append(FlybyEstimate(body: bodies[i + 1], incoming: legs[i].excessIn, outgoing: legs[i + 1].excessOut)) }
        return VoyageBudget(departure: TransferPlanner.escapeBurn(excess: first.excessOut.length, mu: Catalog.body(origin).mu, radius: parking ?? VoyagePlan.parkingRadius(origin)), passes: passes,
                            arrival: TransferPlanner.escapeBurn(excess: last.excessIn.length, mu: Catalog.body(destination).mu, radius: radii.last ?? VoyagePlan.arrivalRadius(destination)), c3: first.c3)
    }
}

public struct VoyageBudget: Hashable, Sendable {
    public var departure: Double
    public var passes: [FlybyEstimate]
    public var arrival: Double
    public var c3: Double
    public var total: Double { departure + arrival + passes.reduce(0) { $0 + $1.burn } }
}

/// A pass of a planet that turns one arc into the next.
public struct FlybyEstimate: Hashable, Sendable {
    public var body: BodyID
    public var incoming, outgoing: Vec3
    /// Closest pass from the centre in km. It gives exactly the turn that the next arc needs.
    public var periapsis: Double
    /// Burn at the closest pass that evens out the two speeds, and any turn that gravity alone cannot give, in km/s.
    public var burn: Double
    public var isFeasible: Bool

    /// The outgoing velocity, turned back to the most that a pass at the lowest safe height gives.
    static func within(_ outgoing: Vec3, after incoming: Vec3, at body: BodyID) -> Vec3 {
        let mu = Catalog.body(body).mu, low = VoyagePlan.lowestPass(body), vi = incoming.length, vo = outgoing.length, most = asin(1 / (1 + low * vi * vi / mu)) + asin(1 / (1 + low * vo * vo / mu)) - 0.001
        let need = acos((incoming.dot(outgoing) / (vi * vo)).clamped(-1, 1)), axis = incoming.cross(outgoing).normalizedOrZero
        return need <= most || axis.length < 0.5 ? outgoing : simd_quatd(angle: most, axis: axis).act(incoming / vi) * vo
    }

    /// The margin raises the lowest pass, so a plan leaves room for small changes on the way.
    public init(body: BodyID, incoming: Vec3, outgoing: Vec3, margin: Double = 1) {
        self.body = body; self.incoming = incoming; self.outgoing = outgoing
        let mu = Catalog.body(body).mu, vi = max(incoming.length, 1e-6), vo = max(outgoing.length, 1e-6), low = VoyagePlan.lowestPass(body) * margin, high = Ephemeris.sphereOfInfluence[Catalog.position(of: body)] * 0.8
        let need = acos((incoming.dot(outgoing) / (vi * vo)).clamped(-1, 1))
        func bend(_ r: Double) -> Double { asin(1 / (1 + r * vi * vi / mu)) + asin(1 / (1 + r * vo * vo / mu)) }
        var a = low, b = high
        if need >= bend(low) { b = low } else if need <= bend(high) { a = high } else { for _ in 0..<60 { let m = sqrt(a * b); if bend(m) > need { a = m } else { b = m } } }
        periapsis = sqrt(a * b)
        let short = max(0, need - bend(low))
        isFeasible = short < 0.002
        burn = abs(sqrt(vi * vi + 2 * mu / periapsis) - sqrt(vo * vo + 2 * mu / periapsis)) + 2 * min(vi, vo) * sin(min(short, .pi) / 2)
    }
    public var altitude: Double { periapsis - Catalog.body(body).radius }
    /// How far the path turns, in radians.
    public var turn: Double { acos((incoming.normalizedOrZero.dot(outgoing.normalizedOrZero)).clamped(-1, 1)) }
    /// Change of velocity around the Sun that the planet gives for free.
    public var gain: Double { max(0, (outgoing - incoming).length - burn) }
}
