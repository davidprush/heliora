import HelioraCore
import XCTest

/// A flight recorded by Heliora 1.6.0, with everything a flight can hold: small forces, probes, a docking and a landing approach. Later versions must fly it again to the last bit.
final class ReplayFixture160Tests: XCTestCase {
    private var file: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/flight-1.6.0.json") }

    /// Writes the fixture. It ran once, on the 1.6.0 engine, and is kept to show how the flight was made.
    func testWriteFixture() throws {
        guard ProcessInfo.processInfo.environment["HELIORA_WRITE_FIXTURE_160"] == "1" else { throw XCTSkip("Only the 1.6.0 engine writes this file") }
        let sim = Simulation()
        sim.startRecording()
        func fly(_ n: Int, _ dt: Double = 0.05) { for _ in 0..<n { sim.step(realSeconds: dt) } }
        // The bulge and sunlight on a sail over the Earth, then a burn.
        sim.issue(.perturbations(Perturbations(oblateness: true, sunlight: true, ship: CraftSurface(areaToMass: 1, reflectivity: 1.4), probe: CraftSurface(areaToMass: 40, reflectivity: 1.9))))
        sim.issue(.placeInOrbit(.earth, DriftOrbit.throughShadow(around: .earth, radius: 20_000, tilt: 6, at: sim.time))); sim.issue(.launchProbe(.prograde, speed: 0)); sim.issue(.warp(1000)); fly(300)
        sim.issue(.warp(50)); sim.issue(.plan(ManeuverNode(time: sim.time + 900, prograde: 0.3, normal: 0.08, radial: 0.02))); sim.issue(.executeNode); fly(600)
        // Docking at the station over the Moon.
        sim.issue(.warp(1)); sim.issue(.placeAtStation(.seleneGateway, distance: 0.06)); sim.issue(.dock(true))
        for _ in 0..<9000 where sim.docking?.phase != .hard { sim.step(realSeconds: 0.05) }
        XCTAssertTrue(sim.isDocked)
        fly(20); sim.issue(.undock); fly(200)
        // Low over Titan, through its air.
        sim.issue(.perturbations(.standard)); sim.issue(.placeOver(.titan, SurfacePoint(latitude: 68, longitude: 50), height: 30)); fly(600)
        let r = try XCTUnwrap(sim.stopRecording())
        XCTAssertTrue(r.verify())
        let e = JSONEncoder(); e.outputFormatting = .sortedKeys
        try e.encode(r).write(to: file)
    }

    func testA160RecordingReplaysIdentically() throws {
        let r = try JSONDecoder().decode(FlightRecording.self, from: Data(contentsOf: file))
        XCTAssertGreaterThan(r.commands.count, 10)
        XCTAssertEqual(r.replay().snapshot.digest, r.finalDigest, "This version must fly a 1.6.0 recording to exactly the same state")
    }
}
