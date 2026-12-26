import Metal
import simd
import XCTest
@testable import HelioraCore
@testable import HelioraMetal

final class AirAndRingTests: XCTestCase {
    func testLightThroughAirIsBoundedAndFadesTowardsTheHorizon() throws {
        for id in Catalog.bodies.map(\.id) {
            guard let o = SkyOptics.of(id) else { continue }
            let r = Catalog.body(id).radius
            var last = Vec3(repeating: 0)
            for mu in [0.0, 0.1, 0.3, 0.6, 1.0] {
                let t = o.transmittance(height: 0, cosine: mu, radius: r)
                for k in 0..<3 { XCTAssertGreaterThanOrEqual(t[k], last[k] - 1e-9, id.name); XCTAssertLessThanOrEqual(t[k], 1 + 1e-9, id.name) }
                last = t
            }
            let high = o.transmittance(height: o.top * 0.8, cosine: 1, radius: r)
            for k in 0..<3 { XCTAssertGreaterThanOrEqual(high[k], last[k] - 1e-9, id.name) }
        }
        let earth = try XCTUnwrap(SkyOptics.of(.earth)), low = earth.transmittance(height: 0, cosine: 0.03, radius: 6371)
        XCTAssertGreaterThan(low.x, low.y); XCTAssertGreaterThan(low.y, low.z)
        XCTAssertLessThan(earth.light(height: 0, cosine: -0.4, radius: 6371).sun.length, 1e-3)
        XCTAssertNil(SkyOptics.of(.moon))
    }
    func testSaturnsRingsHaveTheirRealEdgesAndGaps() throws {
        for (km, band) in [(70_000.0, "D"), (80_000, "C"), (100_000, "B"), (130_000, "A")] { XCTAssertTrue(try XCTUnwrap(RingBands.band(km)).name.contains(band), "\(km)") }
        XCTAssertEqual(try XCTUnwrap(RingBands.saturn.first).inner, 66_900, accuracy: 100); XCTAssertGreaterThan(try XCTUnwrap(RingBands.saturn.last).outer, 140_000)
        let b = RingBands.saturn(at: 105_000).depth
        XCTAssertGreaterThan(b, 1); XCTAssertLessThan(RingBands.saturn(at: 119_500).depth, b * 0.3)
        let encke = try XCTUnwrap(RingBands.saturnGaps.first { $0.name.contains("Encke") })
        XCTAssertEqual(encke.center, 133_589, accuracy: 60); XCTAssertEqual(encke.width, 325, accuracy: 30)
        XCTAssertLessThan(RingBands.saturn(at: encke.center).depth, RingBands.saturn(at: encke.center - 700).depth * 0.2)
        XCTAssertTrue(RingBands.jupiter.contains { $0.inner <= 125_000 && $0.outer >= 128_000 })
    }
    func testGiantsAreFlattened() {
        for (id, f) in [(BodyID.jupiter, 0.0649), (.saturn, 0.098)] {
            let s = Catalog.body(id).figure
            XCTAssertEqual(s.flattening, f, accuracy: 0.001)
            XCTAssertEqual(s.radius(Vec3(0, 0, 1)) / s.radius(Vec3(1, 0, 0)), 1 - f, accuracy: 0.002)
        }
    }
    func testAShipCanFlyAmongTheRingIceAndReplaysTheSame() throws {
        let sim = Simulation()
        sim.startRecording()
        sim.submit(.placeInRings(.saturn))
        for _ in 0..<600 { sim.step(realSeconds: 1 / 60) }
        XCTAssertEqual(sim.ship.reference, .saturn)
        let p = sim.ship.local.position, pole = Catalog.body(.saturn).pole, z = p.dot(pole), r = (p - pole * z).length
        XCTAssertEqual(r, 112_400, accuracy: 60); XCTAssertLessThan(abs(z), 1)
        XCTAssertTrue(try XCTUnwrap(RingBands.band(r)).name.contains("B"))
        let recording = try XCTUnwrap(sim.stopRecording())
        XCTAssertTrue(recording.verify())
        let saved = try JSONDecoder().decode(SavedFlight.self, from: JSONEncoder().encode(sim.saved)), other = Simulation()
        other.restore(saved)
        XCTAssertLessThan((other.ship.local.position - p).length, 1e-6)
    }
    func testTheEyeOpensAtNightAndClosesInBrightLight() throws {
        try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "No Metal device")
        let renderer = try Renderer(), b = SceneBuilder(), size = SIMD2<Float>(320, 200)
        var seen: [Float] = []
        // One moment, all the way around the Earth.
        for longitude in stride(from: -180.0, to: 180, by: 45) {
            let sim = Simulation()
            sim.issue(.placeOver(.earth, SurfacePoint(latitude: 14, longitude: longitude), height: 9)); sim.advance(by: 1 / 60)
            _ = try renderer.image(b.flight(sim, rig: CameraRig(preset: .surface, yaw: 1, pitch: 0.1, distance: 90), size: size, options: RenderOptions(), clock: 0), width: 320, height: 200)
            seen.append(renderer.exposure.x)
        }
        XCTAssertLessThan(try XCTUnwrap(seen.min()) * 1.2, try XCTUnwrap(seen.max())); XCTAssertTrue(seen.allSatisfy { $0 >= 0.4 && $0 <= 3.01 })
    }
    /// While flying, the wide shadow maps take turns. The picture must match one with every map drawn afresh.
    func testShadowsThatTakeTurnsMatchFreshOnes() throws {
        try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "No Metal device")
        let renderer = try Renderer(), b = SceneBuilder(), w = 480, h = 300, sim = Simulation(time: SunClock.time(.mars, Landmark.direction(latitude: -4, longitude: 262), sun: 14, evening: false))
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]; d.storageMode = .shared
        let target = try XCTUnwrap(renderer.device.makeTexture(descriptor: d))
        for i in 0..<420 {
            sim.issue(.placeOver(.mars, SurfacePoint(latitude: -4 + Double(i) * 2e-6, longitude: 262), height: 0.4)); sim.advance(by: 1.0 / 60)
            let scene = b.flight(sim, rig: CameraRig(preset: .surface, yaw: 0.75 + Double(i) * 0.003, pitch: 0.10, distance: 90), size: SIMD2(Float(w), Float(h)), options: RenderOptions(), clock: 40)
            let c = try XCTUnwrap(renderer.queue.makeCommandBuffer())
            try renderer.encode(scene, into: target, commands: c, settles: true); c.commit(); c.waitUntilCompleted()
            guard i >= 418 else { continue }
            var live = [UInt8](repeating: 0, count: w * h * 4)
            target.getBytes(&live, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
            let fresh = try XCTUnwrap(renderer.image(scene, width: w, height: h).dataProvider?.data as Data?)
            let off = zip(live, fresh).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
            XCTAssertLessThan(Double(off) / Double(live.count), 0.4)
        }
    }
    func testSkiesRingsAndIceRender() throws {
        try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "No Metal device")
        let renderer = try Renderer(), b = SceneBuilder(), size = SIMD2<Float>(320, 200)
        let sim = Simulation()
        sim.issue(.placeOver(.earth, SurfacePoint(latitude: 14, longitude: -98), height: 9)); sim.advance(by: 1 / 60)
        let sky = b.flight(sim, rig: CameraRig(preset: .surface, yaw: 1, pitch: 0.1, distance: 90), size: size, options: RenderOptions(), clock: 0)
        XCTAssertTrue(try XCTUnwrap(sky.air).hasClouds); XCTAssertNotNil(sky.terrain)
        XCTAssertEqual(try renderer.image(sky, width: 320, height: 200).width, 320)
        sim.issue(.placeInRings(.saturn)); sim.advance(by: 1 / 60)
        let ice = b.flight(sim, rig: CameraRig.flight(.chase), size: size, options: RenderOptions(), clock: 0)
        XCTAssertNotNil(ice.ice); XCTAssertNil(ice.air)
        XCTAssertEqual(try renderer.image(ice, width: 320, height: 200).height, 200)
        XCTAssertGreaterThan(renderer.skyBytes, 0); XCTAssertLessThanOrEqual(renderer.skyBytes, 128 << 20); XCTAssertLessThanOrEqual(renderer.terrainUse.bytes, 768 << 20)
    }
}
