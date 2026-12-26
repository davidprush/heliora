import simd
import XCTest
@testable import HelioraMetal
@testable import HelioraCore
@testable import HelioraUI

/// The planner pages, the map camera with its burn handles, and the stations and probes as they are drawn.
final class VoyageViewTests: XCTestCase {
    private static let renderer = try? Renderer()
    private let size = SIMD2<Float>(320, 200)

    private func wait(_ m: AppModel, _ done: @escaping () -> Bool, line: UInt = #line) {
        let end = Date().addingTimeInterval(30)
        while !done(), Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        XCTAssertTrue(done(), m.desk.message ?? "took too long", line: line)
    }
    private func pixels(_ i: CGImage) throws -> [UInt8] {
        var out = [UInt8](repeating: 0, count: i.width * i.height * 4)
        try out.withUnsafeMutableBytes { try XCTUnwrap(CGContext(data: $0.baseAddress, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)).draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height)) }
        return out
    }

    func testEveryPageOpens() {
        let m = AppModel(still: true)
        for mode in PlannerMode.allCases { m.open(mode); XCTAssertEqual(m.plannerMode, mode); XCTAssertFalse(mode.title.isEmpty) }
        XCTAssertEqual(Set(PlannerMode.allCases.map(\.title)).count, 6)
    }
    func testAPointOfThePlotIsTheTripThatFlies() {
        let m = AppModel(still: true)
        m.tab = .planner; m.open(.porkchop); m.choosePorkchop(from: .earth, to: .venus); wait(m) { m.chosenVoyage != nil }
        XCTAssertNotNil(m.desk.picture)
        let cheapest = m.chosenVoyage
        m.pickTransfer([0.5, 0.55])
        let plan = m.chosenVoyage
        XCTAssertNotNil(plan); XCTAssertNotEqual(plan, cheapest)
        XCTAssertTrue(m.flyPorkchop())
        XCTAssertEqual(m.simulation.voyage?.plan, plan); XCTAssertEqual(m.tab, .flight)
        XCTAssertEqual(m.simulation.target, .venus)
        m.tab = .planner; m.pickTransfer([9, -9]); XCTAssertEqual(m.desk.pick, SIMD2(1, 0))
        m.choosePorkchop(from: .mars, to: .mars); XCTAssertNil(m.chosenVoyage); XCTAssertNotNil(m.desk.message)
    }
    func testATourAndATorchTripFlyFromTheirPages() {
        let m = AppModel(still: true)
        m.tab = .planner; m.open(.assist); m.chooseRoute(0); wait(m) { m.chosenVoyage != nil }
        let plan = m.chosenVoyage
        XCTAssertGreaterThan(plan?.bodies.count ?? 0, 2); XCTAssertTrue(m.flyTour()); XCTAssertEqual(m.simulation.voyage?.plan, plan)
        let n = AppModel(still: true)
        n.tab = .planner; n.open(.compare); n.choosePorkchop(from: .earth, to: .mars); wait(n) { n.desk.comparison != nil }
        n.flyTorch(); XCTAssertNotNil(n.simulation.transfer); XCTAssertNil(n.simulation.voyage)
    }
    func testHandlesArePulledOnTheMap() throws {
        let m = AppModel(still: true)
        m.addNode(); m.open(.burn)
        let scene = try XCTUnwrap(m.mapScene(size, 0)); m.keepHandles(scene, size)
        XCTAssertEqual(Set(m.screenHandles.map(\.handle)), Set(NodeHandle.allCases))
        for h in [NodeHandle.prograde, .retrograde, .normal, .antinormal, .radialOut, .radialIn] {
            m.setNode(nil); m.addNode()
            let start = try XCTUnwrap(m.simulation.node)
            let s = try XCTUnwrap(m.mapScene(size, 0)); m.keepHandles(s, size)
            let grip = try XCTUnwrap(m.screenHandles.first { $0.handle == h })
            // An arrow that points at the camera has nearly no length on the screen and cannot be pulled there.
            guard simd_length(grip.along) > 0.03 else { continue }
            m.setNode(start); m.keepHandles(s, size)
            guard m.grab(grip.point, aspect: 1.6), let held = m.heldHandle else { XCTFail("\(h)"); continue }
            m.pull(grip.along); m.release()
            let n = try XCTUnwrap(m.simulation.node)
            XCTAssertNotEqual(n, start, "\(held)"); XCTAssertNil(m.heldHandle)
        }
        XCTAssertFalse(m.grab([-5, -5], aspect: 1.6))
        m.setNode(nil); XCTAssertNil(m.forecast)
        let empty = try XCTUnwrap(m.mapScene(size, 0)); XCTAssertTrue(empty.screenHandles.isEmpty)
    }
    func testDraggingDoesNotChangeAReplay() throws {
        let m = AppModel(still: true); m.simulation.startRecording()
        m.addNode(); m.open(.burn)
        let s = try XCTUnwrap(m.mapScene(size, 0)); m.keepHandles(s, size)
        let grip = try XCTUnwrap(m.screenHandles.first { $0.handle == .prograde })
        XCTAssertTrue(m.grab(grip.point, aspect: 1.6))
        for _ in 0..<20 { m.pull(grip.along * 0.05); m.simulation.step(realSeconds: 1.0 / 60) }
        m.release(); XCTAssertGreaterThan(try XCTUnwrap(m.simulation.node).prograde, 0.1)
        XCTAssertTrue(try XCTUnwrap(m.simulation.stopRecording()).verify())
    }
    func testStationsAndProbesAreDrawn() throws {
        try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "No Metal device")
        let r = try XCTUnwrap(VoyageViewTests.renderer), b = SceneBuilder(), o = RenderOptions()
        func picture(_ sim: Simulation, _ rig: CameraRig) throws -> [UInt8] { try pixels(r.image(b.flight(sim, rig: rig, size: size, options: o, clock: 0), width: 320, height: 200)) }
        func difference(_ a: [UInt8], _ b: [UInt8]) -> Int { zip(a, b).reduce(0) { $0 + (abs(Int($1.0) - Int($1.1)) > 12 ? 1 : 0) } }
        for id in StationID.allCases {
            let sim = Simulation(); sim.issue(.placeAtStation(id, distance: 0.1))
            let scene = b.flight(sim, rig: .flight(.cockpit), size: size, options: o, clock: 0)
            XCTAssertFalse(scene.structures.isEmpty, id.name)
            var bare = scene; bare.structures = []
            XCTAssertGreaterThan(difference(try pixels(r.image(scene, width: 320, height: 200)), try pixels(r.image(bare, width: 320, height: 200))), 300, id.name)
        }
        let sim = Simulation(); sim.issue(.launchProbe(.prograde, speed: 0.001)); for _ in 0..<60 { sim.step(realSeconds: 1.0 / 60) }
        XCTAssertFalse(b.flight(sim, rig: .flight(.chase), size: size, options: o, clock: 0).structures.isEmpty)
        // Nothing is added to an ordinary flight.
        XCTAssertTrue(b.flight(Simulation(), rig: .flight(.chase), size: size, options: o, clock: 0).structures.isEmpty)
        _ = try picture(sim, b.mapRig(for: sim))
    }
}
