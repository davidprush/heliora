import Foundation

/// The air of one body: density falls off exponentially with height.
public struct AtmosphereProfile: Sendable {
    /// kg/m³ at height zero, which is the ground or the 1 bar level of a giant.
    public let density: Double
    /// Pressure in bar at height zero.
    public let pressure: Double
    public let scaleHeight: Double
    /// Height in km above which the air is too thin to matter.
    public let top: Double
    /// Speed of sound in m/s.
    public let soundSpeed: Double
    /// Mean east-west wind in m/s, positive to the east, at the height of the clouds.
    public let wind: Double
    /// Heating constant for the gas mix, in the Sutton-Graves form.
    public let heating: Double

    public func density(at height: Double) -> Double { height >= top ? 0 : density * exp(-height / scaleHeight) }
    public func pressure(at height: Double) -> Double { height >= top ? 0 : pressure * exp(-height / scaleHeight) }

    public static func of(_ id: BodyID) -> AtmosphereProfile? { table[id] }
    private static let table: [BodyID: AtmosphereProfile] = [
        .venus: .init(density: 65, pressure: 92, scaleHeight: 15.9, top: 220, soundSpeed: 410, wind: -90, heating: 1.90e-4),
        .earth: .init(density: 1.225, pressure: 1.013, scaleHeight: 8.5, top: 140, soundSpeed: 320, wind: 8, heating: 1.74e-4),
        .mars: .init(density: 0.020, pressure: 0.0064, scaleHeight: 11.1, top: 130, soundSpeed: 230, wind: 6, heating: 1.90e-4),
        .titan: .init(density: 5.4, pressure: 1.45, scaleHeight: 20, top: 600, soundSpeed: 195, wind: 40, heating: 1.74e-4),
        .pluto: .init(density: 7e-5, pressure: 1e-5, scaleHeight: 50, top: 300, soundSpeed: 150, wind: 1, heating: 1.74e-4),
        .triton: .init(density: 1.3e-4, pressure: 1.4e-5, scaleHeight: 15, top: 120, soundSpeed: 130, wind: 2, heating: 1.74e-4),
        .jupiter: .init(density: 0.16, pressure: 1, scaleHeight: 27, top: 450, soundSpeed: 1000, wind: 60, heating: 0.66e-4),
        .saturn: .init(density: 0.19, pressure: 1, scaleHeight: 60, top: 900, soundSpeed: 880, wind: 200, heating: 0.66e-4),
        .uranus: .init(density: 0.42, pressure: 1, scaleHeight: 27.7, top: 450, soundSpeed: 730, wind: 100, heating: 0.66e-4),
        .neptune: .init(density: 0.45, pressure: 1, scaleHeight: 20, top: 400, soundSpeed: 760, wind: -200, heating: 0.66e-4)
    ]
}

/// Forces and heat on ISV Meridian's lifting body in air.
public enum Aerodynamics {
    /// Drag areas in m², nose first and belly first.
    static let slimArea = 45.0, broadArea = 1500.0, liftArea = 420.0
    static let noseRadius = 2.5
    /// kPa of dynamic pressure where the airframe starts to suffer.
    public static let pressureLimit = 60.0
    /// MW/m² the heat shield takes for as long as needed.
    public static let heatLimit = 2.0

    /// Drag rate and lift for air moving past the ship. Speeds are in m/s in ship axes and the density is in kg/m³.
    /// The drag rate k gives dv/dt = -k·|v|·v. Lift is an acceleration in m/s² in ship axes.
    static func forces(air v: Vec3, density: Double, mass: Double) -> (drag: Double, lift: Vec3) {
        let speed = v.length
        guard speed > 0.1, density > 0 else { return (0, .zero) }
        let u = v / speed, belly = u.z, side = u.y, area = slimArea + broadArea * belly * belly + broadArea * 0.4 * side * side, drag = 0.5 * density * area / mass
        // The hull pushes the air down when the nose is above the flow. Lift stays under half the drag at worst.
        let across = Vec3(0, 0, 1) - belly * u, most = 0.5 * drag * speed * speed
        let wanted = -0.5 * density * speed * speed * liftArea * 2 * belly * u.x / mass
        return (drag, across * wanted.clamped(-most, most))
    }

    /// Stagnation heating in MW/m²: q = k·√(ρ/R)·v³, after Sutton and Graves.
    public static func heating(density: Double, speed: Double, constant: Double) -> Double { constant * sqrt(density / noseRadius) * speed * speed * speed / 1e6 }
    /// Skin temperature in kelvin where the heat radiates away as fast as it arrives.
    public static func skinTemperature(heating: Double) -> Double { pow(max(heating, 0) * 1e6 / (0.85 * Astro.stefanBoltzmann), 0.25) }
}
