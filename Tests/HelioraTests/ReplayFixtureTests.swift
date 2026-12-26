import HelioraCore
import XCTest

/// A flight recorded by Heliora 1.3.0. Later versions must fly it again to the last bit.
final class ReplayFixtureTests: XCTestCase {
    private var file: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/flight-1.3.0.json") }

    /// Writes the fixture. It ran once, on the 1.3.0 engine, and is kept to show how the flight was made.
    func testWriteFixture() throws {
        guard ProcessInfo.processInfo.environment["HELIORA_WRITE_FIXTURE"] == "1" else { throw XCTSkip("Only the 1.3.0 engine writes this file") }
        let sim = Simulation()
        sim.startRecording()
        func fly(_ n: Int, _ dt: Double = 0.05) { for _ in 0..<n { sim.step(realSeconds: dt) } }
        sim.submit(.steer(FlightInput(rotation: Vec3(0.2, -0.4, 0.1)))); fly(40)
        sim.submit(.steer(FlightInput(translation: Vec3(0, 1, 0)))); fly(20)
        sim.submit(.steer(FlightInput())); sim.issue(.hold(.prograde)); fly(80); sim.issue(.throttle(0.3)); fly(60); sim.issue(.throttle(0))
        sim.issue(.plan(ManeuverNode(time: sim.time + 900, prograde: 0.35, normal: 0.12, radial: -0.08))); sim.issue(.executeNode); sim.issue(.warp(50)); fly(700)
        sim.issue(.warp(1000)); fly(100); sim.issue(.transfer(.moon)); fly(1400)
        sim.issue(.placeOver(.moon, SurfacePoint(Vec3(0.6, 0.6, 0.2).normalizedOrZero), height: 1.5)); sim.issue(.warp(1)); fly(60); sim.issue(.land(nil)); fly(500)
        sim.issue(.place(.jupiter, altitude: 400_000)); sim.issue(.warp(1000)); fly(300)
        let r = try XCTUnwrap(sim.stopRecording())
        XCTAssertTrue(r.verify())
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let e = JSONEncoder(); e.outputFormatting = .sortedKeys
        try e.encode(r).write(to: file)
    }

    func testA130RecordingReplaysIdentically() throws {
        let r = try JSONDecoder().decode(FlightRecording.self, from: Data(contentsOf: file))
        XCTAssertGreaterThan(r.commands.count, 15)
        let end = r.replay().snapshot
        XCTAssertEqual(end.digest, r.finalDigest, "This version must fly a 1.3.0 recording to exactly the same state")
        XCTAssertEqual(r.replay().snapshot, end)
    }
}
