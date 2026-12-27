import Foundation
import simd

/// A page that a screen of the flight deck can show.
public enum CockpitPage: String, CaseIterable, Codable, Hashable, Sendable {
    case orbit, attitude, propulsion, thermal, machine
    public var title: String { switch self { case .orbit: "Orbit"; case .attitude: "Attitude"; case .propulsion: "Propulsion"; case .thermal: "Thermal-Atmo"; case .machine: "MLX Telemetry" } }
    /// Port, middle and starboard at the start.
    public static let standard: [CockpitPage] = [.attitude, .orbit, .propulsion]
    /// The pages after one screen moves on to the next page that no other screen shows.
    public static func cycled(_ pages: [CockpitPage], screen i: Int) -> [CockpitPage] {
        guard pages.indices.contains(i) else { return pages }
        var out = pages, k = allCases.firstIndex(of: pages[i])!
        repeat { k = (k + 1) % allCases.count } while pages.enumerated().contains { $0.offset != i && $0.element == allCases[k] }
        out[i] = allCases[k]; return out
    }
}
/// Readings of Metal and MLX for the flight deck.
public struct CockpitMachine: Hashable, Sendable {
    public var engine = "Swift CPU", framesPerSecond = 0.0, frame = 0.0, step = 0.0, particles = 0, solver = 0.0, trips = 0, bodies = 0
    /// Bytes held by Metal and MLX.
    public var metal = 0, mlx = 0
    /// GPU time of the last frames in milliseconds, oldest first.
    public var history: [Float] = []
    public init() {}
}

/// What the screens of the flight deck show. It is worked out from the simulation and changes nothing in it.
public struct CockpitState: Hashable, Sendable {
    // Attitude. Directions are in ship axes: x to the nose, y to port, z up.
    public var up = Vec3(0, 0, 1), north = Vec3(1, 0, 0), east = Vec3(0, -1, 0)
    public var prograde = Vec3(1, 0, 0), target = Vec3(1, 0, 0), sun = Vec3(0, 0, 1)
    /// Degrees from north through east, over the horizon, and to starboard.
    public var heading = 0.0, pitch = 0.0, roll = 0.0
    /// Turn rates in degrees a second about the nose, port and dorsal axes.
    public var rates = Vec3.zero

    // Orbit
    public var reference = BodyID.earth, goal = BodyID.moon
    public var bodyRadius = 0.0, radius = 0.0, trueAnomaly = 0.0
    /// Heights in km. The highest point is infinite on a way out.
    public var altitude = 0.0, periapsis = 0.0, apoapsis = 0.0
    public var eccentricity = 0.0, inclination = 0.0, period = 0.0, speed = 0.0, range = 0.0

    // Drive and heat
    public var throttle = 0.0, propellant = 1.0, deltaV = 0.0, thrust = 0.0, temperature = 0.0, heatLoad = 0.0, temperatureLimit = 1900.0
    public var acceleration = 0.0, sunlight = 1.0

    // Ground and air
    public var isLow = false, clearance = Double.infinity, verticalSpeed = 0.0, groundSpeed = 0.0, mach = 0.0, heating = 0.0, pressure = 0.0
    public var seconds = 0.0
    public var entry = EntryReadout(), station: SurfaceStation?

    /// The pages on the port, middle and starboard screens.
    public var pages = CockpitPage.standard
    public var machine = CockpitMachine()

    public init() {}
    public init(_ sim: Simulation) {
        let q = sim.ship.attitude.inverse, away = sim.ship.local.position, zenith = away.normalizedOrZero, body = Catalog.body(sim.ship.reference), flat = body.pole - zenith * body.pole.dot(zenith), n = flat.length > 1e-6 ? flat.normalizedOrZero : zenith.anyPerpendicular
        up = q.act(zenith); north = q.act(n); east = q.act(n.cross(zenith)); let r = sim.readings
        prograde = q.act(sim.ship.local.velocity).normalizedOrZero
        let arm = sim.ephemeris[sim.target].position - sim.shipState.position
        target = q.act(arm).normalizedOrZero; range = arm.length; sun = q.act(sim.shipState.position * -1).normalizedOrZero
        pitch = asin(up.x.clamped(-1, 1)).degrees
        heading = (atan2(east.x, north.x).degrees + 360).truncatingRemainder(dividingBy: 360)
        roll = atan2(up.y, up.z).degrees
        rates = sim.ship.angularVelocity * (180 / .pi)
        let o = sim.orbit
        reference = sim.ship.reference; goal = sim.target; bodyRadius = body.radius; radius = away.length; trueAnomaly = o.trueAnomaly; altitude = sim.altitude
        periapsis = o.periapsis - body.radius; apoapsis = o.apoapsis - body.radius; eccentricity = o.eccentricity; inclination = o.inclination.degrees; period = o.period; speed = sim.ship.local.velocity.length
        throttle = sim.driveThrottle; propellant = (sim.ship.propellant / sim.specification.propellantCapacity).clamped(0, 1); deltaV = sim.deltaVRemaining; thrust = throttle * sim.specification.maxThrust
        temperature = sim.ship.radiatorTemperature; heatLoad = sim.radiatorLoad; temperatureLimit = sim.specification.maxRadiatorTemperature; acceleration = thrust / (sim.specification.dryMass + sim.ship.propellant)
        sunlight = Eclipse.sunlight(at: sim.shipState.position, in: sim.ephemeris).view.share
        isLow = r.regime != .space; clearance = r.clearance; verticalSpeed = r.verticalSpeed; groundSpeed = r.groundSpeed; mach = r.mach; heating = r.heating; pressure = r.dynamicPressure
        seconds = sim.time.seconds
        entry = EntryReadout(sim)
        if r.regime == .landed { station = SurfaceStation(sim.ship.reference, at: r.point.direction, time: sim.time, sky: sim.ephemeris) }
    }

    /// Points of the orbit in its own plane, in km, with the closest point on the right. An open path stops far out.
    public func path(points: Int = 96) -> [SIMD2<Double>] {
        let e = eccentricity, p = (periapsis + bodyRadius) * (1 + e), most = e < 1 ? .pi : acos(-1 / e) * 0.93
        return (0...points).map { let a = -most + 2 * most * Double($0) / Double(points), r = p / (1 + e * cos(a)); return SIMD2(r * cos(a), r * sin(a)) }
    }
    public var place: SIMD2<Double> { SIMD2(radius * cos(trueAnomaly), radius * sin(trueAnomaly)) }
}
