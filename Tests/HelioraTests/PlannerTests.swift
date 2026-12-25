import simd
import XCTest
@testable import HelioraCore

final class PlannerTests: XCTestCase {
    func testBallisticMarsWindowIsRealistic() throws {
        let p = try XCTUnwrap(TransferPlanner.bestBallistic(from: .earth, to: .mars, after: .campaignStart))
        XCTAssertGreaterThanOrEqual(p.departure, .campaignStart)
        XCTAssertGreaterThan(p.total, 5.0); XCTAssertLessThan(p.total, 7.5)
        XCTAssertGreaterThan(p.timeOfFlight / Astro.day, 120); XCTAssertLessThan(p.timeOfFlight / Astro.day, 420)
        let target = Ephemeris.state(of: .mars, at: p.arrival).position
        XCTAssertLessThan((p.path.last! - target).length, 1000)
        XCTAssertEqual(p.departureDeltaV + p.arrivalDeltaV, p.total)
    }
    func testEveryPairOfPlanetsHasAPlan() {
        for a in BodyID.planets { for b in [BodyID.venus, .saturn, .pluto] where a != b { XCTAssertNotNil(TransferPlanner.bestBallistic(from: a, to: b, after: .campaignStart), "\(a) \(b)") } }
    }
    func testMoonTripUsesThePlanetsFrame() throws {
        XCTAssertEqual(TransferPlanner.commonFrame(.earth, .moon), .earth)
        XCTAssertEqual(TransferPlanner.commonFrame(.io, .callisto), .jupiter)
        XCTAssertEqual(TransferPlanner.commonFrame(.moon, .mars), .sol)
        let p = try XCTUnwrap(TransferPlanner.bestBallistic(from: .earth, to: .moon, after: .campaignStart))
        XCTAssertEqual(p.total, 4.0, accuracy: 0.6); XCTAssertEqual(p.timeOfFlight / Astro.day, 5, accuracy: 2.5)
    }
    func testTorchPlanFlipsInTheMiddle() throws {
        let ship = ShipSpecification(), p = TransferPlanner.torch(from: .earth, to: .mars, departure: .campaignStart, ship: ship, propellant: ship.propellantCapacity)
        let flip = Double(try XCTUnwrap(p.flipIndex)) / Double(p.path.count)
        XCTAssertGreaterThan(flip, 0.3); XCTAssertLessThan(flip, 0.7)
        XCTAssertLessThan(p.total, ship.deltaV(propellant: ship.propellantCapacity)); XCTAssertLessThan(p.timeOfFlight / Astro.day, 40)
    }
    func testNodeFrameIsRightHanded() {
        let s = StateVector(position: [7000, 0, 0], velocity: [0, 7.5, 0]), f = ManeuverNode.frame(s)
        XCTAssertLessThan((f.prograde - [0, 1, 0]).length, 1e-12); XCTAssertLessThan((f.normal - [0, 0, 1]).length, 1e-12); XCTAssertLessThan((f.radial - [1, 0, 0]).length, 1e-12)
        XCTAssertEqual(ManeuverNode(time: .campaignStart, prograde: 3, normal: 0, radial: 4).deltaV, 5, accuracy: 1e-12)
    }
    func testStagedDepartureReachesThePlannedExcessSpeed() throws {
        let sim = Simulation(), plan = try XCTUnwrap(TransferPlanner.bestBallistic(from: .earth, to: .mars, after: sim.time)), node = try TransferPlanner.stagedNode(for: plan, simulation: sim)
        XCTAssertEqual(node.time.seconds, plan.departure.seconds, accuracy: 2 * sim.orbit.period)
        let after = sim.orbitAfterNode(node)
        XCTAssertFalse(after.isBound)
        XCTAssertEqual(sqrt(after.mu / -after.semiMajorAxis), plan.departureExcess, accuracy: 0.15)
    }
    func testStagingNeedsTheRightPlanet() throws {
        let sim = Simulation(), plan = try XCTUnwrap(TransferPlanner.ballistic(from: .mars, to: .earth, departure: sim.time + 200 * Astro.day, flight: 250 * Astro.day))
        XCTAssertThrowsError(try TransferPlanner.stagedNode(for: plan, simulation: sim))
    }
}
