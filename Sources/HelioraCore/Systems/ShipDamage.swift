import Foundation
import simd

/// One part of ISV Meridian that can be hurt, sealed off and repaired on its own.
public enum Compartment: String, CaseIterable, Codable, Sendable, Identifiable {
    case flightDeck, reactor, nozzle, tanks, avionics, structure
    case radiatorPortFore, radiatorPortMid, radiatorPortAft, radiatorStarboardFore, radiatorStarboardMid, radiatorStarboardAft
    case thrusterBowPort, thrusterBowStarboard, thrusterSternPort, thrusterSternStarboard
    case mountSpinal, mountDorsal, mountVentral
    public var id: String { rawValue }

    /// Same order as the panels in the hull mesh: three to port, then three to starboard.
    public static let radiators: [Compartment] = [.radiatorPortFore, .radiatorPortMid, .radiatorPortAft, .radiatorStarboardFore, .radiatorStarboardMid, .radiatorStarboardAft]
    public static let thrusters: [Compartment] = [.thrusterBowPort, .thrusterBowStarboard, .thrusterSternPort, .thrusterSternStarboard]
    public static let mounts: [Compartment] = [.mountSpinal, .mountDorsal, .mountVentral]
    public static let core: [Compartment] = [.flightDeck, .reactor, .nozzle, .tanks, .avionics, .structure]

    public var title: String {
        switch self {
        case .flightDeck: "Flight deck"
        case .reactor: "Reactor"
        case .nozzle: "Drive nozzle"
        case .tanks: "Propellant tanks"
        case .avionics: "Avionics and sensors"
        case .structure: "Structure"
        case .radiatorPortFore: "Port radiator 1"
        case .radiatorPortMid: "Port radiator 2"
        case .radiatorPortAft: "Port radiator 3"
        case .radiatorStarboardFore: "Starboard radiator 1"
        case .radiatorStarboardMid: "Starboard radiator 2"
        case .radiatorStarboardAft: "Starboard radiator 3"
        case .thrusterBowPort: "Bow port thrusters"
        case .thrusterBowStarboard: "Bow starboard thrusters"
        case .thrusterSternPort: "Stern port thrusters"
        case .thrusterSternStarboard: "Stern starboard thrusters"
        case .mountSpinal: "Spinal mount"
        case .mountDorsal: "Dorsal mount"
        case .mountVentral: "Ventral mount"
        }
    }

    /// Centre in ship axes, metres.
    public var position: Vec3 {
        switch self {
        case .flightDeck: Vec3(8, 0, 3)
        case .reactor: Vec3(-20, 0, 2)
        case .nozzle: Vec3(-34, 0, 2.5)
        case .tanks: Vec3(-6, 0, 0.5)
        case .avionics: Vec3(24, 0, 1)
        case .structure: Vec3(0, 0, 0)
        case .radiatorPortFore: Vec3(-15.4, 12.2, 2.8)
        case .radiatorPortMid: Vec3(-20.8, 12.2, 2.8)
        case .radiatorPortAft: Vec3(-26.2, 12.2, 2.8)
        case .radiatorStarboardFore: Vec3(-15.4, -12.2, 2.8)
        case .radiatorStarboardMid: Vec3(-20.8, -12.2, 2.8)
        case .radiatorStarboardAft: Vec3(-26.2, -12.2, 2.8)
        case .thrusterBowPort: Vec3(26, 5.4, 0.3)
        case .thrusterBowStarboard: Vec3(26, -5.4, 0.3)
        case .thrusterSternPort: Vec3(-28, 9, 2)
        case .thrusterSternStarboard: Vec3(-28, -9, 2)
        case .mountSpinal: Vec3(14, 0, 3)
        case .mountDorsal: Vec3(-6, 0, 6)
        case .mountVentral: Vec3(4, 0, -2.5)
        }
    }

