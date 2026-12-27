import Foundation

/// What the air does to a ship that falls through it, worked out from its speed and the air around it.
public struct EntryReadout: Hashable, Sendable {
    public enum Regime: String, Sendable {
        case none, thin, hypersonic, supersonic, transonic, subsonic
        public var title: String { switch self { case .none: "No air"; case .thin: "Upper air"; case .hypersonic: "Hypersonic"; case .supersonic: "Supersonic"; case .transonic: "Transonic"; case .subsonic: "Subsonic" } }
    }
    public var regime = Regime.none
    public var mach = 0.0
    /// kPa and MW/m².
    public var pressure = 0.0, heating = 0.0
    /// Heat shield where it glows as strongly as it is heated, and the gas behind the shock, both in kelvin.
    public var wall = 0.0, gas = 0.0
    /// Half angle of the shock cone in degrees, 90 below the speed of sound.
    public var cone = 90.0
    /// Pull of the air on the ship in g.
    public var braking = 0.0

    public init() {}
    /// The ship as it flies now.
    public init(_ sim: Simulation) {
        let v = sim.ship.attitude.inverse.act(sim.ship.local.velocity).normalizedOrZero
        self.init(readings: sim.readings, mass: sim.specification.dryMass + sim.ship.propellant, around: sim.ship.reference, broadside: min(1, v.z * v.z + 0.4 * v.y * v.y))
    }
    public init(readings r: SurfaceReadings, mass: Double, around id: BodyID, broadside: Double = 0.41) {
        guard r.airDensity > 1e-9, r.mach > 0 else { return }
        mach = r.mach; pressure = r.dynamicPressure; heating = r.heating
        regime = r.airDensity < 1e-7 ? .thin : mach > 5 ? .hypersonic : mach > 1.2 ? .supersonic : mach > 0.8 ? .transonic : .subsonic
        wall = max(EntryReadout.air(id), Aerodynamics.skinTemperature(heating: heating))
        gas = EntryReadout.shockLayer(mach: mach, air: EntryReadout.air(id))
        cone = EntryReadout.cone(mach: mach)
        braking = r.dynamicPressure * 1000 * Aerodynamics.dragArea(broadside: broadside) / mass / (Astro.standardGravity * 1000)
    }

    /// Mach's rule: sin of the half angle is one over the Mach number.
    public static func cone(mach: Double) -> Double { mach <= 1 ? 90 : asin(1 / mach).degrees }
    /// Heat behind the shock. Above some 4,000 K the energy goes into breaking up molecules, so the ideal rule is bent down.
    public static func shockLayer(mach: Double, air: Double) -> Double { let ideal = air * (1 + 0.2 * mach * mach); return ideal / (1 + ideal / 16_000) }
    /// Typical temperature of the upper air in kelvin.
    static func air(_ id: BodyID) -> Double { switch id { case .venus: 230; case .mars: 170; case .titan: 160; case .jupiter, .saturn: 160; case .uranus, .neptune: 80; case .pluto, .triton: 60; default: 220 } }
}

extension Aerodynamics {
    /// Drag area in m² with the belly turned into the flow. The share is the squared sine of that angle.
    public static func dragArea(broadside share: Double) -> Double { slimArea + broadArea * share }
    /// Mass on every square metre of drag area in kg/m² with the nose held above the flow.
    public static func loading(mass: Double, angle: Double) -> Double { mass / dragArea(broadside: pow(sin(angle.radians), 2)) }
}
