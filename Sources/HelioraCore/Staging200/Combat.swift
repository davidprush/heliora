import Foundation

public enum Allegiance: String, Codable, Sendable { case crew, neutral, hostile }

/// Anything that can be tracked, hit or damaged. States are heliocentric, in km and km/s.
public protocol CombatEntity {
    var entityID: UUID { get }
    var allegiance: Allegiance { get }
    var state: StateVector { get }
    var crossSection: Double { get }
    /// Watts radiated, which passive infrared sensors see.
    var thermalSignature: Double { get }
    var hullIntegrity: Double { get }
    /// Damage by compartment, for entities that keep it.
    var compartments: ShipDamage? { get }
    mutating func receive(_ impact: ImpactReport)
}

extension CombatEntity {
    public var compartments: ShipDamage? { nil }
}

public enum WeaponKind: String, Codable, CaseIterable, Sendable { case laser, railgun, kinetic, missile, pointDefence }

public struct WeaponMount: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var kind: WeaponKind
    /// Ship axes, metres.
    public var position: Vec3
    public var boresight: Vec3
    /// Half angle of the firing cone in radians.
    public var arc: Double
    /// km/s for projectiles. Beams travel at light speed.
    public var muzzleVelocity: Double
    /// Joules at the muzzle, and joules left in the ship as heat.
    public var energy: Double
    public var wasteHeat: Double
    public var cooldown: Double

    /// The hardpoints on the hull.
    public static let stagedMounts: [WeaponMount] = [
        WeaponMount(id: "spinal", kind: .railgun, position: Vec3(14, 0, 3), boresight: Vec3(1, 0, 0), arc: 0.05, muzzleVelocity: 60, energy: 9e10, wasteHeat: 1.2e10, cooldown: 12),
        WeaponMount(id: "dorsal", kind: .laser, position: Vec3(-6, 0, 6), boresight: Vec3(0, 0, 1), arc: 1.65, muzzleVelocity: 299_792.458, energy: 4e8, wasteHeat: 6e8, cooldown: 2),
        WeaponMount(id: "ventral", kind: .pointDefence, position: Vec3(4, 0, -2.5), boresight: Vec3(0, 0, -1), arc: 1.5, muzzleVelocity: 299_792.458, energy: 2e7, wasteHeat: 3e7, cooldown: 0.2)
    ]
}

public struct SensorTrack: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var state: StateVector
    public var observed: SimulationTime
    /// One-sigma position error in km. It grows while a track is not refreshed.
    public var uncertainty: Double
    public var classification: Allegiance?
    /// What the sensors have worked out so far. Both stay empty until the contact is identified.
    public var name: String?
    public var kind: ContactKind?
    /// 0 to 1.
    public var confidence = 0.0
    public var status = TrackStatus.tentative
    /// The sensor behind the latest look.
    public var source = SensorSource.infrared
    public var lastSeen = SimulationTime(seconds: 0)
    /// Seconds that light took from the contact to the ship at the latest look.
    public var lightDelay = 0.0
    public var isDisabled = false
    /// The body whose gravity carries the track between looks.
    public var reference = BodyID.sol
    /// One-sigma errors along and across the line of sight in km, and in km/s.
    var rangeError = 0.0, crossError = 0.0, speedError = 0.0
    public init(id: UUID, state: StateVector, observed: SimulationTime, uncertainty: Double, classification: Allegiance? = nil) {
        self.id = id; self.state = state; self.observed = observed; self.uncertainty = uncertainty; self.classification = classification
    }

    /// Coasts the track forward. Unknown acceleration widens the error with the square of time.
    public func predicted(at time: SimulationTime, unknownAcceleration: Double = 0.004) -> SensorTrack {
        let dt = max(0, time - observed)
        var next = self
        next.state.position += state.velocity * dt
        next.uncertainty = uncertainty + unknownAcceleration * dt * dt / 2
        next.observed = time
        return next
    }
}

public struct ImpactReport: Codable, Hashable, Sendable {
    public var energy: Double
    public var direction: Vec3
    public var kind: WeaponKind
    /// Set when the hit is aimed at one compartment. Otherwise it goes to a part that faces the hit.
    public var compartment: Compartment?
    /// 0 to 1. Picks among the parts that face the hit, so a replay strikes the same one.
    public var roll: Double?
    public init(energy: Double, direction: Vec3, kind: WeaponKind, compartment: Compartment? = nil, roll: Double? = nil) {
        self.energy = energy; self.direction = direction; self.kind = kind; self.compartment = compartment; self.roll = roll
    }
}

public struct FiringSolution: Codable, Hashable, Sendable {
    public var aim: Vec3
    public var flightTime: Double
    public var hitProbability: Double
}

public protocol EngagementResolver: Sendable {
    func solution(mount: WeaponMount, shooter: StateVector, track: SensorTrack) -> FiringSolution?
}

/// Straight-line intercept. 2.0.0 can replace it with one that includes gravity and evasive targets.
public struct BallisticResolver: EngagementResolver {
    public var targetRadius: Double
    public init(targetRadius: Double = 0.05) { self.targetRadius = targetRadius }
    public func solution(mount: WeaponMount, shooter: StateVector, track: SensorTrack) -> FiringSolution? {
        let d = track.state.position - shooter.position, v = track.state.velocity - shooter.velocity, s = mount.muzzleVelocity
        let a = v.lengthSquared - s * s, b = 2 * d.dot(v), c = d.lengthSquared
        var t: Double
        if abs(a) < 1e-9 { t = -c / b } else {
            let disc = b * b - 4 * a * c
            guard disc >= 0 else { return nil }
            let roots = [(-b - sqrt(disc)) / (2 * a), (-b + sqrt(disc)) / (2 * a)].filter { $0 > 0 }
            guard let first = roots.min() else { return nil }
            t = first
        }
        guard t > 0, t.isFinite else { return nil }
        let spread = track.uncertainty + 0.004 * t * t / 2
        return FiringSolution(aim: (d + v * t).normalizedOrZero, flightTime: t, hitProbability: 1 - exp(-pow(targetRadius / max(spread, 1e-9), 2) / 2))
    }
}
