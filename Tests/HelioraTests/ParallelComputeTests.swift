import HelioraCore
import simd
import XCTest
@testable import HelioraMLX
@testable import HelioraCore

/// The particle engines and the trip sweep, on the Swift solver and, when asked for, on MLX.
final class ParallelComputeTests: XCTestCase {
    private func gpuAllowed() throws { try XCTSkipUnless(ProcessInfo.processInfo.environment["HELIORA_GPU_PARITY"] == "1", "Set HELIORA_GPU_PARITY=1 to run MLX."); _ = try MLXComputeBackend() }
    private let box = SIMD3<Float>(260, 260, 7), start = SimulationTime(year: 2549, month: 6, day: 12)
    private func iceLaw(_ n: Int, moved: SIMD3<Float> = .zero) -> ParticleLaw { .ice(dt: 1.0 / 60, step: UInt32(n), orbitalRate: 1.6e-4, moved: moved, height: 1, box: box) }
    private func sparkLaw(_ n: Int, level: Float = 1) -> ParticleLaw { var l = ParticleLaw(dt: 1.0 / 60, step: UInt32(n)); l.way = SIMD3(-0.98, 0, 0.2); l.rate = 420; l.level = level; return l }
    private func dustLaw(_ n: Int) -> ParticleLaw { var l = ParticleLaw(dt: 0.05, step: UInt32(n)); l.way = SIMD3(1, 0, 0); l.rate = 1.4; l.box = SIMD3(0, -0.4, 0); l.level = 1; return l }
    private func law(_ k: ParticleKind, _ n: Int) -> ParticleLaw { switch k { case .ice: iceLaw(n); case .sparks: sparkLaw(n); case .dust: dustLaw(n); case .belt: ParticleLaw(dt: 0.5, step: UInt32(n)); case .fountain: fountainLaw(n); case .kickup: kickLaw(n) } }
    private func fountainLaw(_ n: Int, level: Float = 1) -> ParticleLaw { let io = Catalog.body(.io); var l = ParticleLaw(dt: 2, step: UInt32(n)); l.rate = Float(io.mu); l.level = level; l.stir = 0.42; l.box = SIMD3(Float(io.radius), 1500, 0.35); return l }
    private func kickLaw(_ n: Int, level: Float = 1, gravity: Float = 3.7) -> ParticleLaw { var l = ParticleLaw(dt: 1.0 / 60, step: UInt32(n)); l.rate = gravity; l.level = level; l.stir = 40; l.box = SIMD3(0.6, 9, 6); return l }

    func testEveryKindFillsWholeMemoryPages() { for k in ParticleKind.allCases { XCTAssertGreaterThanOrEqual(k.count, 10_000); XCTAssertEqual(k.count * 16 % 16_384, 0) } }

