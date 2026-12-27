import HelioraCore
import XCTest

/// A flight recorded by Heliora 1.8.0: a climb from Mars on thrusters and torch, a skim over Saturn's rings, a hold in full sunlight and a dive into the Earth's clouds. Later versions must fly it again to the last bit.
final class ReplayFixture180Tests: XCTestCase {
    private var file: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/flight-1.8.0.json") }

    /// Writes the fixture. It ran once, on the 1.8.0 engine, and is kept to show how the flight was made.
    func testWriteFixture() throws {
        guard ProcessInfo.processInfo.environment["HELIORA_WRITE_FIXTURE_180"] == "1" else { throw XCTSkip("Only the 1.8.0 engine writes this file") }
        let sim = Simulation()
        sim.startRecording()
        func fly(_ n: Int, _ dt: Double = 0.05) { for _ in 0..<n { sim.step(realSeconds: dt) } }
        func orbit(_ id: BodyID, _ height: Double, speed: Double = 1, sink: Double = 0) {
            let b = Catalog.body(id), sun = -sim.ephemeris[id].position.normalizedOrZero, along = b.pole.cross(sun).normalizedOrZero, r = b.radius + height
            sim.issue(.placeInOrbit(id, StateVector(position: sun * r, velocity: along * (speed * (b.mu / r).squareRoot()) - sun * sink)))
        }
        orbit(.mars, 45, speed: 0.6); sim.issue(.hold(.radialOut)); sim.issue(.throttle(0.7)); fly(240); sim.issue(.throttle(0)); sim.issue(.hold(.free))
        let saturn = Catalog.body(.saturn), out = saturn.pole.anyPerpendicular, r0 = 112_400.0
        sim.issue(.placeInOrbit(.saturn, StateVector(position: out * r0 + saturn.pole * 0.05, velocity: saturn.pole.cross(out) * (saturn.mu / r0).squareRoot())))
        for i in 0..<4 { sim.issue(.steer(FlightInput(rotation: [i % 2 == 0 ? 0.4 : -0.4, 0.1, 0], translation: [0, 0, i % 2 == 0 ? 0.6 : -0.6]))); fly(80) }
        sim.issue(.steer(FlightInput())); sim.issue(.warp(10)); fly(200)
        orbit(.venus, 5_000); sim.issue(.hold(.prograde)); sim.issue(.warp(100)); fly(200); sim.issue(.warp(1))
        orbit(.earth, 6, speed: 0.03, sink: 0.05); fly(400)
        let r = try XCTUnwrap(sim.stopRecording())
        XCTAssertTrue(r.verify())
        let e = JSONEncoder(); e.outputFormatting = .sortedKeys
        try e.encode(r).write(to: file)
    }

    func testA180RecordingReplaysIdentically() throws {
        let r = try JSONDecoder().decode(FlightRecording.self, from: Data(contentsOf: file))
        XCTAssertGreaterThan(r.commands.count, 10)
        XCTAssertEqual(r.replay().snapshot.digest, r.finalDigest, "This version must fly a 1.8.0 recording to exactly the same state")
    }
}
