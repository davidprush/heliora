import Foundation
import simd

public enum AutopilotPhase: String, Codable, Sendable {
    case departure, cruise, insertion
    public var title: String {
        switch self {
        case .departure: "Leaving gravity well"
        case .cruise: "Torch transfer"
        case .insertion: "Orbit insertion"
        }
    }
}

/// Continuous-thrust flight to a parking orbit around another body.
///
/// Guidance steers on the predicted miss (zero-effort miss and velocity). For a trip from rest to rest this makes the
/// thrust fall in a straight line through zero at the midpoint, which is where the ship flips.
public struct TorchTransfer: Codable, Hashable, Sendable {
    public var target: BodyID
    public var departure: SimulationTime
    public var arrival: SimulationTime
    public var parkingRadius: Double
    public var phase = AutopilotPhase.departure
    /// Unit offset from the target's centre to the arrival point.
    public var approach: Vec3
    public var estimatedDeltaV: Double
    public var initialRange: Double

    /// A circular orbit wide enough that the torch easily overpowers local gravity.
    public static func parkingRadius(for id: BodyID, acceleration: Double) -> Double {
        let body = Catalog.body(id)
        let gentle = sqrt(body.mu / (0.12 * acceleration))
        let soi = Ephemeris.sphereOfInfluence[Catalog.position(of: id)]
        return max(body.radius * 3, min(gentle, soi * 0.5))
    }

    /// Flight time for a straight-line distance, limited by thrust and by the share of the budget that may be spent.
    public static func flightTime(distance: Double, acceleration: Double, deltaVLimit: Double) -> Double {
        max(sqrt(6 * distance / (0.82 * acceleration)), 3 * distance / deltaVLimit, 600)
    }

    public static func plan(from position: Vec3, target: BodyID, at time: SimulationTime, ship: ShipSpecification, propellant: Double) -> TorchTransfer {
        let a = ship.acceleration(propellant: propellant), limit = ship.deltaV(propellant: propellant) * 0.62
        let radius = parkingRadius(for: target, acceleration: a)
        var T = 0.0, d = 0.0, approach = Vec3(1, 0, 0)
        for _ in 0..<12 {
            let end = Ephemeris.state(of: target, at: time + T)
            // Arrive on the near side of the target so the path never crosses it.
            approach = (position - end.position).normalizedOrZero
            d = (end.position + approach * radius - position).length
            T = flightTime(distance: d, acceleration: a, deltaVLimit: limit)
        }
        return TorchTransfer(target: target, departure: time, arrival: time + T, parkingRadius: radius, approach: approach, estimatedDeltaV: 3 * d / T, initialRange: d)
    }

    /// Where the ship should be and how fast it should move when it arrives.
    public func goal() -> StateVector {
        let body = Ephemeris.state(of: target, at: arrival)
        let speed = sqrt(Catalog.body(target).mu / parkingRadius)
        return StateVector(position: body.position + approach * parkingRadius, velocity: body.velocity + orbitDirection * speed)
    }
    public var orbitDirection: Vec3 {
        let d = Vec3(0, 0, 1).cross(approach)
        return d.length > 1e-6 ? d.normalizedOrZero : approach.anyPerpendicular
    }

    /// Thrust acceleration wanted now, in km/s².
    public func command(state: StateVector, gravity: Vec3, at time: SimulationTime) -> Vec3 {
        let left = max(arrival - time, 1), g = goal()
        let miss = g.position - state.position - state.velocity * left, slip = g.velocity - state.velocity
        return 6 / (left * left) * miss - 2 / left * slip - gravity
    }
}
