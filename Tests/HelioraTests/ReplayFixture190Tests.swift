import HelioraCore
import XCTest

/// A flight recorded by Heliora 1.9.0: a fall into the air of Mars, a pass through the air of Titan, a burn over Io and a walk of the thrusters over Enceladus. Later versions must fly it again to the last bit.
final class ReplayFixture190Tests: XCTestCase {
    private var file: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/flight-1.9.0.json") }

    /// Writes the fixture. It ran once, on the 1.9.0 engine, and is kept to show how the flight was made.
    func testWriteFixture() throws {
        guard ProcessInfo.processInfo.environment["HELIORA_WRITE_FIXTURE_190"] == "1" else { throw XCTSkip("Only the 1.9.0 engine writes this file") }
        let sim = Simulation()
        sim.startRecording()
        func fly(_ n: Int, _ dt: Double = 0.05) { for _ in 0..<n { sim.step(realSeconds: dt) } }
        func orbit(_ id: BodyID, _ height: Double, speed: Double = 1, sink: Double = 0) {
            let b = Catalog.body(id), sun = -sim.ephemeris[id].position.normalizedOrZero, along = b.pole.cross(sun).normalizedOrZero, r = b.radius + height
            sim.issue(.placeInOrbit(id, StateVector(position: sun * r, velocity: along * (speed * (b.mu / r).squareRoot()) - sun * sink)))
        }
        orbit(.mars, 70, speed: 1.2, sink: 0.6); sim.issue(.hold(.prograde)); fly(600)
        orbit(.titan, 260, speed: 1.4, sink: 0.4); sim.issue(.hold(.radialOut)); fly(500)
        orbit(.io, 180); sim.issue(.hold(.prograde)); sim.issue(.throttle(0.8)); fly(200); sim.issue(.throttle(0)); sim.issue(.hold(.free)); sim.issue(.warp(10)); fly(200); sim.issue(.warp(1))
        orbit(.enceladus, 60)
        for i in 0..<6 { sim.issue(.steer(FlightInput(rotation: [0.2, i % 2 == 0 ? 0.5 : -0.5, 0], translation: [i % 2 == 0 ? 0.7 : -0.7, 0, 0.3]))); fly(60) }
        sim.issue(.steer(FlightInput())); fly(60)
        let r = try XCTUnwrap(sim.stopRecording())
        XCTAssertTrue(r.verify())
        let e = JSONEncoder(); e.outputFormatting = .sortedKeys
        try e.encode(r).write(to: file)
    }

    func testA190RecordingReplaysIdentically() throws {
        let r = try JSONDecoder().decode(FlightRecording.self, from: Data(contentsOf: file))
        XCTAssertGreaterThan(r.commands.count, 10)
        XCTAssertEqual(r.replay().snapshot.digest, r.finalDigest, "This version must fly a 1.9.0 recording to exactly the same state")
    }
}