    func testRingLumpsStayInTheirBoxAndFollowTheShear() throws {
        let e = CPUParticleEngine(); e.reset(ParticleState(.ice, box: box, orbitalRate: 1.6e-4))
        var f: ParticleFrame?
        for n in 0..<600 { f = try e.step(.ice, iceLaw(n)) }
        let frame = try XCTUnwrap(f), W = 1.6e-4 * ParticleLaw.ringLapse
        var sxy = 0.0, sxx = 0.0, high = 0
        for i in 0..<frame.count {
            let p = frame.place(i), v = frame.speed(i)
            XCTAssertLessThanOrEqual(abs(p.x), box.x * 1.001); XCTAssertLessThanOrEqual(abs(p.y), box.y * 1.001)
            sxy += Double(p.x * v.y); sxx += Double(p.x * p.x); if abs(p.z + 1) > 12 { high += 1 }
        }
        XCTAssertEqual(sxy / sxx, -1.5 * W, accuracy: 0.1 * W, "Lumps nearer Saturn run ahead, as Kepler's laws ask.")
        XCTAssertLessThan(high, frame.count / 50, "The ring stays thin.")
    }
    func testMovingTheCameraMovesTheLumpsTheOtherWay() throws {
        let e = CPUParticleEngine(), s = ParticleState(.ice, box: box); e.reset(s)
        let f = try e.step(.ice, iceLaw(0, moved: SIMD3(20, 5, 0.5)))
        var near = 0
        for i in 0..<f.count where abs(s.places[i].x) < 200 && abs(s.places[i].y) < 200 { let d = f.place(i) - s.places[i]; XCTAssertEqual(d.x, -20, accuracy: 0.6); XCTAssertEqual(d.y, -5, accuracy: 0.6); near += 1 }
        XCTAssertGreaterThan(near, 5000)
    }
    func testSparksRunDownstreamAndBurnOut() throws {
        let e = CPUParticleEngine(); e.reset(ParticleState(.sparks, origins: [SIMD3(10, 0, -1), SIMD3(-5, 3, -1)]))
        var f: ParticleFrame?
        for n in 0..<120 { f = try e.step(.sparks, sparkLaw(n)) }
        var frame = try XCTUnwrap(f), x: Float = 0, live = 0
        for i in 0..<frame.count where frame.place(i).w < 1 { x += frame.place(i).x; live += 1 }
        XCTAssertGreaterThan(live, 9000); XCTAssertLessThan(x / Float(live), -40)
        for n in 120..<260 { frame = try e.step(.sparks, sparkLaw(n, level: 0)) }
        XCTAssertFalse((0..<frame.count).contains { frame.place($0).w < 1 }, "Without heat no spark is left.")
    }
    func testCometDustGrowsATailAwayFromTheSun() throws {
        let e = CPUParticleEngine(); e.reset(ParticleState(.dust))
        var f: ParticleFrame?
        for n in 0..<400 { f = try e.step(.dust, dustLaw(n)) }
        let frame = try XCTUnwrap(f), xs = (0..<frame.count).map { frame.place($0) }.filter { $0.w < 1 }
        XCTAssertGreaterThan(xs.reduce(0) { $0 + $1.x } / Float(xs.count), 5); XCTAssertLessThan(xs.reduce(0) { $0 + $1.y } / Float(xs.count), 0)
    }
    func testPlumesRiseAsHighAsTheirVentsThrow() throws {
        let io = Catalog.body(.io), e = CPUParticleEngine(), vents = Vent.of(.io); e.reset(.fountain(vents, radius: io.radius))
        var top = 0.0, live = 0, counts = [Int](repeating: 0, count: vents.count)
        for n in 0..<900 {
            let f = try e.step(.fountain, fountainLaw(n)); guard n >= 600, n % 60 == 0 else { continue }
            live = 0; counts = counts.map { _ in 0 }
            for i in 0..<f.count where f.place(i).w < 1 {
                let p = f.place(i), x = Vec3(Double(p.x), Double(p.y), Double(p.z)); live += 1; top = max(top, x.length - io.radius); XCTAssertGreaterThan(x.length, io.radius - 5)
                counts[vents.indices.max { vents[$0].direction.dot(x) < vents[$1].direction.dot(x) }!] += 1
            }
        }
        let most = vents.compactMap { $0.reach(on: .io) }.max()!
        XCTAssertGreaterThan(live, 8000); XCTAssertGreaterThan(top, most * 0.7); XCTAssertLessThan(top, most * 1.35, "Grains obey the pull of Io.")
        XCTAssertFalse(counts.contains { $0 < live / 60 }, "Every vent throws grains: \(counts)")
        var f = try e.step(.fountain, fountainLaw(900, level: 0)); for n in 901..<1800 { f = try e.step(.fountain, fountainLaw(n, level: 0)) }
        XCTAssertFalse((0..<f.count).contains { f.place($0).w < 1 }, "A vent that closes leaves nothing in the sky.")
    }
    func testKickedUpDustSpreadsFallsAndStops() throws {
        func run(_ gravity: Float) throws -> (high: Float, wide: Float) {
            let e = CPUParticleEngine(); e.reset(ParticleState(.kickup)); var f: ParticleFrame?
            for n in 0..<240 { f = try e.step(.kickup, kickLaw(n, gravity: gravity)) }
            let p = (0..<f!.count).map { f!.place($0) }.filter { $0.w < 1 }
            XCTAssertGreaterThan(p.count, 9000); XCTAssertFalse(p.contains { $0.z < 0 })
            return (p.reduce(0) { $0 + $1.z } / Float(p.count), p.map { simd_length(SIMD2($0.x, $0.y)) }.reduce(0, +) / Float(p.count))
        }
        let moon = try run(1.62), earth = try run(9.81)
        XCTAssertGreaterThan(moon.high, earth.high, "Dust hangs longer where the pull is weak."); XCTAssertGreaterThan(earth.wide, 9, "The jets blow it outwards.")
    }
    func testBeltParticlesFollowTheirOrbits() throws {
        let e = CPUParticleEngine(); e.reset(.belt(at: start))
        for n in 0..<50 { _ = try e.step(.belt, law(.belt, n)) }
        let f = try e.step(.belt, ParticleLaw(dt: 0, step: 51)), want = CPUComputeBackend().positions(AsteroidBelt(count: 12_288, seed: 2550).batch, at: start.seconds + 25 * Astro.day)
        for i in stride(from: 0, to: f.count, by: 97) { let p = f.place(i); XCTAssertLessThan(simd_distance(SIMD3(p.x, p.y, p.z), want[i]), 2e-3) }
    }
    func testParticlesAreRepeatable() throws {
        func run() throws -> [SIMD4<Float>] { let e = CPUParticleEngine(); e.reset(ParticleState(.ice, box: box)); var f: ParticleFrame?; for n in 0..<20 { f = try e.step(.ice, iceLaw(n)) }; return (0..<200).map { f!.place($0) } }
        XCTAssertEqual(try run(), try run())
    }
    func testAnUnstartedKindReportsAFailure() { XCTAssertThrowsError(try CPUParticleEngine().step(.ice, iceLaw(0))) }

