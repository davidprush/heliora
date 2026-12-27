import Foundation
import simd

public enum ContactKind: String, Codable, CaseIterable, Sendable {
    case beacon, freighter, station, derelict, targetDrone
    public var title: String {
        switch self {
        case .beacon: "Relay beacon"
        case .freighter: "Freighter"
        case .station: "Station"
        case .derelict: "Derelict"
        case .targetDrone: "Target drone"
        }
    }
}

/// An object that sensors can find. It coasts on an exact conic, so its place never depends on step size or frame rate.
public struct Contact: CombatEntity, Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var kind: ContactKind
    public var allegiance: Allegiance
    /// The body it orbits, and its state relative to that body at the epoch.
    public var reference: BodyID
    public var epoch: SimulationTime
    public var local: StateVector
    /// Radar cross section in square metres.
    public var crossSection: Double
    /// Watts radiated while it runs.
    public var emission: Double
    /// Announces itself by radio.
    public var hasTransponder: Bool
    /// Half the size used for hits, in km.
    public var radius: Double
    public var damage = ShipDamage()

    public init(id: UUID, name: String, kind: ContactKind, allegiance: Allegiance, reference: BodyID, epoch: SimulationTime, local: StateVector,
                crossSection: Double, emission: Double, hasTransponder: Bool, radius: Double = 0.03) {
        self.id = id; self.name = name; self.kind = kind; self.allegiance = allegiance; self.reference = reference; self.epoch = epoch; self.local = local
        self.crossSection = crossSection; self.emission = emission; self.hasTransponder = hasTransponder; self.radius = radius
    }

    public var entityID: UUID { id }
    /// Heliocentric state at the epoch. Use state(at:) for any other moment.
    public var state: StateVector { state(at: epoch) }
    public var thermalSignature: Double { isDisabled ? min(emission, 4000) : emission }
    public var hullIntegrity: Double { damage[.structure].integrity }
    public var compartments: ShipDamage? { damage }
    /// Small craft stop working when the reactor, the avionics or most of the frame is gone.
    public var isDisabled: Bool { damage[.reactor].condition == .lost || damage[.avionics].condition == .lost || damage[.structure].integrity < 0.35 }

    public func state(at time: SimulationTime) -> StateVector {
        Ephemeris.state(of: reference, at: time) + Kepler.propagate(local, mu: Catalog.body(reference).mu, seconds: time - epoch)
    }
    public mutating func receive(_ impact: ImpactReport) { _ = damage.absorb(impact, direction: impact.direction, roll: impact.roll ?? 0.5) }
}

extension UUID {
    /// A repeatable identifier, so that two runs name their objects the same way.
    init(seed: UInt64) {
        var r = SeededRandom(seed: seed)
        let a = r.next(), b = r.next()
        func byte(_ v: UInt64, _ i: UInt64) -> UInt8 { UInt8(truncatingIfNeeded: v >> (8 * i)) }
        self.init(uuid: (byte(a, 0), byte(a, 1), byte(a, 2), byte(a, 3), byte(a, 4), byte(a, 5), byte(a, 6) & 0x0F | 0x40, byte(a, 7),
                         byte(b, 0) & 0x3F | 0x80, byte(b, 1), byte(b, 2), byte(b, 3), byte(b, 4), byte(b, 5), byte(b, 6), byte(b, 7)))
    }
}

/// The ships and beacons that populate a flight with full systems. The same start always gives the same traffic.
public enum Traffic {
    private static func circular(_ id: BodyID, radius: Double, angle: Double, tilt: Double) -> StateVector {
        let speed = sqrt(Catalog.body(id).mu / radius), c = cos(angle), s = sin(angle)
        return StateVector(position: Vec3(c, s * cos(tilt), s * sin(tilt)) * radius, velocity: Vec3(-s, c * cos(tilt), c * sin(tilt)) * speed)
    }

