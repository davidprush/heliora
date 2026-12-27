import HelioraCore
import XCTest

/// Flights recorded by Heliora 1.5.0: the pull of the bulge, sunlight on the ship and on a sail, and a burn. Later versions must fly them again to the last bit.
final class ReplayFixture150Tests: XCTestCase {
    private var file: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/flight-1.5.0.json") }

    /// Writes the fixture. It ran once, on the 1.5.0 engine, and is kept to show how the flight was made.
    func testWriteFixture() throws {
        guard ProcessInfo.processInfo.environment["HELIORA_WRITE_FIXTURE_150"] == "1" else { throw XCTSkip("Only the 1.5.0 engine writes this file") }
        let sim = Simulation()
        sim.startRecording()
        func fly(_ n: Int, _ dt: Double = 0.05) { for _ in 0..<n { sim.step(realSeconds: dt) } }
        sim.issue(.perturbations(Perturbations(oblateness: true, sunlight: true, ship: CraftSurface(areaToMass: 3, reflectivity: 1.5), probe: CraftSurface(areaToMass: 40, reflectivity: 1.9))))
        for o in [try XCTUnwrap(DriftOrbit.sunSynchronous(around: .earth, altitude: 720, solarTime: 10.5, at: sim.time)), DriftOrbit.molniya(over: 90, at: sim.time), DriftOrbit.throughShadow(around: .earth, radius: 20_000, tilt: 6, at: sim.time)] {
            sim.issue(.warp(1)); sim.issue(.placeInOrbit(.earth, o)); sim.issue(.launchProbe(.prograde, speed: 0)); sim.issue(.warp(1000)); fly(400)
        }
        // A burn on the board, flown by the autopilot while the small forces act.
        sim.issue(.warp(50)); sim.issue(.plan(ManeuverNode(time: sim.time + 900, prograde: 0.25, normal: -0.10, radial: 0.05))); sim.issue(.executeNode); fly(700)
        // The bulge alone, low over Jupiter.
        sim.issue(.perturbations(Perturbations(oblateness: true)))
        sim.issue(.placeInOrbit(.jupiter, OrbitDrift.state(OrbitalElements(semiMajorAxis: 140_000, eccentricity: 0.25, inclination: 0.6, ascendingNode: 2.2, argumentOfPeriapsis: 1.2, trueAnomaly: 5.4, mu: Catalog.body(.jupiter).mu), around: Catalog.body(.jupiter))))
        sim.issue(.warp(1000)); fly(300)
        let r = try XCTUnwrap(sim.stopRecording())
        XCTAssertTrue(r.verify())
        let e = JSONEncoder(); e.outputFormatting = .sortedKeys
        try e.encode(r).write(to: file)
    }

    func testA150RecordingReplaysIdentically() throws {
        let r = try JSONDecoder().decode(FlightRecording.self, from: Data(contentsOf: file))
        XCTAssertGreaterThan(r.commands.count, 10)
        XCTAssertEqual(r.replay().snapshot.digest, r.finalDigest, "This version must fly a 1.5.0 recording to exactly the same state")
    }
}