    func testTheDeskKeepsTheLastStepAndCountsParticles() {
        let d = ParticleDesk(), s = ParticleState(.dust)
        XCTAssertNil(d.frame(.dust))
        XCTAssertNotNil(d.advance(.dust, [dustLaw(0), dustLaw(1)]) { s })
        XCTAssertEqual(d.load.particles, 16_384); XCTAssertEqual(d.load.steps, 2)
        d.engine = CPUParticleEngine(); XCTAssertNil(d.frame(.dust))
    }
    func testStepsBesideTheDrawingAreAllFlown() throws {
        let a = ParticleDesk(), b = ParticleDesk(), s = ParticleState(.dust); b.runsAhead = true
        for i in 0..<6 { a.advance(.dust, [dustLaw(i)]) { s }; b.advance(.dust, [dustLaw(i)]) { s } }
        // One more look waits for the step that is still under way.
        let late = b.advance(.dust, []) { s }
        XCTAssertNotNil(late); XCTAssertEqual(a.load.steps, 6); XCTAssertEqual(b.load.steps, 6)
    }

    func testMLXParticlesMatchTheCPU() throws {
        try gpuAllowed()
        let gpu = MLXParticleEngine(), cpu = CPUParticleEngine()
        for k in ParticleKind.allCases {
            let s = k == .belt ? ParticleState.belt(at: start) : k == .fountain ? .fountain(Vent.of(.io), radius: Catalog.body(.io).radius) : ParticleState(k, box: box, origins: [SIMD3(10, 0, -1), SIMD3(-5, 3, -1)])
            try gpu.reset(s); cpu.reset(s)
            var a: ParticleFrame?, b: ParticleFrame?
            for n in 0..<30 { a = try gpu.step(k, law(k, n)); b = try cpu.step(k, law(k, n)) }
            var far = 0
            for i in 0..<k.count { if simd_distance(a!.place(i), b!.place(i)) > 0.05 { far += 1 } }
            XCTAssertLessThan(far, k.count / 200, k.title); XCTAssertTrue(a!.isShared, "Metal draws from MLX's own memory.")
        }
    }
    func testMLXParticlesAreFast() throws {
        try gpuAllowed()
        let gpu = MLXParticleEngine()
        for k in ParticleKind.allCases {
            try gpu.reset(k == .fountain ? .fountain(Vent.of(.io), radius: Catalog.body(.io).radius) : ParticleState(k, box: box, origins: [.zero])); for n in 0..<20 { _ = try gpu.step(k, law(k, n)) }
            let t = DispatchTime.now().uptimeNanoseconds
            for n in 20..<220 { _ = try gpu.step(k, law(k, n)) }
            let ms = Double(DispatchTime.now().uptimeNanoseconds - t) / 2e8
            print("MLX particles, \(k.title): \(k.count) in", String(format: "%.3f ms a step", ms)); XCTAssertLessThan(ms, 5)
        }
    }