    /// Joules of absorbed impact that take the compartment from whole to lost.
    public var toughness: Double {
        switch self {
        case .structure: 6.0e9
        case .reactor, .nozzle: 2.6e9
        case .tanks, .flightDeck: 2.2e9
        case .avionics, .mountSpinal, .mountDorsal, .mountVentral: 1.2e9
        default: 0.8e9
        }
    }
    /// Relative presented area. It sets how likely a hit lands here before direction is counted.
    var area: Double {
        switch self {
        case .structure: 1.4
        case .tanks: 1.3
        case .reactor, .flightDeck: 0.9
        case .nozzle: 0.8
        case .avionics: 0.7
        case .mountSpinal, .mountDorsal, .mountVentral: 0.3
        case .thrusterBowPort, .thrusterBowStarboard, .thrusterSternPort, .thrusterSternStarboard: 0.35
        default: 0.6
        }
    }
}

public enum CompartmentCondition: String, Codable, Sendable, Comparable {
    case nominal, degraded, critical, lost
    public var title: String { rawValue.capitalized }
    private var rank: Int { self == .nominal ? 0 : self == .degraded ? 1 : self == .critical ? 2 : 3 }
    public static func < (a: CompartmentCondition, b: CompartmentCondition) -> Bool { a.rank < b.rank }
}

public struct CompartmentStatus: Codable, Hashable, Sendable {
    /// 1 is whole and 0 is lost.
    public var integrity = 1.0
    /// Sealed and shut down by the crew. A sealed part does no work, and nothing leaks from it.
    public var isIsolated = false
    public init(integrity: Double = 1, isIsolated: Bool = false) { self.integrity = integrity; self.isIsolated = isIsolated }

    public var condition: CompartmentCondition { integrity >= 0.9 ? .nominal : integrity >= 0.5 ? .degraded : integrity > 0.05 ? .critical : .lost }
    /// Share of its work the part can still do.
    public var performance: Double { isIsolated ? 0 : integrity >= 0.9 ? 1 : ((integrity - 0.05) / 0.85).clamped(0, 1) }
}

/// Damage by compartment, and what it does to the ship.
public struct ShipDamage: Codable, Hashable, Sendable {
    private var parts: [String: CompartmentStatus] = [:]
    /// Share of the coolant charge left. Damaged radiator panels lose it until they are sealed.
    public var coolant = 1.0
    /// Repair material in kilograms.
    public var spares = ShipDamage.fullSpares
    /// The one compartment the repair crew is working on.
    public var repairing: Compartment?
    public static let fullSpares = 2400.0
    /// Kilograms of spares for a repair from lost to whole.
    static let sparesPerRepair = 900.0
    public init() {}

