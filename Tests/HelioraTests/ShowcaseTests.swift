import HelioraCore
import HelioraInput
import HelioraMLX
import Metal
import simd
import XCTest
@testable import HelioraMetal
@testable import HelioraUI

/// The 1.8.0 scenes: clouds that keep their last picture, ring ice, shadow maps, the flight deck, readings, set paths and the live sweep.
final class ShowcaseTests: XCTestCase {
    private func renderer() throws -> Renderer { try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "No Metal device"); return try Renderer() }
    private func view(_ body: BodyID = .earth, place: Vec3 = .zero, turn: simd_quatd = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1)) -> CloudView {
        // A lens that looks along x with y to the left and z up.
        CloudView(body: body, place: place, turn: turn, lens: simd_float4x4(rows: [SIMD4(0, -1, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(0, 0, 0, 0.001), SIMD4(1, 0, 0, 0)]))
    }

    // MARK: Clouds

    func testACloudStaysInPlaceWhileTheCameraMoves() throws {
        let still = view(), same = try XCTUnwrap(CloudView.back(from: still, to: still)), p = same * SIMD4<Float>(20, 3, 1, 1)
        XCTAssertEqual(p.x / p.w, -0.15, accuracy: 1e-5); XCTAssertEqual(p.y / p.w, 0.05, accuracy: 1e-5)
        // Five kilometres further on, the cloud is five kilometres closer. The matrix leads back to where it was.
        let on = view(place: Vec3(5, 0, 0)), back = try XCTUnwrap(CloudView.back(from: on, to: still)), q = back * SIMD4<Float>(15, 3, 1, 1)
        XCTAssertEqual(q.x / q.w, p.x / p.w, accuracy: 1e-5); XCTAssertEqual(q.y / q.w, p.y / p.w, accuracy: 1e-5)
    }
    func testAnOldPictureIsDroppedWhenItNoLongerFits() {
        XCTAssertNil(CloudView.back(from: view(.earth), to: view(.jupiter)), "Another world"); XCTAssertNil(CloudView.back(from: view(place: Vec3(30, 0, 0)), to: view()), "Too far away")
        XCTAssertNil(CloudView.back(from: view(turn: simd_quatd(angle: 0.5, axis: [0, 0, 1])), to: view()), "Turned too far"); XCTAssertNotNil(CloudView.back(from: view(turn: simd_quatd(angle: 0.1, axis: [0, 0, 1])), to: view()))
    }
    func testFourStepsReachEveryPixelOnce() {
        XCTAssertEqual(Set(CloudStepData.turns).count, 4)
        for n in 0..<8 { let s = CloudStepData(number: n, back: nil, width: 640, height: 400, settles: false); XCTAssertEqual(SIMD2(s.place.x, s.place.y), CloudStepData.turns[n & 3]); XCTAssertEqual(s.place.w, 0); XCTAssertEqual(s.size.x, 640) }
        // A still picture weighs all its rounds alike.
        XCTAssertEqual(CloudStepData(number: 0, back: matrix_identity_float4x4, width: 8, height: 8, settles: true).size.z, 1); XCTAssertEqual(CloudStepData(number: 13, back: matrix_identity_float4x4, width: 8, height: 8, settles: true).size.z, 0.25); XCTAssertEqual(CloudStepData.settled % 4, 0)
    }

    // MARK: Shadow maps

    func testEveryShadowMapHoldsItsPartOfTheGround() {
        XCTAssertEqual(ShadowCascades.count, 4)
        let r = 3389.5, camera = Vec3(r + 0.24, 0, 0), sun = Vec3(0.4, 0.9, 0.2).normalizedOrZero, w = ShadowCascades.widths(clearance: 0.24, radius: r)
        XCTAssertEqual(w.count, 4); for (a, b) in zip(w, w.dropFirst()) { XCTAssertLessThan(a * 1.5, b, "Each map is much wider than the one before") }
        for half in w {
            let m = ShadowCascades.matrix(half: half, camera: camera, ahead: Vec3(0, 1, 0), sun: sun, side: 1024)
            func at(_ p: Vec3) -> SIMD3<Float> { let q = m * SIMD4(p.float, 1); return SIMD3(q.x, q.y, q.z) / q.w }
            let near = at(.zero), east = at(Vec3(0, half * 0.1, 0)); XCTAssertLessThanOrEqual(max(abs(near.x), abs(near.y)), 1, "The camera is on its map"); XCTAssertGreaterThan(simd_length(SIMD2(east.x - near.x, east.y - near.y)), 0)
            // Something nearer to the Sun is nearer in the map, and lies on the same spot.
            let lit = at(sun * half * 0.05); XCTAssertLessThan(lit.z, near.z); XCTAssertEqual(lit.x, near.x, accuracy: 0.003); XCTAssertEqual(lit.y, near.y, accuracy: 0.003)
        }
    }

    // MARK: Ring ice

    func testRingShardsAreClosedAndFacetted() {
        for (level, faces) in [(0, 20), (1, 80), (2, 320)] {
            let m = ShardMesh.build(level: level, seed: 1.7); XCTAssertEqual(m.count, faces * 6)
            for i in stride(from: 0, to: m.count, by: 6) {
                XCTAssertEqual(simd_length(m[i + 1]), 1, accuracy: 1e-4); XCTAssertEqual(m[i + 1], m[i + 3], "One normal for a whole face"); XCTAssertGreaterThan(simd_dot(m[i + 1], m[i]), 0, "Faces look outwards"); XCTAssertTrue((0.4...1.6).contains(simd_length(m[i])))
            }
        }
    }
    func testLumpsOutOfViewAreNotDrawn() throws {
        let r = try renderer(), b = SceneBuilder(), sim = Simulation(); sim.follow(.rings(.campaignStart), at: 20)
        let size = SIMD2<Float>(480, 300)
        func seen(_ yaw: Double, _ pitch: Double) throws -> Int { var c = CameraRig.flight(.chase); c.yaw = yaw; c.pitch = pitch; let s = b.flight(sim, rig: c, size: size, options: RenderOptions(), clock: 40); XCTAssertEqual(s.grains.first?.frame.count, ParticleKind.ice.count); _ = try r.image(s, width: 480, height: 300); return r.lumpsInView }
        let along = try seen(0.4, 0.1); XCTAssertGreaterThan(along, 300); XCTAssertLessThan(along, ParticleKind.ice.count)
        XCTAssertEqual(r.drawn.particles, ParticleKind.ice.count, "All of them are flown, but only some are drawn")
        var o = RenderOptions(); o.showParticles = false; XCTAssertTrue(b.flight(sim, rig: .flight(.chase), size: size, options: o, clock: 40).grains.isEmpty)
    }

    // MARK: Flight deck

    func testScreensAgreeWithTheFlight() {
        let sim = Simulation(); sim.issue(.place(.earth, altitude: 420)); sim.issue(.hold(.prograde)); for _ in 0..<900 { sim.advance(by: 1.0 / 60) }
        let c = CockpitState(sim); XCTAssertEqual(c.reference, .earth); XCTAssertEqual(c.altitude, sim.altitude, accuracy: 1e-6); XCTAssertEqual(c.speed, 7.66, accuracy: 0.05); XCTAssertGreaterThan(c.prograde.x, 0.999, "The nose points along the path"); XCTAssertEqual(c.pitch, 0, accuracy: 1)
        XCTAssertEqual(c.up.length, 1, accuracy: 1e-9); XCTAssertEqual(c.up.dot(c.north), 0, accuracy: 1e-9); XCTAssertEqual(c.north.dot(c.east), 0, accuracy: 1e-9); XCTAssertTrue((0..<360).contains(c.heading)); XCTAssertTrue((0...1).contains(c.propellant))
        // The ship is on the ellipse that the screen draws.
        XCTAssertLessThan(c.path(points: 2000).map { simd_length($0 - c.place) }.min()!, c.radius * 0.01); XCTAssertFalse(c.isLow)
    }
    func testAnEscapePathStaysFinite() { var c = CockpitState(); c.eccentricity = 1.6; c.periapsis = 400; c.bodyRadius = 6371; c.radius = 6771; XCTAssertTrue(c.path().allSatisfy { $0.x.isFinite && $0.y.isFinite }) }
    func testTheFlightDeckIsDrawnOnlyFromThePilotsSeat() throws {
        let r = try renderer(), b = SceneBuilder(), sim = Simulation(), size = SIMD2<Float>(320, 200); var o = RenderOptions()
        XCTAssertNil(b.flight(sim, rig: .flight(.chase), size: size, options: o, clock: 1).cockpit); let inside = b.flight(sim, rig: .flight(.cockpit), size: size, options: o, clock: 1); XCTAssertNotNil(inside.cockpit)
        let a = try r.image(inside, width: 320, height: 200); o.showFlightDeck = false; let plain = b.flight(sim, rig: .flight(.cockpit), size: size, options: o, clock: 1); XCTAssertNil(plain.cockpit)
        XCTAssertNotEqual(a.dataProvider?.data as Data?, try r.image(plain, width: 320, height: 200).dataProvider?.data as Data?)
    }

    func testTheInstrumentsFitBetweenThePanels() {
        // The smallest window, the usual one, and larger ones, without the 70 points of the title bar.
        for (w, h) in [(1180.0, 710.0), (1280, 730), (1512, 880), (1728, 1010), (2560, 1370)] {
            let angle = CockpitFit.fieldOfView(62, width: w, height: h), glass = CockpitFit.place(width: w, height: h, fieldOfView: angle)
            XCTAssertEqual(glass.count, 12); XCTAssertGreaterThanOrEqual(glass.map(\.x).min()!, CockpitFit.side, "\(w)x\(h)"); XCTAssertLessThanOrEqual(glass.map(\.x).max()!, w - CockpitFit.side, "\(w)x\(h)")
            // The bar at the foot is at most 560 points wide.
            for p in glass where abs(p.x - w / 2) < 280 { XCTAssertLessThan(p.y, h - CockpitFit.foot, "\(w)x\(h)") }
            XCTAssertLessThan(angle, 70)
        }
        XCTAssertEqual(CockpitFit.fieldOfView(62, width: 1728, height: 1010), 62, accuracy: 1e-9, "A roomy window keeps the pilot's own view")
        XCTAssertLessThan(CockpitFit.fieldOfView(40, width: 1180, height: 710), 50, "Zooming in still works")
    }
    func testNoNameLiesOnTheInstruments() {
        let b = SceneBuilder(), sim = Simulation(), size = SIMD2<Float>(1280, 730); sim.issue(.place(.earth, altitude: 420)); sim.issue(.hold(.prograde)); for _ in 0..<600 { sim.step(realSeconds: 1.0 / 60) }
        var o = RenderOptions(); let glass = CockpitFit.place(width: 1280, height: 730, fieldOfView: 62), top = glass.map(\.y).min()!, sides = glass.map(\.x)
        for turn in 0..<12 {
            sim.issue(.hold(turn % 2 == 0 ? .normal : .retrograde)); for _ in 0..<240 { sim.step(realSeconds: 1.0 / 60) }
            o.showFlightDeck = true
            for l in b.flight(sim, rig: .flight(.cockpit), size: size, options: o, clock: 1).labels { let p = l.point * SIMD2(1280, 730); XCTAssertFalse(p.y > top && p.x > sides.min()! && p.x < sides.max()!, l.text) }
        }
    }

    // MARK: Names

    func testNamesKeepClearOfPanels() throws {
        let view = CGSize(width: 1280, height: 730), bar = CGRect(x: 350, y: 640, width: 580, height: 74), side = CGRect(x: 1006, y: 290, width: 262, height: 380), panels = [bar, side], name = CGSize(width: 44, height: 14)
        func clear(_ r: CGRect) -> Bool { !panels.contains { $0.insetBy(dx: -4, dy: -4).intersects(r) } && CGRect(origin: .zero, size: view).contains(r) }
        // In the open a name stays in the middle under its body.
        XCTAssertEqual(LabelLayout.place(name, at: CGPoint(x: 600, y: 300), gap: 10, in: view, covered: panels), CGRect(x: 578, y: 313, width: 44, height: 14))
        // Just above the controls it goes to the other side of the body.
        let up = try XCTUnwrap(LabelLayout.place(name, at: CGPoint(x: 520, y: 628), gap: 4, in: view, covered: panels)); XCTAssertTrue(clear(up)); XCTAssertLessThan(up.maxY, 628)
        // Beside a panel it steps aside and stays next to the body.
        let left = try XCTUnwrap(LabelLayout.place(name, at: CGPoint(x: 998, y: 500), gap: 4, in: view, covered: panels)); XCTAssertTrue(clear(left)); XCTAssertEqual(left.minY, 507); XCTAssertLessThan(abs(left.midX - 998), 40)
        // Behind a panel there is no name, and at the edge it moves into the view.
        XCTAssertNil(LabelLayout.place(name, at: CGPoint(x: 1100, y: 400), gap: 4, in: view, covered: panels))
        XCTAssertTrue(clear(try XCTUnwrap(LabelLayout.place(name, at: CGPoint(x: 860, y: 1), gap: -4, in: view, covered: panels))))
        // Every place in the view: clear of all panels, or no name.
        for x in stride(from: 0.0, through: 1280, by: 9) { for y in stride(from: 0.0, through: 730, by: 9) { for g in [-12.0, 4] { if let r = LabelLayout.place(name, at: CGPoint(x: x, y: y), gap: g, in: view, covered: panels, tries: 4) { XCTAssertTrue(clear(r), "\(x) \(y)") } } } }
    }
    func testNamesStillAvoidEachOther() {
        let view = CGSize(width: 800, height: 500), name = CGSize(width: 40, height: 14), first = CGRect(x: 280, y: 213, width: 40, height: 14)
        func place(_ tries: Int) -> CGRect? { LabelLayout.place(name, at: CGPoint(x: 300, y: 200), gap: 10, in: view, covered: [], taken: { $0.intersects(first) }, tries: tries) }
        XCTAssertNil(place(0)); XCTAssertEqual(place(4)?.minY, 227)
    }

    // MARK: Readings

    func testPassTimesAddUpToTheFrame() throws {
        let r = try renderer(); guard let c = r.passClock else { throw XCTSkip("This chip has no clock at the edges of passes") }
        let b = SceneBuilder(), sim = Simulation(); sim.issue(.place(.earth, altitude: 420)); c.isOn = true; c.reset()
        _ = try r.benchmark(name: "", width: 640, height: 400, frames: 20) { b.flight(sim, rig: .flight(.chase), size: [640, 400], options: RenderOptions(), clock: Double($0) / 60) }
        let t = c.times; XCTAssertGreaterThan(t.frame, 0); XCTAssertGreaterThan(t.passes[.scene] ?? 0, 0); XCTAssertGreaterThan(t.passes[.bloom] ?? 0, 0); XCTAssertLessThan(t.passes.values.reduce(0, +), t.frame * 1.6 + 1)
        c.reset(); XCTAssertEqual(c.times.frame, 0); XCTAssertTrue(c.times.passes.isEmpty)
    }
    func testTheReadingsPanel() throws {
        let m = AppModel(still: true); XCTAssertFalse(m.showsMachine); m.perform(.machine); XCTAssertTrue(m.showsMachine); XCTAssertTrue(m.settings.graphics.showMachine); m.perform(.machine); XCTAssertFalse(m.showsMachine)
        // It opens by itself in the showcase scenes, and hiding it there leaves the setting alone.
        m.explore(.ringSkim); XCTAssertTrue(m.showsMachine); m.toggleMachine(); XCTAssertFalse(m.showsMachine); XCTAssertFalse(m.settings.graphics.showMachine); m.toggleMachine()
        try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "No Metal device"); try m.measureMachine(frames: 12, width: 640, height: 400)
        let n = m.machine.now; XCTAssertGreaterThan(n.framesPerSecond, 0); XCTAssertGreaterThan(n.frame, 0); XCTAssertEqual(n.particles, ParticleKind.ice.count); XCTAssertGreaterThan(n.particleTime, 0); XCTAssertGreaterThan(n.bodies, 0); XCTAssertGreaterThan(n.app, 10_000_000); XCTAssertGreaterThan(n.metal, 1_000_000); XCTAssertFalse(n.engine.isEmpty)
    }
    func testOldSettingsOpenWithTheNewParts() throws {
        let g = try JSONDecoder().decode(GraphicsSettings.self, from: JSONSerialization.data(withJSONObject: try { var d = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(GraphicsSettings())) as? [String: Any]); for k in ["showParticles", "showFlightDeck", "showMachine"] { d[k] = nil }; return d }())); XCTAssertTrue(g.showParticles); XCTAssertTrue(g.showFlightDeck); XCTAssertFalse(g.showMachine)
        var h = g; h.showParticles = false; h.showFlightDeck = false; h.showMachine = true; XCTAssertEqual(try JSONDecoder().decode(GraphicsSettings.self, from: JSONEncoder().encode(h)), h); let o = h.options(showOrbits: true, showTrajectory: true, showMarkers: true); XCTAssertFalse(o.showParticles); XCTAssertFalse(o.showFlightDeck)
    }

    // MARK: Showcase scenes

    func testSetPathsAreSmoothAndClearOfTheGround() throws {
        for f in [SkimFlight.clouds, .canyon, .rings(.campaignStart)] {
            let sim = Simulation(); var last: ShipState?, lowest = Double.infinity
            for i in stride(from: 0.0, through: f.seconds - 0.5, by: 0.5) {
                sim.follow(f, at: i); let s = sim.ship; XCTAssertEqual(s.reference, f.body); XCTAssertEqual(s.attitude.length, 1, accuracy: 1e-9)
                if f.body != .saturn { lowest = min(lowest, sim.readings.clearance) }
                if let l = last { let moved = s.local.position - l.local.position, flown = (s.local.velocity + l.local.velocity) * 0.25; XCTAssertLessThan((moved - flown).length, max(0.004, flown.length * 0.02), "Speed and place agree at \(i) s"); XCTAssertLessThan((s.attitude * l.attitude.inverse).angle, 0.12, "No jerks at \(i) s") }
                last = s
            }
            if f.body == .mars { XCTAssertTrue((0.10...0.30).contains(lowest), "\(lowest) km over the floor") }; if f.body == .earth { XCTAssertGreaterThan(lowest, 0.6) }
        }
        XCTAssertEqual(SkimFlight.canyon.ship(at: 31, like: Simulation().ship), SkimFlight.canyon.ship(at: 31, like: Simulation().ship))
    }
    func testTheDiveGoesThroughTheClouds() {
        let sim = Simulation(); sim.follow(.clouds, at: 0); XCTAssertGreaterThan(sim.readings.clearance, 5); sim.follow(.clouds, at: SkimFlight.clouds.seconds); XCTAssertLessThan(sim.readings.clearance, 1)
    }
    func testEveryShowpieceHasItsSeats() {
        XCTAssertEqual(ExplorationPreset.showpieces, [.ringSkim, .cloudDive, .canyonPass, .transferSweep, .entryEarth, .entryMars, .entryTitan, .entryVenus])
        let m = AppModel(still: true), before = m.simulation.snapshot
        for p in ExplorationPreset.showpieces {
            m.explore(p); XCTAssertGreaterThanOrEqual(p.seats.count, 3); XCTAssertEqual(m.stage.systems.rules, .freeFlight); XCTAssertTrue(m.stage.extensions.extensions.isEmpty)
            for v in p.seats.indices { m.chooseView(v); m.holdScene(at: 12); let s = m.deckScene([640, 400]); XCTAssertGreaterThanOrEqual(s.grains.reduce(0) { $0 + $1.frame.count }, p == .ringSkim || p == .transferSweep || p.isEntry ? 10_000 : 0, p.title); XCTAssertEqual(s.cockpit != nil, p.stage == .skim && v == 1, p.title) }
            m.perform(.warpUp); XCTAssertEqual(m.stage.requestedWarp, p.warp, "These scenes keep their own time")
        }
        XCTAssertEqual(m.simulation.snapshot, before, "The crew's own flight waits untouched")
    }
    func testASceneStartsAgainAtItsEnd() { let m = AppModel(still: true); m.explore(.canyonPass); m.holdScene(at: SkimFlight.canyon.seconds - 0.1); for _ in 0..<120 { m.playDeck(1.0 / 60) }; XCTAssertLessThan(m.stage.time - SkimFlight.canyon.start, 10) }

    // MARK: Live sweep

    func testTheSweepFollowsItsWindow() throws {
        let m = AppModel(still: true); m.explore(.transferSweep); m.holdScene(at: 0); let first = try XCTUnwrap(m.sweep.result), runs = m.sweep.runs; XCTAssertGreaterThanOrEqual(first.request.evaluations, 10_000)
        for _ in 0..<20 { m.playDeck(1.0 / 60) }
        XCTAssertEqual(m.sweep.runs, runs, "An unchanged launch window is reused instead of swept again")
        XCTAssertEqual(m.sweep.result?.request.departures.first, first.request.departures.first)
        for _ in 0..<180 { m.playDeck(1.0 / 60) }
        XCTAssertGreaterThan(m.sweep.runs, runs, "The window is searched again when it moves")
        XCTAssertLessThan(m.sweep.runs, runs + 20, "The sweep does not recompute on every frame")
        let later = try XCTUnwrap(m.sweep.result); XCTAssertNotEqual(first.request.departures.first, later.request.departures.first)
        let held = m.sweep.runs
        for _ in 0..<30 { m.playDeck(1.0 / 60) }
        XCTAssertEqual(m.sweep.runs, held, "Frames inside the same two-second step reuse the cached sweep")
        let plan = try XCTUnwrap(m.sweep.plan); XCTAssertEqual(plan.bodies.first, .earth); XCTAssertEqual(plan.bodies.last, .mars); XCTAssertTrue((60...900).contains(plan.duration / Astro.day)); XCTAssertGreaterThan(m.sweep.milliseconds, 0); XCTAssertGreaterThan(m.sweep.perSecond, 1e6)
    }
    func testThePlannerPageSweepsAnyRoute() throws {
        let m = AppModel(still: true)
        for r in SweepRoute.all { m.setSweep(route: r); XCTAssertNotNil(m.sweep.result, r.title); XCTAssertEqual(m.sweep.result?.request.evaluations, m.sweep.evaluations); if let p = m.sweep.plan { XCTAssertEqual(p.bodies, r.bodies) } }
        m.setSweep(route: SweepRoute.all[0]); m.setSweep(wait: 0, span: 800); let best = try XCTUnwrap(m.sweep.plan); m.pickSweep(SIMD2(0.9, 0.5)); if let p = m.sweep.plan { XCTAssertNotEqual(p.departure, best.departure) }; m.pickSweep(nil); XCTAssertEqual(m.sweep.plan?.departure, best.departure)
    }
    func testRunsAheadCoalescesAndStaysDeterministic() throws {
        // Determinism and exact parity on a 3-body CPU sweep.
        let req = SweepRequest(from: .earth, via: .mars, to: .jupiter, start: ExplorationPreset.transferSweep.date, span: 900 * Astro.day, side: 32)
        let first = CPUTrajectorySweeper().sweep(req), second = CPUTrajectorySweeper().sweep(req)
        XCTAssertEqual(first.cells, second.cells, "3-body CPU sweep must be deterministic")
        XCTAssertNotNil(first.best)

        // runsAhead must not duplicate an in-flight sweep or stall on repeated frames inside the same window.
        let m = AppModel(still: true)
        m.sweep.drawsPlot = false
        m.overlapCompute()
        m.explore(.transferSweep)
        m.chooseView(2)
        for _ in 0..<240 {
            m.playDeck(1.0 / 60)
            Thread.sleep(forTimeInterval: 0.002)
        }
        XCTAssertNotNil(m.sweep.result)
        XCTAssertGreaterThan(m.sweep.runs, 0)
        XCTAssertLessThan(m.sweep.runs, 10, "Background runsAhead sweep must coalesce instead of duplicating work")
    }
    func testDetailScaleMatchesInteractiveAndBenchmarkScenes() {
        let size = SIMD2<Float>(1280, 800), options = RenderOptions()
        let builder = SceneBuilder()
        // Core orbital flight stays at full scale.
        let leo = Simulation(); leo.issue(.place(.earth, altitude: 420)); leo.step(realSeconds: 1 / 60)
        XCTAssertEqual(builder.flight(leo, rig: .flight(.chase), size: size, options: options, clock: 0).detailScale, 1.0)
        // Earth sea hover scales to 0.76.
        let sea = Simulation(); sea.issue(.place(.earth, altitude: 0.01)); sea.step(realSeconds: 1 / 60)
        XCTAssertEqual(builder.flight(sea, rig: .flight(.chase), size: size, options: options, clock: 0).detailScale, 0.76, accuracy: 1e-6)
        // Mars touchdown scales to 0.84.
        let mars = Simulation(); mars.issue(.place(.mars, altitude: 0.02)); mars.step(realSeconds: 1 / 60)
        XCTAssertEqual(builder.flight(mars, rig: .flight(.chase), size: size, options: options, clock: 0).detailScale, 0.84, accuracy: 1e-6)
        // Interactive Auroras preset scales to 0.84, while Jovian showcase stays at 1.0.
        let m = AppModel(still: true)
        m.settings.graphics.qualityTier = .classic
        m.explore(.auroras)
        XCTAssertEqual(m.deckScene(size, clock: 0).detailScale, 0.84, accuracy: 1e-6)
        let jovian = AppModel(still: true)
        jovian.stageJovianShowcase(mode: .auroraAndGRS, showHUD: false)
        XCTAssertEqual(jovian.deckScene(size, clock: 0).detailScale, 1.0, accuracy: 1e-6)
        // Earth entry and Venus entry under Classic/default allowSceneDetailReduction
        let entry = AppModel(still: true); entry.explore(.entryEarth)
        entry.settings.graphics.qualityTier = .classic
        XCTAssertEqual(entry.deckScene(size, clock: 0).detailScale, 0.84, accuracy: 1e-6)
        // High tier keeps detailScale at 1.0 even on Earth entry and Earth sea hover
        var highOpts = options; highOpts.allowSceneDetailReduction = false; highOpts.qualityTier = .high; highOpts.atmosphereSteps = 16
        XCTAssertEqual(builder.flight(sea, rig: .flight(.chase), size: size, options: highOpts, clock: 0).detailScale, 1.0, accuracy: 1e-6)
        XCTAssertEqual(builder.flight(mars, rig: .flight(.chase), size: size, options: highOpts, clock: 0).detailScale, 1.0, accuracy: 1e-6)
        entry.settings.graphics.qualityTier = .high
        XCTAssertEqual(entry.deckScene(size, clock: 0).detailScale, 1.0, accuracy: 1e-6)
    }
}