    // MARK: Trips

    func testSweepArcsAgreeWithTheFlightPlanner() {
        let r = SweepRequest(from: .earth, to: .mars, start: start, span: 780 * Astro.day, side: 48), s = CPUTrajectorySweeper().sweep(r)
        XCTAssertEqual(s.cells.count, 48 * 48); XCTAssertEqual(r.evaluations, 2304)
        var checked = 0
        for row in stride(from: 0, to: 48, by: 3) { for column in stride(from: 0, to: 48, by: 3) {
            let c = s.cells[row * 48 + column]
            guard c.x < 40, let b = VoyagePlan(from: .earth, to: .mars, departure: r.departures[column], arrival: r.arrivals[row]).budget(parking: r.parking) else { continue }
            XCTAssertEqual(Double(c.x), b.total, accuracy: 0.03 + b.total * 0.004); checked += 1
        } }
        XCTAssertGreaterThan(checked, 40)
        let best = s.best!
        XCTAssertLessThan(best.cell.x, 9); XCTAssertNotNil(s.plan(column: best.column, row: best.row)?.budget(parking: r.parking))
        let plot = s.plot
        XCTAssertEqual(plot.best?.column, best.column); XCTAssertEqual(plot[best.column, best.row]!.total, Double(best.cell.x), accuracy: 0.01)
    }
    func testSweepFindsAPassThatWorks() throws {
        let r = SweepRequest(from: .earth, via: .venus, to: .mars, start: start, span: 1000 * Astro.day, side: 40), s = CPUTrajectorySweeper().sweep(r), best = try XCTUnwrap(s.best)
        XCTAssertEqual(r.evaluations, 64_000); XCTAssertLessThan(best.cell.x, 16)
        let plan = try XCTUnwrap(s.plan(column: best.column, row: best.row)), b = try XCTUnwrap(plan.budget(parking: r.parking))
        XCTAssertEqual(plan.bodies, [.earth, .venus, .mars]); XCTAssertEqual(b.total, Double(best.cell.x), accuracy: 0.8)
    }
    func testMLXSweepMatchesTheCPU() throws {
        try gpuAllowed()
        for via in [nil, BodyID.venus] {
            let r = SweepRequest(from: .earth, via: via, to: .mars, start: start, span: 900 * Astro.day, side: 64), g = try MLXTrajectorySweeper().sweep(r), c = CPUTrajectorySweeper().sweep(r)
            var off = 0, seen = 0
            for (a, b) in zip(g.cells, c.cells) where b.x < 40 { seen += 1; if abs(a.x - b.x) > 0.05 + b.x * 0.005 { off += 1 } }
            XCTAssertGreaterThan(seen, 500); XCTAssertLessThan(off, max(4, seen / 50)); XCTAssertEqual(g.best!.cell.x, c.best!.cell.x, accuracy: 0.05)
        }
    }
    func testMLXSweepRunsInMilliseconds() throws {
        try gpuAllowed()
        let m = MLXTrajectorySweeper()
        for (via, n) in [(nil, 256), (BodyID.venus, 128)] {
            let r = SweepRequest(from: .earth, via: via, to: .mars, start: start, span: 900 * Astro.day, side: n); _ = try m.sweep(r)
            let ms = try (0..<20).map { _ in try m.sweep(r).milliseconds }.sorted(), slow = CPUTrajectorySweeper().sweep(r).milliseconds
            print("MLX sweep,", via == nil ? "direct:" : "with a pass:", r.evaluations, "trips in", String(format: "%.2f ms (median), %.2f ms (p95); Swift CPU %.1f ms", ms[10], ms[18], slow)); XCTAssertLessThan(ms[10], 60)
        }
    }
}
