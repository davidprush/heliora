import simd
import XCTest
@testable import HelioraCore

final class FlightTests: XCTestCase {
    private func run(_ sim: Simulation, seconds: Double, step: Double = 1 / 60) { var left = seconds; while left > 0 { sim.step(realSeconds: min(step, left)); left -= step } }

    func testShipBudgetMatchesItsSheet() {
        let s = ShipSpecification()
        XCTAssertEqual(s.deltaV(propellant: s.propellantCapacity), 1497, accuracy: 1)
        XCTAssertEqual(s.acceleration(propellant: s.propellantCapacity) / Astro.standardGravity, 0.42, accuracy: 0.005)
        XCTAssertEqual(s.jetPower / 1e12, 2.69, accuracy: 0.02)
        let used = s.propellant(forDeltaV: 100, from: s.propellantCapacity)
        XCTAssertEqual(s.deltaV(propellant: s.propellantCapacity) - s.deltaV(propellant: s.propellantCapacity - used), 100, accuracy: 1e-6)
    }
    func testStartsInAStableOrbit() {
        let sim = Simulation()
        XCTAssertEqual(sim.altitude, 412, accuracy: 1); XCTAssertEqual(sim.orbit.eccentricity, 0, accuracy: 1e-6)
        sim.requestedWarp = 100
        run(sim, seconds: 60)
        XCTAssertEqual(sim.altitude, 412, accuracy: 3); XCTAssertEqual(sim.ship.propellant, sim.specification.propellantCapacity, accuracy: 1)
    }
    func testThrustObeysNewtonAndTheRocketEquation() {
        let sim = Simulation()
        sim.place(at: .sol, altitude: 3 * Astro.au, refuel: true)
        sim.setAttitude(.looking(along: ManeuverNode.frame(sim.ship.local).prograde, up: [0, 0, 1])); sim.hold = .stabilize
        let v0 = sim.ship.local.velocity, m0 = sim.specification.wetMass
        sim.setThrottle(1)
        run(sim, seconds: 30)
        let gained = (sim.ship.local.velocity - v0).length, used = sim.specification.propellantCapacity - sim.ship.propellant
        XCTAssertEqual(used, sim.specification.massFlow * 30, accuracy: 0.5)
        XCTAssertEqual(gained, sim.specification.exhaustVelocity * log(m0 / (m0 - used)), accuracy: 2e-3)
        XCTAssertGreaterThan(sim.properAcceleration / Astro.standardGravity, 0.41)
    }
    func testEmptyTanksStopTheDrive() {
        let sim = Simulation()
        var save = sim.saved
        save.ship.propellant = 20
        sim.restore(save); sim.setThrottle(1)
        run(sim, seconds: 10)
        XCTAssertEqual(sim.ship.propellant, 0, accuracy: 1e-9); XCTAssertEqual(sim.ship.throttle, 0)
        XCTAssertTrue(sim.drainEvents().contains(.propellantDepleted))
        sim.refuel()
        XCTAssertEqual(sim.deltaVRemaining, 1497, accuracy: 1)
    }
    func testAttitudeHoldsReachTheirDirection() {
        let sim = Simulation()
        for (hold, want) in [(AttitudeHold.retrograde, { (s: Simulation) in -ManeuverNode.frame(s.ship.local).prograde }), (.normal, { ManeuverNode.frame($0.ship.local).normal }), (.radialOut, { $0.ship.local.position.normalizedOrZero })] {
            sim.hold = hold
            run(sim, seconds: 40)
            XCTAssertGreaterThan(sim.ship.forward.dot(want(sim)), 0.999, hold.title)
        }
    }
    func testRotationInputTurnsTheShipAndSASStopsIt() {
        let sim = Simulation(), start = sim.ship.forward
        sim.hold = .free; sim.input = FlightInput(rotation: [0, 0, 1])
        run(sim, seconds: 2)
        XCTAssertLessThan(sim.ship.forward.dot(start), 0.95); XCTAssertGreaterThan(sim.ship.angularVelocity.length, 0.05)
        sim.input = FlightInput(); sim.hold = .stabilize
        run(sim, seconds: 8)
        XCTAssertLessThan(sim.ship.angularVelocity.length, 1e-3)
        XCTAssertEqual(sim.ship.attitude.length, 1, accuracy: 1e-9)
    }
    func testNodeBurnReachesThePlannedOrbit() {
        let sim = Simulation(), node = ManeuverNode(time: sim.time + 900, prograde: 0.8)
        let want = sim.orbitAfterNode(node)
        sim.plan(node); sim.executeNode(); sim.requestedWarp = 100
        for _ in 0..<20_000 where sim.node != nil { sim.step(realSeconds: 1 / 60) }
        XCTAssertNil(sim.node)
        XCTAssertEqual(sim.orbit.apoapsis, want.apoapsis, accuracy: want.apoapsis * 0.03)
        XCTAssertTrue(sim.drainEvents().contains(.nodeBurnComplete))
    }
    func testTorchTransferArrivesInOrbit() {
        for id in [BodyID.moon, .mars, .jupiter, .phobos, .mimas, .titan, .pluto, .mercury] {
            let sim = Simulation()
            sim.beginTransfer(to: id); sim.requestedWarp = 100_000
            for _ in 0..<60_000 where sim.transfer != nil { sim.step(realSeconds: 1 / 60) }
            XCTAssertNil(sim.transfer, id.name); XCTAssertEqual(sim.ship.reference, id); XCTAssertTrue(sim.orbit.isBound, id.name)
            XCTAssertGreaterThan(sim.orbit.periapsis, Catalog.body(id).radius, id.name); XCTAssertGreaterThan(sim.ship.propellant, 0)
            sim.requestedWarp = 100; run(sim, seconds: 20); XCTAssertEqual(sim.ship.reference, id, "stays")
            XCTAssertTrue(sim.drainEvents().contains(.transferComplete(id)))
        }
    }
    func testWarpIsLimitedNearAPlanetAndFreeInDeepSpace() {
        let sim = Simulation()
        sim.requestedWarp = 1e9
        XCTAssertEqual(sim.requestedWarp, 1_000_000)
        sim.step(realSeconds: 1 / 60)
        XCTAssertLessThan(sim.effectiveWarp, 100_000)
        sim.place(at: .sol, altitude: 5 * Astro.au)
        run(sim, seconds: 1)
        XCTAssertEqual(sim.effectiveWarp, 1_000_000, accuracy: 1)
        XCTAssertEqual(Simulation.warpSteps.first, 1); XCTAssertEqual(Simulation.warpSteps.last, 1_000_000)
    }
    func testHighWarpKeepsTheOrbit() {
        let sim = Simulation()
        sim.requestedWarp = 100_000
        run(sim, seconds: 20)
        XCTAssertEqual(sim.altitude, 412, accuracy: 5); XCTAssertLessThan(sim.orbit.eccentricity, 0.002)
    }
    func testPauseStopsTime() { let sim = Simulation(), t = sim.time; sim.isPaused = true; run(sim, seconds: 1); XCTAssertEqual(sim.time, t) }
    /// Since 1.2.0 the lift engines catch the ship over real ground instead of moving it back to orbit.
    func testFallingToTheGroundIsCaught() {
        let sim = Simulation()
        var save = sim.saved
        save.ship.local.velocity *= 0.6
        sim.restore(save); sim.requestedWarp = 50
        run(sim, seconds: 60)
        XCTAssertGreaterThan(sim.readings.clearance, 0); XCTAssertTrue(sim.orbit.isBound)
        XCTAssertTrue(sim.drainEvents().contains(.hardContact(.earth)))
    }
    func testThermalModelSettlesAtEquilibrium() {
        let ship = ShipSpecification(), goal = ThermalModel.equilibrium(throttle: 1, ship: ship)
        var t = 620.0
        for _ in 0..<4000 { t = ThermalModel.step(temperature: t, throttle: 1, seconds: 5, ship: ship) }
        XCTAssertEqual(t, goal, accuracy: 1); XCTAssertLessThan(goal, ship.maxRadiatorTemperature)
        XCTAssertEqual(ThermalModel.step(temperature: 620, throttle: 1, seconds: 1e9, ship: ship), goal, accuracy: 5)
        XCTAssertEqual(ThermalModel.load(temperature: ship.maxRadiatorTemperature, ship: ship), 1, accuracy: 1e-12)
    }
    func testSaveRestoresTheFlight() throws {
        let sim = Simulation()
        sim.place(at: .mars, altitude: 800); sim.setTarget(.phobos); run(sim, seconds: 2)
        let copy = Simulation()
        copy.restore(try JSONDecoder().decode(SavedFlight.self, from: JSONEncoder().encode(sim.saved)))
        XCTAssertEqual(copy.ship.reference, .mars); XCTAssertEqual(copy.target, .phobos); XCTAssertEqual(copy.time, sim.time)
        XCTAssertLessThan((copy.ship.local.position - sim.ship.local.position).length, 1e-6)
    }
    func testSameInputsGiveTheSameFlight() {
        func fly() -> SavedFlight { let s = Simulation(); s.setThrottle(0.7); s.input = FlightInput(rotation: [0.1, 0.3, -0.2]); run(s, seconds: 5); s.beginTransfer(to: .moon); s.requestedWarp = 1000; run(s, seconds: 5); return s.saved }
        XCTAssertEqual(fly(), fly())
    }
    func testVisitingEveryBody() { let sim = Simulation(); for id in BodyID.allCases { sim.place(at: id, altitude: max(30, Catalog.body(id).radius)); run(sim, seconds: 0.2); XCTAssertEqual(sim.ship.reference, id); XCTAssertTrue(sim.orbit.isBound, id.name) } }
}
