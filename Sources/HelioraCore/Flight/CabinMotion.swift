import Foundation
import simd

/// The crew's head gives a little under thrust, braking and rough air. It moves the view from the pilot's seat by millimetres and changes nothing in the flight.
public struct CabinMotion: Hashable, Sendable {
    /// Metres in ship axes, and a turn in radians about the port and nose axes.
    public private(set) var offset = Vec3.zero
    public private(set) var nod = 0.0, tilt = 0.0
    private var speed = Vec3.zero, clock = 0.0, rough = 0.0
    /// Farthest the eye moves, in metres.
    public static let most = 0.015

    public init() {}
    public var isStill: Bool { offset.length < 1e-6 && abs(nod) < 1e-6 && abs(tilt) < 1e-6 }

    /// Moves on by some seconds. The load is what the crew feels in g along the ship axes, without gravity. The shake runs from 0 to 1.
    public mutating func step(_ dt: Double, load: Vec3, shake: Double) {
        let dt = min(max(dt, 0), 0.05); guard dt > 0 else { return }
        clock += dt; rough += (shake.clamped(0, 1) - rough) * (1 - exp(-3 * dt))
        // The seat pushes back like a soft, well damped spring. Strong loads count for less and less.
        let g = load.length, felt = g > 0 ? load / g * (g / (1 + 0.35 * g)) : .zero, goal = felt * -0.0075, stiff = 8.5
        speed += ((goal - offset) * (stiff * stiff) - speed * (2 * 0.62 * stiff)) * dt
        offset += speed * dt
        if offset.length > CabinMotion.most { offset = offset.normalizedOrZero * CabinMotion.most }
        func wave(_ a: Double, _ b: Double, _ c: Double) -> Double { (sin(clock * a) + 0.6 * sin(clock * b + 1.3) + 0.4 * sin(clock * c + 2.1)) / 2 }
        nod = offset.x * 0.22 + rough * 0.0016 * wave(39, 61, 23); tilt = -offset.y * 0.25 + rough * 0.0013 * wave(33, 53, 19)
    }
    /// The eye with the tremble of rough air, in metres.
    public var eye: Vec3 {
        let k = rough * 0.0014
        return offset + Vec3(0, sin(clock * 47) + 0.5 * sin(clock * 71 + 0.7), sin(clock * 53 + 1.1) + 0.5 * sin(clock * 83)) * (k / 1.5)
    }

    /// What the crew feels: thrust along the nose and the drag of the air.
    public static func load(_ sim: Simulation) -> Vec3 {
        let mass = sim.specification.dryMass + sim.ship.propellant, thrust = sim.driveThrottle * sim.specification.maxThrust / mass / (Astro.standardGravity * 1000), r = sim.readings
        guard r.dynamicPressure > 0.01 else { return Vec3(thrust, 0, 0) }
        let e = EntryReadout(sim), against = sim.ship.attitude.inverse.act(sim.ship.local.velocity).normalizedOrZero
        return Vec3(thrust, 0, 0) - against * e.braking
    }
    /// The shudder close to the speed of sound, 0 to 1.
    public static func buffet(_ sim: Simulation) -> Double { let r = sim.readings; return pow((r.dynamicPressure / 40).clamped(0, 1), 0.5) * exp(-pow((r.mach - 1) / 0.12, 2)) }
    /// How rough the ride is: the torch hums, thick fast air shakes, and most of all near the speed of sound.
    public static func shake(_ sim: Simulation) -> Double {
        let r = sim.readings, air = pow((r.dynamicPressure / 40).clamped(0, 1), 0.6), near = exp(-pow((r.mach - 1) / 0.12, 2))
        return (sim.driveThrottle * 0.16 + air * (0.65 + 0.35 * near)).clamped(0, 1)
    }
}
