import CoreGraphics
import simd
import XCTest
@testable import HelioraCore
@testable import HelioraMetal

/// Light on the hull, exhaust, thrusters, entry gas and the finishing pass of 1.7.0.
final class LightAndGasTests: XCTestCase {
    private static let renderer = try? Renderer()
    private func renderer() throws -> Renderer { try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "No Metal device"); return try XCTUnwrap(LightAndGasTests.renderer) }
    private let wide = 320, high = 200
    private var size: SIMD2<Float> { SIMD2(Float(wide), Float(high)) }
    private func bytes(_ s: RenderScene) throws -> [UInt8] {
        let i = try renderer().image(s, width: wide, height: high)
        var out = [UInt8](repeating: 0, count: wide * high * 4)
        out.withUnsafeMutableBytes { CGContext(data: $0.baseAddress, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: wide * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(i, in: CGRect(x: 0, y: 0, width: wide, height: high)) }
        return out
    }
    /// Mean colour of the pixels that differ between two pictures, first minus second, and how many there are.
    private func added(_ a: [UInt8], _ b: [UInt8]) -> (SIMD3<Double>, Int) {
        var s = SIMD3<Double>(), n = 0
        for k in stride(from: 0, to: a.count, by: 4) {
            let d = SIMD3(Double(a[k]) - Double(b[k]), Double(a[k + 1]) - Double(b[k + 1]), Double(a[k + 2]) - Double(b[k + 2]))
            if simd_reduce_max(simd_abs(d)) > 3 { s += d; n += 1 }
        }
        return (n > 0 ? s / Double(n) : s, n)
    }
    /// The ship over a world with the Sun low on one side, and a camera that sees its underside.
    private func over(_ id: BodyID, height: Double, throttle: Double = 0, input: FlightInput = FlightInput()) -> (Simulation, CameraPose) {
        let sim = Simulation(), body = Catalog.body(id), sun = -sim.ephemeris[id].position.normalizedOrZero, side = sun.cross(body.pole).normalizedOrZero
        let up = (sun * 0.5 + side * 0.866).normalizedOrZero, along = (body.pole - up * body.pole.dot(up)).normalizedOrZero, r = body.radius + height
        sim.issue(.placeInOrbit(id, StateVector(position: up * r, velocity: along * (body.mu / r).squareRoot())))
        sim.issue(.hold(.free)); sim.setAttitude(.looking(along: along, up: up)); sim.issue(.throttle(throttle)); sim.issue(.steer(input))
        for _ in 0..<4 { sim.advance(by: 1.0 / 60) }
        let out = (along * 0.3 + up.cross(along) * 0.8 - up * 0.52).normalizedOrZero
        return (sim, CameraPose(position: sim.shipState.position + out * 0.1, forward: -out, up: up, fieldOfView: 44, near: 0.002))
    }
    private func scene(_ s: (Simulation, CameraPose)) -> RenderScene {
        var o = RenderOptions()
        o.showNavigation = false; o.showMarkers = false; o.showOrbits = false; o.showStations = false; o.showSwarm = false
        return SceneBuilder().flight(s.0, rig: .flight(.orbit), pose: s.1, size: size, options: o, clock: 5)
    }

    // MARK: Light from worlds

    func testPhaseLawOfARoundWorld() {
        XCTAssertEqual(PlanetGlow.phase(0), 1, accuracy: 1e-12)
        XCTAssertEqual(PlanetGlow.phase(.pi / 2), 1 / .pi, accuracy: 1e-12)
        XCTAssertEqual(PlanetGlow.phase(.pi), 0, accuracy: 1e-12)
        for i in 0..<30 { XCTAssertGreaterThan(PlanetGlow.phase(Double(i) * 0.1), PlanetGlow.phase(Double(i + 1) * 0.1)) }
    }
    func testBounceLightFallsWithDistanceAndDiesOverTheNightSide() {
        func glow(_ far: Double, _ way: Vec3) -> PlanetGlow { PlanetGlow(.earth, from: way * far, center: .zero, radius: 6371, sun: [1, 0, 0]) }
        func power(_ g: PlanetGlow) -> Double { Double(simd_reduce_max(g.light)) * g.share }
        XCTAssertGreaterThan(power(glow(7000, [1, 0, 0])), power(glow(14_000, [1, 0, 0])) * 2)
        XCTAssertGreaterThan(power(glow(7000, [1, 0, 0])), 0.2)
        XCTAssertLessThan(power(glow(7000, [-1, 0, 0])), power(glow(7000, [1, 0, 0])) * 0.02)
        XCTAssertEqual(glow(7000, [1, 0, 0]).sine, 6371.0 / 7000, accuracy: 1e-9)
    }
    func testEachWorldThrowsBackItsOwnColour() {
        let earth = PlanetGlow.ground(.earth), mars = PlanetGlow.ground(.mars), jupiter = PlanetGlow.ground(.jupiter), saturn = PlanetGlow.ground(.saturn), moon = PlanetGlow.ground(.moon)
        XCTAssertGreaterThan(earth.z, earth.x * 1.4)
        XCTAssertGreaterThan(mars.x, mars.z * 3)
        XCTAssertGreaterThan(jupiter.x, jupiter.z * 1.5); XCTAssertGreaterThan(saturn.x, saturn.z * 1.5)
        XCTAssertLessThan((moon.max() - moon.min()) / moon.max(), 0.12)
        for id in BodyID.allCases where id != .sol { XCTAssertGreaterThan(PlanetGlow.ground(id).min(), 0, id.name); XCTAssertLessThan(PlanetGlow.ground(id).max(), 1, id.name) }
        XCTAssertEqual(PlanetGlow.ground(.sol), .zero)
    }
    func testTheNearestLitWorldLightsTheShip() throws {
        let (sim, _) = over(.mars, height: 400), g = try XCTUnwrap(PlanetGlow.strongest(at: sim.shipState.position, in: sim.ephemeris))
        XCTAssertEqual(g.ground, PlanetGlow.ground(.mars))
        XCTAssertGreaterThan(g.towards.dot((sim.ephemeris[.mars].position - sim.shipState.position).normalizedOrZero), 0.7)
        XCTAssertNil(PlanetGlow.strongest(at: [4e8, 3e8, 2e8], in: sim.ephemeris), "Far from every world there is no bounce")
    }
    func testBounceLightReachesTheHullInThePicture() throws {
        for (id, blue) in [(BodyID.earth, true), (.mars, false)] {
            let lit = scene(over(id, height: 400))
            var dark = lit
            dark.frame.planetColor = .zero; dark.frame.planetAlbedo = .zero; dark.frame.planetLight.w = 0
            let (c, n) = added(try bytes(lit), try bytes(dark))
            XCTAssertGreaterThan(n, 400, id.name)
            XCTAssertGreaterThan(blue ? c.z : c.x, blue ? c.x : c.z, "\(id.name) \(c)")
        }
    }

    // MARK: Thrusters

    func testPortsGiveThePushAndTheTurnThatWereAskedFor() {
        let axes: [SIMD3<Float>] = [[1, 0, 0], [0, 1, 0], [0, 0, 1]]
        for a in axes { for s: Float in [-0.6, 0.6] {
            let turn = ReactionControl.result(ReactionControl.openings(push: .zero, turn: a * s))
            XCTAssertGreaterThan(simd_dot(turn.turn, a * s), 0.05, "turn \(a * s)"); XCTAssertGreaterThan(simd_dot(simd_normalize(turn.turn), a * (s > 0 ? 1 : -1)), 0.75, "turn \(a * s): \(turn)")
            let push = ReactionControl.result(ReactionControl.openings(push: a * s, turn: .zero))
            XCTAssertGreaterThan(simd_dot(simd_normalize(push.push), a * (s > 0 ? 1 : -1)), 0.75, "push \(a * s): \(push)")
        } }
    }
    func testPortsOnlyPushAndBrokenOnesStayShut() {
        XCTAssertEqual(ReactionControl.ports.count, 16)
        XCTAssertTrue(ReactionControl.openings(push: .zero, turn: .zero).allSatisfy { $0 == 0 })
        for i in 0..<40 {
            let t = Float(i), push = SIMD3<Float>(sin(t), cos(t * 1.7), sin(t * 2.3)), turn = SIMD3<Float>(cos(t * 0.9), sin(t * 1.3), cos(t * 2.1))
            let open = ReactionControl.openings(push: push, turn: turn), hurt = ReactionControl.openings(push: push, turn: turn) { $0 % 4 == 0 ? 0 : 1 }
            XCTAssertTrue(open.allSatisfy { $0 >= 0 && $0 <= 1 }); XCTAssertTrue(hurt.indices.allSatisfy { $0 % 4 != 0 || hurt[$0] == 0 })
        }
    }
    func testPuffsShowOnlyWhileTheShipSteers() throws {
        let steer = scene(over(.earth, height: 900, input: FlightInput(rotation: [0.9, 0.5, -0.9], translation: [0, 0, 0.5]))), still = scene(over(.earth, height: 900))
        XCTAssertGreaterThan(steer.plumes.filter { Int($0.shape.x) == 1 }.count, 2); XCTAssertEqual(still.plumes.filter { Int($0.shape.x) == 1 }.count, 0)
    }

    // MARK: Drive

    func testTheTorchGlowsBlueWhiteAndFollowsTheThrottle() throws {
        let full = scene(over(.earth, height: 900, throttle: 1)), half = scene(over(.earth, height: 900, throttle: 0.4)), off = scene(over(.earth, height: 900))
        func torch(_ s: RenderScene) -> PlumeInstance? { s.plumes.first { Int($0.shape.x) == 0 } }
        XCTAssertNil(torch(off)); XCTAssertTrue(off.hotGas.isEmpty)
        let a = try XCTUnwrap(torch(full)), b = try XCTUnwrap(torch(half))
        XCTAssertGreaterThan(a.origin.w * a.color.w, b.origin.w * b.color.w); XCTAssertFalse(full.hotGas.isEmpty)
        var cold = full
        cold.plumes = []
        let (c, n) = added(try bytes(full), try bytes(cold))
        XCTAssertGreaterThan(n, 100); XCTAssertGreaterThan(c.z, c.x)
    }

    // MARK: Entry

    func testShockStandsCloserAsTheShipGetsFaster() {
        func f(_ mach: Double, _ heat: Double = 1, _ density: Double = 1e-4) -> EntryFlow { EntryFlow(mach: mach, density: density, heating: heat) }
        XCTAssertEqual(f(25).standoff, 0.143 * exp(3.24 / 625), accuracy: 1e-12)
        XCTAssertGreaterThan(f(3).standoff, f(6).standoff); XCTAssertGreaterThan(f(6).standoff, f(25).standoff)
        XCTAssertEqual(f(6).ions, 0); XCTAssertEqual(f(25).ions, 1, accuracy: 1e-9)
        XCTAssertEqual(f(25, 0).level, 0); XCTAssertEqual(f(4).trail, 0)
        XCTAssertGreaterThan(f(25, 1, 1e-5).trail, f(25, 1, 1e-3).trail); XCTAssertGreaterThan(f(25, 1).trail, f(25, 0.1).trail)
        for m in stride(from: 0.0, through: 60, by: 1) { for h in [0, 0.1, 1, 30] { let e = f(m, h, 0); for v in [e.standoff, e.ions, e.level, e.trail, e.shimmer] { XCTAssertTrue(v.isFinite && v >= 0) } } }
    }

    // MARK: Finish

    func testGlareSitsOnTheSunAndLeavesWhenItIsBehind() throws {
        let b = SceneBuilder(), t = SimulationTime.campaignStart
        let facing = PostEffects.uniforms(for: b.closeUp(.jupiter, at: t, phase: 173, tilt: 2.6, fill: 0.62, size: size, options: RenderOptions(), clock: 1), aspect: 1.6)
        XCTAssertGreaterThan(facing.sun.w, 0); XCTAssertGreaterThan(facing.sun.x, 0); XCTAssertLessThan(facing.sun.x, 1)
        XCTAssertEqual(PostEffects.uniforms(for: b.closeUp(.jupiter, at: t, phase: 20, size: size, options: RenderOptions(), clock: 1), aspect: 1.6).sun.w, 0)
    }
    func testNothingIsBurntOutOrBrokenInTheNewScenes() throws {
        let b = SceneBuilder(), t = SimulationTime.campaignStart
        for s in [scene(over(.earth, height: 420, throttle: 1)), b.closeUp(.saturn, at: t, phase: 156, tilt: 11, size: size, options: RenderOptions(), clock: 2), b.closeUp(.mars, at: t, phase: 58, distance: 3800, size: size, options: RenderOptions(), clock: 2, level: true)] {
            let p = try bytes(s), white = stride(from: 0, to: p.count, by: 4).filter { p[$0] > 252 && p[$0 + 1] > 252 && p[$0 + 2] > 252 }.count
            XCTAssertLessThan(Double(white) / Double(wide * high), 0.05)
            XCTAssertGreaterThan(Set(p).count, 60)
        }
    }

    // MARK: Landforms in view

    func testLeavingOutHiddenLandformsKeepsThePicture() throws {
        let b = SceneBuilder(), t = SimulationTime.campaignStart
        for (id, height) in [(BodyID.moon, 0.16), (.mars, 0.3), (.europa, 0.75), (.mercury, 1.5)] {
            let s = b.closeUp(id, at: t, phase: 62, tilt: -10, distance: Catalog.body(id).radius * (1 + height), size: size, options: RenderOptions(), clock: 1)
            let ball = try XCTUnwrap(s.spheres.max { $0.center.w / simd_length($0.center) < $1.center.w / simd_length($1.center) }), first = Int(ball.ground.x), all = LandformList.shared.values[first..<first + Int(ball.ground.y)]
            let seen = LandformView.seen(all, on: ball, frame: s.frame)
            XCTAssertLessThan(seen.count, all.count, id.name)
            // Every landform whose middle is in view is kept.
            for l in all {
                let out = SIMD3(ball.axisX.x, ball.axisX.y, ball.axisX.z) * l.direction.x + SIMD3(ball.axisY.x, ball.axisY.y, ball.axisY.z) * l.direction.y + SIMD3(ball.axisZ.x, ball.axisZ.y, ball.axisZ.z) * l.direction.z
                let p = SIMD3(ball.center.x, ball.center.y, ball.center.z) + out * ball.center.w, c = s.frame.viewProjection * SIMD4(p, 1)
                guard simd_dot(out, -p) > 0, c.w > 0, abs(c.x) < c.w, abs(c.y) < c.w else { continue }
                XCTAssertTrue(seen.contains { $0.direction == l.direction }, id.name)
            }
        }
    }
}
