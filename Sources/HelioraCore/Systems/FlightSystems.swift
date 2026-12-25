import Foundation
import simd

/// A round or beam on its way. Its result is settled when it arrives.
public struct Shot: Codable, Hashable, Sendable {
    public var mount: String
    public var kind: WeaponKind
    public var target: UUID
    public var arrival: SimulationTime
    public var energy: Double
    public var direction: Vec3
    /// Chance of a hit when it was fired.
    public var probability: Double
}

/// Heat, damage, sensors and contacts of one flight. The simulation owns it and changes it only through commands and steps.
public struct FlightSystems: Codable, Hashable, Sendable {
    public var rules = FlightRules.freeFlight
    public var thermal = ThermalPlant()
    public var damage = ShipDamage()
    public var sensors = SensorSuite()
    public var contacts: [Contact] = []
    /// The contact the crew works on.
    public var selected: UUID?
    public var shots: [Shot] = []
    /// When each mount can fire again.
    public var ready: [String: SimulationTime] = [:]
    /// Counts drones, shots and drills, and seeds their dice.
    public var drones = 0, dice: UInt64 = 0
    /// Joules waiting to enter the coolant loop.
    var pendingHeat = 0.0
    public init() {}

    enum CodingKeys: CodingKey { case rules, thermal, damage, sensors, contacts, selected, shots, ready, drones, dice, pendingHeat }
    /// Every field has a default, so older and newer saves both open.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rules = try c.decodeIfPresent(FlightRules.self, forKey: .rules) ?? .freeFlight
        thermal = try c.decodeIfPresent(ThermalPlant.self, forKey: .thermal) ?? ThermalPlant()
        damage = try c.decodeIfPresent(ShipDamage.self, forKey: .damage) ?? ShipDamage()
        sensors = try c.decodeIfPresent(SensorSuite.self, forKey: .sensors) ?? SensorSuite()
        contacts = try c.decodeIfPresent([Contact].self, forKey: .contacts) ?? []
        selected = try c.decodeIfPresent(UUID.self, forKey: .selected)
        shots = try c.decodeIfPresent([Shot].self, forKey: .shots) ?? []
        ready = try c.decodeIfPresent([String: SimulationTime].self, forKey: .ready) ?? [:]
        drones = try c.decodeIfPresent(Int.self, forKey: .drones) ?? 0
        dice = try c.decodeIfPresent(UInt64.self, forKey: .dice) ?? 0
        pendingHeat = try c.decodeIfPresent(Double.self, forKey: .pendingHeat) ?? 0
    }

    public var tracks: [SensorTrack] { sensors.tracks }
    public var selectedTrack: SensorTrack? { selected.flatMap { id in tracks.first { $0.id == id } } }
    /// A roll from 0 to 1 that repeats in a replay.
    mutating func roll() -> Double {
        dice += 1
        var r = SeededRandom(seed: 0x5EED_0000 &+ dice &* 0x9E37_79B9)
        return r.unit()
    }

    /// The ship as it can fly now, with every kind of damage applied.
    public func performance(of whole: ShipSpecification) -> ShipSpecification {
        guard rules.hasSystems, !damage.isPristine else { return whole }
        var s = whole
        s.maxThrust *= damage.thrustFactor
        s.angularAcceleration *= damage.turnFactor
        s.maxSlewRate *= damage.slewFactor
        s.rcsThrust *= damage.turnFactor
        // A torn nozzle field lets more of the jet's heat into the ship.
        s.wasteHeatFraction *= 1 + 2 * (1 - damage[.nozzle].performance)
        return s
    }
}

extension WeaponMount {
    public var compartment: Compartment { id == "spinal" ? .mountSpinal : id == "dorsal" ? .mountDorsal : .mountVentral }
    /// Farthest useful shot in km.
    public var reach: Double { kind == .railgun ? 6000 : kind == .laser ? 12_000 : 120 }
    /// Joules that reach a target. Beams spread by diffraction from a two-metre mirror. Shells keep theirs.
    public func delivered(at range: Double) -> Double {
        guard kind == .laser || kind == .pointDefence else { return energy }
        let spot = 1.22 * 5e-7 / 2 * range * 1000, tight = 0.5
        return energy * min(1, pow(tight / max(spot, 1e-9), 2))
    }
}
