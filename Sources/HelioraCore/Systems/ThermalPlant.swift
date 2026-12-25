import Foundation
import simd

public enum ThermalState: Int, Codable, Sendable, Comparable {
    case nominal, warning, critical, shutdown
    public static func < (a: ThermalState, b: ThermalState) -> Bool { a.rawValue < b.rawValue }
    public var title: String {
        switch self {
        case .nominal: "Nominal"
        case .warning: "Running hot"
        case .critical: "Drive limited"
        case .shutdown: "Heat shutdown"
        }
    }
}

/// Where the heat comes from and goes, in watts. Shown on Ship Engineering and checked by the tests.
public struct ThermalBudget: Codable, Hashable, Sendable {
    public var reactor = 0.0, torch = 0.0, electronics = 0.0, sensors = 0.0, sunlight = 0.0
    public var radiated = 0.0
    /// Positive while the heat sink fills, negative while it empties.
    public var sink = 0.0
    public var produced: Double { reactor + torch + electronics + sensors + sunlight }
    public init() {}
}

/// Radiators, coolant loop and heat sink. With whole, extended radiators it settles where the 1.0.0 model does.
public struct ThermalPlant: Codable, Hashable, Sendable {
    /// Panel position now and the position asked for: 0 is folded flat, 1 is fully out.
    public var deployment = 1.0
    public var command = 1.0
    /// Joules held in the lithium heat sink.
    public var stored = 0.0
    public var state = ThermalState.nominal
    public var budget = ThermalBudget()
    public init() {}