    public static func standard(at time: SimulationTime) -> [Contact] {
        let au = Astro.au
        func make(_ n: UInt64, _ name: String, _ kind: ContactKind, _ side: Allegiance, _ body: BodyID, _ r: Double, _ angle: Double, _ tilt: Double, _ section: Double, _ watts: Double, _ radio: Bool, _ size: Double) -> Contact {
            Contact(id: UUID(seed: 0x4E10_0000 + n), name: name, kind: kind, allegiance: side, reference: body, epoch: time, local: circular(body, radius: r, angle: angle, tilt: tilt), crossSection: section, emission: watts, hasTransponder: radio, radius: size)
        }
        return [
            make(1, "Relay Terra", .beacon, .crew, .earth, 42_164, 0.6, 0.05, 60, 9e4, true, 0.01),
            make(2, "Relay Luna", .beacon, .crew, .moon, 6200, 2.1, 0.30, 60, 9e4, true, 0.01),
            make(3, "Relay Ares", .beacon, .crew, .mars, 20_400, 4.0, 0.12, 60, 9e4, true, 0.01),
            make(4, "Relay Jove", .beacon, .crew, .jupiter, 2_600_000, 1.2, 0.04, 90, 1.4e5, true, 0.012),
            make(5, "Relay Kronos", .beacon, .crew, .saturn, 1_900_000, 5.1, 0.20, 90, 1.4e5, true, 0.012),
            make(6, "Harbour Station", .station, .crew, .earth, 9400, 3.4, 0.42, 9000, 2.6e7, true, 0.4),
            make(7, "Corrigan Bay", .freighter, .neutral, .earth, 61_000, 5.3, 0.22, 2600, 4.2e8, true, 0.12),
            make(8, "Long Meridian", .freighter, .neutral, .sol, 1.31 * au, 4.6, 0.03, 3200, 1.1e9, true, 0.14),
            make(9, "Saffron Tide", .freighter, .neutral, .sol, 0.86 * au, 3.7, 0.02, 2800, 8.0e8, true, 0.12),
            make(10, "Hulk 77", .derelict, .neutral, .earth, 13_800, 1.7, 0.75, 800, 2.4e4, false, 0.06)
        ]
    }

    /// Non-combat civilian solar-system traffic (shuttles, freighters, tankers and relays) on Keplerian arcs.
    public static let civilian: [Contact] = {
        let au = Astro.au
        func make(_ n: UInt64, _ name: String, _ kind: ContactKind, _ body: BodyID, _ a: Double, _ e: Double, _ inc: Double, _ phase: Double) -> Contact {
            return Contact(id: UUID(seed: 0xC1F1_0000 + n), name: name, kind: kind, allegiance: .neutral, reference: body, epoch: .campaignStart, local: circular(body, radius: a, angle: phase, tilt: inc.radians), crossSection: 1400, emission: 2.8e8, hasTransponder: true, radius: 0.09)
        }
        return [
            make(1, "Shuttle Kestrel", .freighter, .earth, 7120, 0.008, 31.5, 0.14),
            make(2, "Liner Solace", .freighter, .earth, 8450, 0.015, 28.0, 1.92),
            make(3, "Ferry Selene-4", .freighter, .moon, 1980, 0.020, 22.0, 0.65),
            make(4, "Phobos Packet", .freighter, .mars, 4120, 0.018, 20.5, 1.10),
            make(5, "Belt Hauler Vesta", .freighter, .ceres, 720, 0.025, 14.0, 0.85),
            make(6, "Ice Tanker Europa-9", .freighter, .europa, 1920, 0.014, 16.0, 2.15),
            make(7, "Cassini Relay", .beacon, .saturn, 1_480_000, 0.04, 4.2, 0.35),
            make(8, "Titan Clipper", .freighter, .titan, 3150, 0.018, 24.0, 1.48),
            make(9, "Corrigan Bay", .freighter, .sol, 1.18 * au, 0.05, 3.1, 0.28),
            make(10, "Enceladus Run", .freighter, .sol, 1.62 * au, 0.07, 2.4, 1.32)
        ]
    }()

    /// A practice drone a set distance ahead on the ship's own orbit.
    public static func drone(number: Int, ship: StateVector, reference: BodyID, at time: SimulationTime, ahead: Double = 320) -> Contact {
        let mu = Catalog.body(reference).mu
        var s = Kepler.propagate(ship, mu: mu, seconds: ahead / max(ship.velocity.length, 0.05))
        // A small side step keeps it off the ship's exact path.
        s.position += s.position.cross(s.velocity).normalizedOrZero * (ahead * 0.06)
        return Contact(id: UUID(seed: 0xD120_0000 + UInt64(number)), name: "Drone \(number)", kind: .targetDrone, allegiance: .hostile, reference: reference, epoch: time, local: s,
                       crossSection: 40, emission: 3.2e6, hasTransponder: false, radius: 0.03)
    }
}
