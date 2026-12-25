import simd
import XCTest
@testable import HelioraMetal
@testable import HelioraCore
@testable import HelioraUI

final class RenderTests: XCTestCase {
    private static let renderer = try? Renderer()
    private func renderer() throws -> Renderer { try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "No Metal device"); return try XCTUnwrap(RenderTests.renderer) }
    private func pixels(_ i: CGImage) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: i.width * i.height * 4)
        out.withUnsafeMutableBytes { CGContext(data: $0.baseAddress, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height)) }
        return out
    }
    func testShadersCompileFromSource() throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice()), library = try Resources.compile(device: device)
        XCTAssertGreaterThan(library.functionNames.count, 10)
        for n in library.functionNames { XCTAssertNotNil(library.makeFunction(name: n) ?? (try? library.makeFunction(name: n, constantValues: MTLFunctionConstantValues())), n) }
    }
    func testEveryBodyRenders() throws {
        let r = try renderer(), b = SceneBuilder()
        for id in BodyID.allCases {
            let p = pixels(try r.image(b.portrait(id, size: [160, 100], options: RenderOptions(), clock: 1, longitude: 0, sun: [-0.5, 0.3, 0.8]), width: 160, height: 100)), centre = (50 * 160 + 80) * 4
            XCTAssertGreaterThan(Int(p[centre]) + Int(p[centre + 1]) + Int(p[centre + 2]), 24, id.name)
        }
    }
    func testFlightAndOrreryRenderAtEveryQuality() throws {
        let r = try renderer(), b = SceneBuilder(), sim = Simulation()
        for samples in [1, 2, 4] { for q in AtmosphereQuality.allCases {
            var g = GraphicsSettings()
            g.samples = samples; g.atmosphere = q
            let o = g.options(showOrbits: true, showTrajectory: true, showMarkers: true), size = SIMD2<Float>(320, 200)
            for preset in CameraPreset.allCases { XCTAssertGreaterThan(pixels(try r.image(b.flight(sim, rig: .flight(preset), size: size, options: o, clock: 0), width: 320, height: 200)).filter { $0 > 60 && $0 < 255 }.count, 200, preset.rawValue) }
            _ = try r.image(b.orrery(sim, rig: .orrery, focus: .sol, size: size, options: o, clock: 0), width: 320, height: 200)
        } }
    }
    func testRenderIsRepeatable() throws {
        let r = try renderer(), b = SceneBuilder(), o = RenderOptions(), size = SIMD2<Float>(200, 120), halley = try XCTUnwrap(SkyEvents.perihelion(of: .halley, after: .campaignStart)).time
        for (name, scene) in [("earth", b.portrait(.earth, size: size, options: o, clock: 3, longitude: 10, sun: [-0.5, 0.3, 0.8])), ("mars", b.portrait(.mars, size: size, options: o, clock: 3, longitude: 10, sun: [-0.5, 0.3, 0.8])),
                              ("saturn", b.closeUp(.saturn, at: .campaignStart, phase: 130, tilt: 30, size: size, options: o, clock: 3)), ("enceladus", b.closeUp(.enceladus, at: .campaignStart, phase: 146, size: size, options: o, clock: 3)),
                              ("halley", b.closeUp(.halley, at: halley, phase: 60, tilt: 20, distance: 2.5e6, size: size, options: o, clock: 3)), ("flight", b.flight(Simulation(), rig: .flight(.chase), size: size, options: o, clock: 3))] {
        let first = pixels(try r.image(scene, width: 200, height: 120))
        for n in 0..<6 {
            let again = pixels(try r.image(scene, width: 200, height: 120)), off = zip(first, again).map { abs(Int($0) - Int($1)) }
            XCTAssertEqual(off.max(), 0, "\(name) \(n): \(off.filter { $0 > 0 }.count) values differ, first at \(off.firstIndex { $0 > 0 } ?? -1)")
        }
        }
    }
    func testProjectionCentresTheTarget() throws {
        let c = CameraPose(position: .zero, forward: [1, 0, 0], up: [0, 0, 1], fieldOfView: 40, near: 0.01)
        let p = try XCTUnwrap(c.project([100, 0, 0], aspect: 1.6))
        XCTAssertEqual(p.x, 0.5, accuracy: 1e-9); XCTAssertEqual(p.y, 0.5, accuracy: 1e-9); XCTAssertNil(c.project([-1, 0, 0], aspect: 1.6))
        XCTAssertLessThan(c.project([100, 0, 10], aspect: 1.6)!.y, 0.5)
    }
    /// Mean brightness of a picture, by colour.
    private func mean(_ i: CGImage) -> SIMD3<Double> {
        let p = pixels(i)
        var s = SIMD3<Double>()
        for k in stride(from: 0, to: p.count, by: 4) { s += SIMD3(Double(p[k]), Double(p[k + 1]), Double(p[k + 2])) }
        return s / Double(p.count / 4)
    }
    private func view(_ b: SceneBuilder, _ id: BodyID, at t: SimulationTime, phase: Double, tilt: Double = 0, effects: Bool = true) throws -> CGImage {
        var o = RenderOptions()
        o.showEffects = effects; o.bloom = 0
        return try renderer().image(b.closeUp(id, at: t, phase: phase, tilt: tilt, fill: 0.8, size: [320, 200], options: o, clock: 2), width: 320, height: 200)
    }
    func testLunarEclipseDarkensAndReddensTheMoon() throws {
        let b = SceneBuilder(), e = try XCTUnwrap(SkyEvents.eclipse(on: .moon, by: .earth, after: .campaignStart))
        let during = mean(try view(b, .moon, at: e.time, phase: 8)), before = mean(try view(b, .moon, at: e.time + -86400, phase: 8))
        XCTAssertLessThan(during.x + during.y + during.z, (before.x + before.y + before.z) * 0.6)
        XCTAssertGreaterThan(during.x / during.z, before.x / before.z * 1.5)
    }
    func testMoonShadowDarkensJupiter() throws {
        let b = SceneBuilder(), e = try XCTUnwrap(SkyEvents.eclipse(on: .jupiter, by: .io, after: .campaignStart))
        // The small dark disc only exists while Io stands between Jupiter and the Sun.
        func darkest(_ t: SimulationTime) throws -> Int {
            let p = pixels(try view(b, .jupiter, at: t, phase: 0)); var low = 765
            for y in 60..<140 { for x in 120..<200 { let k = (y * 320 + x) * 4; low = min(low, Int(p[k]) + Int(p[k + 1]) + Int(p[k + 2])) } }
            return low
        }
        XCTAssertLessThan(try darkest(e.time), try darkest(e.time + 6 * 3600) / 2)
    }
    func testAurorasAndJetsFollowTheirSwitch() throws {
        let b = SceneBuilder(), t = SimulationTime.campaignStart
        for (id, phase, tilt) in [(BodyID.jupiter, 125.0, 32.0), (.enceladus, 146, -6), (.earth, 150, 60)] {
            let on = mean(try view(b, id, at: t, phase: phase, tilt: tilt)), off = mean(try view(b, id, at: t, phase: phase, tilt: tilt, effects: false))
            XCTAssertGreaterThan(on.x + on.y + on.z, off.x + off.y + off.z, id.name)
        }
    }
    func testTelescopeCentresItsTarget() throws {
        let r = try renderer(), b = SceneBuilder(), sim = Simulation()
        for id in [BodyID.saturn, .jupiter, .pluto, .moon] {
            let power = Telescope.fitting(arcseconds: SceneBuilder.telescopeWidth(id, from: sim.shipState.position, in: sim.ephemeris))
            let p = pixels(try r.image(b.telescope(sim, target: id, power: power, size: [240, 150], options: RenderOptions(), clock: 0), width: 240, height: 150)), k = (75 * 240 + 120) * 4
            XCTAssertGreaterThan(Int(p[k]) + Int(p[k + 1]) + Int(p[k + 2]), 24, id.name)
        }
    }
    func testHiddenBodiesHaveNoName() {
        let sim = Simulation(), b = SceneBuilder()
        // From behind the Moon, looking at the Earth: the Moon covers it.
        let moon = sim.ephemeris[.moon].position, away = (moon - sim.ephemeris[.earth].position).normalizedOrZero
        func names(_ side: Double) -> [BodyID] { b.flight(sim, rig: .flight(.chase), pose: CameraPose(position: moon + away * side * 4000, forward: -away * side, up: [0, 0, 1], fieldOfView: 60, near: 0.01), size: [320, 200], options: RenderOptions(), clock: 0).labels.compactMap(\.body) }
        sim.issue(.place(.moon, altitude: 2000)); sim.issue(.target(.mars))
        XCTAssertFalse(names(1).contains(.earth))
    }
    func testStatistics() {
        let s = FrameStatistics(name: "t", device: "d", width: 1, height: 1, samples: (1...100).map(Double.init), gpu: [1])
        XCTAssertEqual(s.p50, 50); XCTAssertEqual(s.p95, 95); XCTAssertEqual(s.p99, 99); XCTAssertEqual(s.average, 50.5)
    }
}