    enum CodingKeys: CodingKey { case deployment, command, stored, state, budget }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        deployment = try c.decodeIfPresent(Double.self, forKey: .deployment) ?? 1
        command = try c.decodeIfPresent(Double.self, forKey: .command) ?? deployment
        stored = try c.decodeIfPresent(Double.self, forKey: .stored) ?? 0
        state = try c.decodeIfPresent(ThermalState.self, forKey: .state) ?? .nominal
        budget = try c.decodeIfPresent(ThermalBudget.self, forKey: .budget) ?? ThermalBudget()
    }

    /// The sink takes a minute of full-throttle heat.
    public static let sinkCapacity = 6.5e10
    public static let sinkRate = 1.3e9, sinkReturn = 8.0e7
    /// Kelvin above which heat goes to the sink, and below which the sink gives it back.
    public static let sinkFills = 1560.0, sinkEmpties = 1150.0
    /// Seconds for the panels to travel all the way.
    public static let travelTime = 8.0
    /// Share of the radiating area that is left when the panels are folded.
    public static let foldedShare = 0.04
    public static let electronicsHeat = 9.0e5
    /// Share of sunlight that the panels take in.
    public static let absorptivity = 0.18

    public var isMoving: Bool { abs(command - deployment) > 1e-6 }
    public var sinkLevel: Double { stored / ThermalPlant.sinkCapacity }

    /// Panel normals in ship axes. The port and starboard panels slope away from each other.
    public static let panelNormals: [Vec3] = [Vec3(0, 0.23, 0.973).normalizedOrZero, Vec3(0, -0.23, 0.973).normalizedOrZero]

    /// Working area in square metres.
    public func area(ship: ShipSpecification, damage: ShipDamage) -> Double {
        ship.radiatorArea * (ThermalPlant.foldedShare + (1 - ThermalPlant.foldedShare) * deployment) * max(0.02, damage.radiatorFactor) * (0.25 + 0.75 * damage.coolant)
    }
    /// Watts the ship can shed at the temperature limit.
    public func capacity(ship: ShipSpecification, damage: ShipDamage) -> Double {
        ship.radiatorEmissivity * Astro.stefanBoltzmann * area(ship: ship, damage: damage) * pow(ship.maxRadiatorTemperature, 4)
    }
    /// How squarely the panels face a direction given in ship axes: 0 is edge-on, 1 is face-on.
    public static func facing(_ direction: Vec3) -> Double {
        let d = direction.normalizedOrZero
        return panelNormals.map { abs($0.dot(d)) }.reduce(0, +) / 2
    }
    /// Share of full throttle the heat allows. It falls from 92% load and reaches zero at shutdown.
    public func throttleLimit(load: Double) -> Double {
        state == .shutdown ? 0 : load <= 0.92 ? 1 : (1 - (load - 0.92) / 0.08 * 0.75).clamped(0.25, 1)
    }

    /// Moves the panels, balances the heat and returns the new loop temperature.
    /// The loop is implicit in T⁴, so it stays stable at any time warp.
    /// The solar flux is in watts per square metre and the Sun's direction is in ship axes.
    public mutating func step(temperature: Double, throttle: Double, sensorHeat: Double, extraHeat: Double, solarFlux: Double, sunDirection: Vec3,
                              seconds dt: Double, ship: ShipSpecification, damage: ShipDamage) -> Double {
        let travel = dt / ThermalPlant.travelTime
        deployment = deployment < command ? min(command, deployment + travel) : max(command, deployment - travel)
        let working = area(ship: ship, damage: damage), k = ship.radiatorEmissivity * Astro.stefanBoltzmann * working
        let capacity = ship.heatCapacity * (0.4 + 0.6 * damage.coolant)
        budget.reactor = damage[.reactor].isIsolated ? ship.idleHeat * 0.15 : ship.idleHeat
        budget.torch = throttle * ship.jetPower * ship.wasteHeatFraction
        budget.electronics = ThermalPlant.electronicsHeat * (0.4 + 0.6 * damage.sensorFactor)
        budget.sensors = sensorHeat
        budget.sunlight = solarFlux * ThermalPlant.absorptivity * working * ThermalPlant.facing(sunDirection)
        let pulse = extraHeat / dt
        // An extended, cool radiator empties the sink again.
        let returned = temperature < ThermalPlant.sinkEmpties && deployment > 0.5 ? min(stored / dt, ThermalPlant.sinkReturn * damage.radiatorFactor) : 0
        let heat = budget.produced + pulse + returned

        var next = ThermalPlant.settle(temperature: temperature, heat: heat, seconds: dt, k: k, capacity: capacity)
        var taken = 0.0
        if next > ThermalPlant.sinkFills, stored < ThermalPlant.sinkCapacity {
            // The sink takes what holds the loop at its opening temperature, up to its rate and the room left.
            let room = min(ThermalPlant.sinkRate, (ThermalPlant.sinkCapacity - stored) / dt)
            let wanted = heat - k * pow(ThermalPlant.sinkFills, 4) - capacity * max(0, ThermalPlant.sinkFills - temperature) / dt
            taken = min(room, max(0, wanted))
            next = ThermalPlant.settle(temperature: temperature, heat: heat - taken, seconds: dt, k: k, capacity: capacity)
        }
        stored = (stored + (taken - returned) * dt).clamped(0, ThermalPlant.sinkCapacity)
        budget.sink = taken - returned
        budget.radiated = heat - taken - capacity * (next - temperature) / dt
        return next
    }

    static func settle(temperature: Double, heat: Double, seconds dt: Double, k: Double, capacity: Double) -> Double {
        var lo = 3.0, hi = max(temperature, pow(max(0, heat) / k, 0.25)) + 1
        for _ in 0..<60 {
            let mid = (lo + hi) / 2
            if capacity * (mid - temperature) - dt * (heat - k * mid * mid * mid * mid) > 0 { hi = mid } else { lo = mid }
        }
        return (lo + hi) / 2
    }

    /// Updates the warning state. Shutdown holds until the loop has cooled to 70% load.
    public mutating func judge(load: Double) -> ThermalState? {
        let next: ThermalState
        switch state {
        case .shutdown: next = load < 0.70 ? .nominal : .shutdown
        case .critical: next = load >= 1 ? .shutdown : load < 0.88 ? (load < 0.75 ? .nominal : .warning) : .critical
        case .warning: next = load >= 1 ? .shutdown : load > 0.92 ? .critical : load < 0.75 ? .nominal : .warning
        case .nominal: next = load >= 1 ? .shutdown : load > 0.92 ? .critical : load > 0.80 ? .warning : .nominal
        }
        defer { state = next }
        return next == state ? nil : next
    }

    /// Infrared watts that an observer in a given direction would infer, assuming the ship shines evenly.
    /// Panels seen face-on look brighter than panels seen edge-on. The torch plume adds a small share of its power.
    public func signature(ship: ShipSpecification, throttle: Double, towards direction: Vec3) -> Double {
        let panels = max(0, budget.radiated) * (deployment > 0.05 ? 0.25 + 1.5 * ThermalPlant.facing(direction) : 0.6)
        return panels + throttle * ship.jetPower * 4e-4 + 2.0e5
    }
}
