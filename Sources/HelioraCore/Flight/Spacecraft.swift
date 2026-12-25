import Foundation
import simd

/// ISV Meridian: a crewed lifting body with a D-He³ fusion torch and a magnetic nozzle.
/// The engine figures are fiction, but they obey the rocket equation and radiate their waste heat.
public struct ShipSpecification: Codable, Hashable, Sendable {
    public var name = "ISV Meridian"
    public var dryMass = 320_000.0
    public var propellantCapacity = 640_000.0
    /// Effective exhaust velocity in km/s. With the mass ratio of 3 it gives the 1,497 km/s budget.
    public var exhaustVelocity = 1362.6
    /// Newtons at full throttle: 0.42 g at full mass.
    public var maxThrust = 3_954_000.0
    public var rcsThrust = 260_000.0
    public var rcsExhaustVelocity = 45.0
    /// Peak attitude acceleration in rad/s² and the assisted slew limit in rad/s.
    public var angularAcceleration = 0.35
    public var maxSlewRate = 0.45
    /// Share of the jet power that reaches the structure.
    public var wasteHeatFraction = 0.000_4
    public var radiatorArea = 5600.0
    public var radiatorEmissivity = 0.92
    /// Joules per kelvin of the coolant loop and radiators.
    public var heatCapacity = 2.4e7
    public var maxRadiatorTemperature = 1900.0
    public var idleHeat = 6.0e6
    public var length = 62.0
    public init() {}

    public var wetMass: Double { dryMass + propellantCapacity }
    public func deltaV(propellant: Double) -> Double { exhaustVelocity * log((dryMass + propellant) / dryMass) }
    /// km/s² at full throttle.
    public func acceleration(propellant: Double) -> Double { maxThrust / (dryMass + propellant) / 1000 }
    /// Propellant needed for a velocity change that starts at the given mass.
    public func propellant(forDeltaV dv: Double, from propellant: Double) -> Double { (dryMass + propellant) * (1 - exp(-dv / exhaustVelocity)) }
    public func burnTime(forDeltaV dv: Double, from propellant: Double) -> Double { self.propellant(forDeltaV: dv, from: propellant) / massFlow }
    /// kg/s at full throttle.
    public var massFlow: Double { maxThrust / (exhaustVelocity * 1000) }
    /// Watts in the exhaust at full throttle.
    public var jetPower: Double { maxThrust * exhaustVelocity * 1000 / 2 }
    public var radiatorLimit: Double { radiatorEmissivity * Astro.stefanBoltzmann * radiatorArea * pow(maxRadiatorTemperature, 4) }
}

public struct ShipState: Codable, Hashable, Sendable {
    /// Relative to the reference body, ecliptic axes.
    public var local: StateVector
    public var reference: BodyID
    /// Rotates ship axes (+x nose, +y port, +z dorsal) to ecliptic axes.
    public var attitude: simd_quatd
    /// Radians per second in ship axes.
    public var angularVelocity: Vec3
    public var propellant: Double
    public var radiatorTemperature: Double
    public var throttle: Double

    public init(local: StateVector, reference: BodyID, attitude: simd_quatd = .identity, propellant: Double, radiatorTemperature: Double = 620) {
        self.local = local; self.reference = reference; self.attitude = attitude
        angularVelocity = .zero; self.propellant = propellant; self.radiatorTemperature = radiatorTemperature; throttle = 0
    }

    public var forward: Vec3 { attitude.act(Vec3(1, 0, 0)) }

    enum CodingKeys: CodingKey { case local, reference, attitude, angularVelocity, propellant, radiatorTemperature, throttle }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        local = try c.decode(StateVector.self, forKey: .local)
        reference = try c.decode(BodyID.self, forKey: .reference)
        attitude = simd_quatd(vector: try c.decode(SIMD4<Double>.self, forKey: .attitude))
        angularVelocity = try c.decode(Vec3.self, forKey: .angularVelocity)
        propellant = try c.decode(Double.self, forKey: .propellant)
        radiatorTemperature = try c.decode(Double.self, forKey: .radiatorTemperature)
        throttle = try c.decode(Double.self, forKey: .throttle)
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(local, forKey: .local)
        try c.encode(reference, forKey: .reference)
        try c.encode(attitude.vector, forKey: .attitude)
        try c.encode(angularVelocity, forKey: .angularVelocity)
        try c.encode(propellant, forKey: .propellant)
        try c.encode(radiatorTemperature, forKey: .radiatorTemperature)
        try c.encode(throttle, forKey: .throttle)
    }
}

/// Pilot demand for one frame. Every axis runs from -1 to 1.
public struct FlightInput: Codable, Hashable, Sendable {
    /// Roll about +x, pitch about +y, yaw about +z.
    public var rotation = Vec3.zero
    /// Forward, port, dorsal.
    public var translation = Vec3.zero
    public init(rotation: Vec3 = .zero, translation: Vec3 = .zero) { self.rotation = rotation; self.translation = translation }
    public var isIdle: Bool { rotation == .zero && translation == .zero }
}

public enum AttitudeHold: String, CaseIterable, Codable, Sendable, Identifiable {
    case free, stabilize, prograde, retrograde, normal, antinormal, radialOut, radialIn, target, node, contact
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .free: "Free"
        case .stabilize: "SAS"
        case .prograde: "Prograde"
        case .retrograde: "Retrograde"
        case .normal: "Normal"
        case .antinormal: "Anti-normal"
        case .radialOut: "Radial out"
        case .radialIn: "Radial in"
        case .target: "Target"
        case .node: "Node"
        case .contact: "Contact"
        }
    }
}

public enum ThermalModel {
    /// Lumped radiator temperature after dt seconds. Implicit in T⁴, so it is stable at any step.
    public static func step(temperature: Double, throttle: Double, seconds dt: Double, ship: ShipSpecification) -> Double {
        let heat = ship.idleHeat + throttle * ship.jetPower * ship.wasteHeatFraction
        let k = ship.radiatorEmissivity * Astro.stefanBoltzmann * ship.radiatorArea
        var lo = 3.0, hi = max(temperature, pow(heat / k, 0.25)) + 1
        for _ in 0..<60 {
            let mid = (lo + hi) / 2
            if ship.heatCapacity * (mid - temperature) - dt * (heat - k * mid * mid * mid * mid) > 0 { hi = mid } else { lo = mid }
        }
        return (lo + hi) / 2
    }
    /// Share of the radiators' limit in use.
    public static func load(temperature: Double, ship: ShipSpecification) -> Double { pow(temperature / ship.maxRadiatorTemperature, 4) }
    public static func equilibrium(throttle: Double, ship: ShipSpecification) -> Double {
        pow((ship.idleHeat + throttle * ship.jetPower * ship.wasteHeatFraction) / (ship.radiatorEmissivity * Astro.stefanBoltzmann * ship.radiatorArea), 0.25)
    }
}
