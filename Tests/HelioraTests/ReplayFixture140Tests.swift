import HelioraCore
import XCTest

/// Flights recorded by Heliora 1.4.0: probes, a docking and a voyage. Later versions must fly them again to the last bit.
final class ReplayFixture140Tests: XCTestCase {
    private var file: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/flight-1.4.0.json") }

    /// Writes the fixture. It ran once, on the 1.4.0 engine, and is kept to show how the flight was made.
    func testWriteFixture() throws {
        guard ProcessInfo.processInfo.environment["HELIORA_WRITE_FIXTURE_140"] == "1" else { throw XCTSkip("Only the 1.4.0 engine writes this file") }
        let sim = Simulation()
        sim.startRecording()
        func fly(_ n: Int, _ dt: Double = 0.05) { for _ in 0..<n { sim.step(realSeconds: dt) } }
        // Probes that fall for some hours.
        sim.issue(.launchProbe(.prograde, speed: 2.5)); fly(40); sim.issue(.launchProbe(.normal, speed: 0.4)); fly(40)
        sim.issue(.launchProbe(.flyby(.moon), speed: 0)); sim.issue(.warp(1000)); fly(500)
        // A burn on the board, flown by the autopilot.
        sim.issue(.warp(50)); sim.issue(.plan(ManeuverNode(time: sim.time + 900, prograde: 0.35, normal: 0.12, radial: -0.08))); sim.issue(.executeNode); fly(700)
        // Docking at the station over the Earth.
        sim.issue(.warp(1)); sim.issue(.placeAtStation(.meridianDock, distance: 0.06)); sim.issue(.dock(true))
        for _ in 0..<9000 where sim.docking?.phase != .hard { sim.step(realSeconds: 0.05) }
        XCTAssertTrue(sim.isDocked)
        fly(20); sim.issue(.undock); fly(200)
        // A voyage to Mars from a point on the porkchop plot.
        let chart = Porkchop.window(from: .earth, to: .mars, after: sim.time, columns: 48, rows: 48), plan = try XCTUnwrap(chart.plan(x: 0.5, y: 0.5))
        XCTAssertTrue(sim.issue(.fly(plan, skipWait: true)).isApplied)
        for _ in 0..<6000 where sim.voyage != nil { if !sim.issue(.skipCoast).isApplied { sim.issue(.warp(1000)); sim.step(realSeconds: 0.05) } }
        XCTAssertEqual(sim.ship.reference, .mars)
        sim.issue(.warp(1000)); fly(60)
        let r = try XCTUnwrap(sim.stopRecording())
        XCTAssertTrue(r.verify())
        let e = JSONEncoder(); e.outputFormatting = .sortedKeys
        try e.encode(r).write(to: file)
    }

    func testA140RecordingReplaysIdentically() throws {
        let r = try JSONDecoder().decode(FlightRecording.self, from: Data(contentsOf: file))
        XCTAssertGreaterThan(r.commands.count, 20)
        let end = r.replay().snapshot
        XCTAssertEqual(end.digest, r.finalDigest, "This version must fly a 1.4.0 recording to exactly the same state")
        // The kick stage was too weak for the third probe, so its launch is on record as refused.
        XCTAssertEqual(end.fleet?.probes.count, 2)
    }
}