    enum CodingKeys: CodingKey { case parts, coolant, spares, repairing }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        parts = try c.decodeIfPresent([String: CompartmentStatus].self, forKey: .parts) ?? [:]
        coolant = try c.decodeIfPresent(Double.self, forKey: .coolant) ?? 1
        spares = try c.decodeIfPresent(Double.self, forKey: .spares) ?? ShipDamage.fullSpares
        repairing = try c.decodeIfPresent(Compartment.self, forKey: .repairing)
    }

    /// Only parts that differ from new are stored, so an undamaged ship adds nothing to a save.
    public subscript(_ c: Compartment) -> CompartmentStatus {
        get { parts[c.rawValue] ?? CompartmentStatus() }
        set { parts[c.rawValue] = newValue == CompartmentStatus() ? nil : newValue }
    }
    public var isPristine: Bool { parts.isEmpty && coolant >= 1 }
    public var worst: Compartment? { Compartment.allCases.filter { self[$0].integrity < 0.9 }.min { self[$0].integrity < self[$1].integrity } }
    public var damaged: [Compartment] { Compartment.allCases.filter { self[$0].integrity < 0.9 || self[$0].isIsolated } }

    // MARK: Effects

    private func performance(_ c: Compartment) -> Double { self[c].performance }
    private func mean(_ list: [Compartment]) -> Double { list.isEmpty ? 1 : list.map(performance).reduce(0, +) / Double(list.count) }

    /// Share of full thrust. A sealed tank feeds the drive through the small crossfeed line.
    public var thrustFactor: Double {
        let feed = self[.tanks].isIsolated ? 0.5 : 0.5 + 0.5 * performance(.tanks)
        return performance(.reactor) * performance(.nozzle) * feed * (0.35 + 0.65 * performance(.structure))
    }
    public func panelFactor(_ index: Int) -> Double { performance(Compartment.radiators[index]) }
    /// Share of the radiator area that still works.
    public var radiatorFactor: Double { mean(Compartment.radiators) }
    /// Share of full sensor sensitivity.
    public var sensorFactor: Double { performance(.avionics) }
    /// Share of full turning torque.
    public var turnFactor: Double { max(0.08, mean(Compartment.thrusters)) }
    /// Assisted turns slow down when the flight deck is hurt.
    public var slewFactor: Double { 0.4 + 0.6 * performance(.flightDeck) }
    /// Off-axis torque for each unit of commanded torque, in ship axes. Zero while all four clusters agree.
    public var turnImbalance: Vec3 {
        let p = Compartment.thrusters.map(performance), bow = p[0] + p[1], stern = p[2] + p[3], port = p[0] + p[2], starboard = p[1] + p[3]
        return Vec3(starboard - port, bow - stern, (starboard - port) * 0.5 + (bow - stern) * 0.5) * 0.12
    }
    /// Kilograms of propellant lost each second.
    public var leakRate: Double { self[.tanks].isIsolated ? 0 : self[.tanks].integrity >= 0.9 ? 0 : (0.9 - self[.tanks].integrity) * 40 }
    /// Share of the coolant charge lost each second.
    public var coolantLeakRate: Double { Compartment.radiators.map { self[$0].isIsolated || self[$0].integrity >= 0.9 ? 0 : (0.9 - self[$0].integrity) * 6e-4 }.reduce(0, +) }

    // MARK: Hits, stress and repair

    /// Lowers one compartment and returns its new condition when that changed.
    public mutating func strain(_ c: Compartment, by loss: Double) -> CompartmentCondition? {
        guard loss > 0 else { return nil }
        let before = self[c].condition
        self[c].integrity = max(0, self[c].integrity - loss)
        let after = self[c].condition
        return after == before ? nil : after
    }

    /// Routes a hit to the parts that face it. The same hit with the same roll always lands in the same place.
    /// The direction is where the hit travels, in ship axes.
    public mutating func absorb(_ hit: ImpactReport, direction: Vec3, roll: Double) -> [(Compartment, CompartmentCondition)] {
        let from = -direction.normalizedOrZero
        var first = hit.compartment
        if first == nil {
            let weights = Compartment.allCases.map { c in c.area * pow(max(0.02, 0.5 + 0.5 * c.position.normalizedOrZero.dot(from)), 2) }
            var left = roll.clamped(0, 0.999_999) * weights.reduce(0, +)
            for (c, w) in zip(Compartment.allCases, weights) { if left < w { first = c; break }; left -= w }
        }
        guard let struck = first else { return [] }
        var out: [(Compartment, CompartmentCondition)] = []
        func apply(_ c: Compartment, _ joules: Double, _ me: inout ShipDamage) { if let now = me.strain(c, by: joules / c.toughness) { out.append((c, now)) } }
        // Beams burn one place. Shells and warheads pass energy on to the frame and to the nearest neighbour.
        let share = hit.kind == .laser || hit.kind == .pointDefence ? 0.95 : 0.65
        apply(struck, hit.energy * share, &self)
        let next = Compartment.allCases.filter { $0 != struck && $0 != .structure }.min { ($0.position - struck.position).length < ($1.position - struck.position).length }
        if let next, share < 0.9 { apply(next, hit.energy * 0.20, &self) }
        if struck != .structure { apply(.structure, hit.energy * (share < 0.9 ? 0.15 : 0.05), &self) }
        return out
    }

    /// Repair work over a stretch of simulated time. Sealed compartments are repaired twice as fast. Returns the finished compartment.
    public mutating func work(seconds: Double) -> Compartment? {
        guard let c = repairing else { return nil }
        let speed = self[c].isIsolated ? 1 / 150.0 : 1 / 300.0
        let gain = min(speed * seconds, 1 - self[c].integrity, spares / ShipDamage.sparesPerRepair)
        self[c].integrity += gain
        spares = max(0, spares - gain * ShipDamage.sparesPerRepair)
        if Compartment.radiators.contains(c) { coolant = min(1, coolant + speed * seconds * 0.5) }
        guard self[c].integrity > 0.999_999 || spares <= 0 else { return nil }
        if self[c].integrity > 0.999_999 { self[c].integrity = 1 }
        repairing = nil
        return c
    }
}
