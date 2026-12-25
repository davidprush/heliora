import Foundation
import simd

public enum StagingError: Error, Equatable, CustomStringConvertible {
    case elsewhere(BodyID), notInOrbit, sameBody
    public var description: String {
        switch self {
        case .elsewhere(let id): "The ship is at \(id.name). Choose it as the origin first."
        case .notInOrbit: "The ship needs a closed orbit around the origin first."
        case .sameBody: "Choose two different bodies."
        }
    }
}

extension TransferPlanner {
    /// Turns a ballistic plan into a burn for the ship's present orbit.
    ///
    /// The burn sits where the escape path leaves in the planned direction. The sideways part of the departure is
    /// added to the same burn, so a small course correction may still be needed on the way.
    public static func stagedNode(for plan: TransferPlan, simulation sim: Simulation) throws -> ManeuverNode {
        guard plan.origin != plan.destination else { throw StagingError.sameBody }
        guard sim.ship.reference == plan.origin else { throw StagingError.elsewhere(sim.ship.reference) }
        let orbit = sim.orbit
        guard orbit.isBound else { throw StagingError.notInOrbit }
        let mu = Catalog.body(plan.origin).mu, normal = sim.ship.local.position.cross(sim.ship.local.velocity).normalizedOrZero
        let start = max(plan.departure.seconds, sim.time.seconds + 120), first = SimulationTime(seconds: start)

        var direction: Vec3, sideways = 0.0
        if plan.frame == plan.origin {
            // Climbing to a moon: burn on the far side from where the moon will be.
            let meet = Ephemeris.state(of: plan.destination, at: plan.arrival).position - Ephemeris.state(of: plan.origin, at: plan.arrival).position
            direction = -(meet - meet.dot(normal) * normal).normalizedOrZero
        } else {
            guard let el = plan.elements else { throw StagingError.notInOrbit }
            let origin = Ephemeris.state(of: plan.origin, at: plan.departure) - Ephemeris.state(of: plan.frame, at: plan.departure)
            let excess = el.state.velocity - origin.velocity, flat = excess - excess.dot(normal) * normal
            let r = orbit.semiMajorAxis, e = 1 + r * excess.lengthSquared / mu
            // The outgoing asymptote lies this far past the burn point.
            let turn = acos((-1 / e).clamped(-1, 1))
            direction = simd_quatd(angle: -turn, axis: normal).act(flat.normalizedOrZero)
            sideways = excess.dot(normal)
        }
        let at = Kepler.propagate(sim.ship.local, mu: mu, seconds: first - sim.time)
        let now = OrbitalElements(state: at, mu: mu), (p, q) = now.basis
        let wanted = atan2(direction.dot(q), direction.dot(p)).wrappedAngle
        var there = now
        there.trueAnomaly = wanted
        let wait = (there.meanAnomaly - now.meanAnomaly).wrappedAngle / (2 * .pi) * now.period
        return ManeuverNode(time: first + wait, prograde: plan.departureDeltaV, normal: sideways)
    }
}
