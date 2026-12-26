import Foundation
import simd

/// The cheapest coast and the torch side by side for one pair of planets.
public struct TripComparison: Sendable {
    public struct Side: Sendable {
        /// The burns at both ends in km/s, the time under way in seconds, and the waiting time before it.
        public var departureBurn, arrivalBurn, time, wait: Double
        /// Top speed around the Sun in km/s.
        public var peakSpeed: Double
        /// Propellant as a share of the ship's mass at the start.
        public var massFraction: Double
        /// Longest time in which the drive burns, in seconds.
        public var burnTime: Double
        public var total: Double { departureBurn + arrivalBurn }
        public var isAffordable: Bool
    }
    public var origin, destination: BodyID
    /// Textbook figures for round orbits in one plane.
    public var ideal: HohmannTransfer
    /// The real window nearest to it.
    public var hohmannPlan: VoyagePlan
    public var hohmann, torch: Side
    /// Speed gained before the flip, in km/s, and the mean push along the way in units of g.
    public var flipSpeed, torchAcceleration: Double
    public var timeSaved: Double { hohmann.wait + hohmann.time - torch.time }

    public init?(from a: BodyID, to b: BodyID, after now: SimulationTime, ship: ShipSpecification, propellant: Double, parking: Double? = nil) {
        guard a != b, VoyagePlan.places.contains(a), VoyagePlan.places.contains(b) else { return nil }
        let chart = Porkchop.window(from: a, to: b, after: now, columns: 72, rows: 72, parking: parking)
        guard var plan = chart.bestPlan, let k = chart.best, let cell = chart[k.column, k.row], let leg = plan.leg(0) else { return nil }
        plan.kind = .hohmann
        origin = a; destination = b; hohmannPlan = plan
        ideal = HohmannTransfer(from: Catalog.body(a).semiMajorAxis, to: Catalog.body(b).semiMajorAxis, mu: Astro.sunMu)
        let mass = ship.dryMass + propellant, limit = ship.deltaV(propellant: propellant)
        func share(_ dv: Double) -> Double { ship.propellant(forDeltaV: dv, from: propellant) / mass }
        let coast = (0..<60).map { leg.state(at: leg.departure + (leg.arrival - leg.departure) * Double($0) / 59).velocity.length }.max() ?? 0
        hohmann = Side(departureBurn: cell.departureBurn, arrivalBurn: cell.arrivalBurn, time: plan.duration, wait: plan.departure - now, peakSpeed: coast, massFraction: share(cell.total), burnTime: ship.burnTime(forDeltaV: cell.total, from: propellant), isAffordable: cell.total < limit)

        let fast = TransferPlanner.torch(from: a, to: b, departure: now, ship: ship, propellant: propellant), n = fast.path.count, dt = fast.timeOfFlight / Double(n - 1)
        let speeds = (1..<n).map { (fast.path[$0] - fast.path[$0 - 1]).length / dt }
        torch = Side(departureBurn: fast.departureDeltaV, arrivalBurn: fast.arrivalDeltaV, time: fast.timeOfFlight, wait: 0, peakSpeed: speeds.max() ?? 0, massFraction: share(fast.total), burnTime: fast.timeOfFlight, isAffordable: fast.total < limit)
        flipSpeed = fast.departureDeltaV
        torchAcceleration = fast.total / fast.timeOfFlight / Astro.standardGravity
    }
}
