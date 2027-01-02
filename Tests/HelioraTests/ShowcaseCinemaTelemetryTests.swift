import CoreGraphics
import Foundation
import HelioraCore
import HelioraMetal
import Metal
import XCTest

final class ShowcaseCinemaTelemetryTests: XCTestCase {
    private static let renderer = try? Renderer()

    private func pixels(_ image: CGImage) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: image.width * image.height * 4)
        out.withUnsafeMutableBytes {
            CGContext(
                data: $0.baseAddress,
                width: image.width,
                height: image.height,
                bitsPerComponent: 8,
                bytesPerRow: image.width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return out
    }

    func testAutopilotShowcaseTourChaptersAndTransitions() {
        var tour = AutopilotShowcaseTourState()
        XCTAssertFalse(tour.isActive)
        tour.start(at: .cometFlyby)
        XCTAssertTrue(tour.isActive)
        XCTAssertEqual(tour.chapter, .cometFlyby)
        XCTAssertEqual(AutopilotTourChapter.allCases.count, 5)

        let changed1 = tour.step(seconds: 9.0)
        XCTAssertFalse(changed1)
        XCTAssertEqual(tour.chapterProgress, 0.5, accuracy: 1e-4)

        let changed2 = tour.step(seconds: 10.0)
        XCTAssertTrue(changed2)
        XCTAssertEqual(tour.chapter, .saturnRings)

        tour.togglePause()
        XCTAssertTrue(tour.isPaused)
        XCTAssertFalse(tour.step(seconds: 30.0))

        tour.previousChapter()
        XCTAssertEqual(tour.chapter, .cometFlyby)
        tour.stop()
        XCTAssertFalse(tour.isActive)
    }

    func testCinemaModeDeterministicPostProcessUniforms() {
        var cinema = CinemaModeState()
        XCTAssertEqual(cinema.metalVector.x, 1.0, accuracy: 1e-5)
        XCTAssertEqual(cinema.metalVector.y, 0.0, accuracy: 1e-5)
        XCTAssertEqual(cinema.metalVector.w, 0.0, accuracy: 1e-5)

        cinema.isActive = true
        cinema.exposureEV = 1.0
        cinema.dofStrength = 0.35
        cinema.vignetteStrength = 0.48
        cinema.letterbox = true
        let vec = cinema.metalVector
        XCTAssertEqual(vec.x, 2.0, accuracy: 1e-4)
        XCTAssertEqual(vec.y, 0.35, accuracy: 1e-5)
        XCTAssertEqual(vec.z, 0.48, accuracy: 1e-5)
        XCTAssertGreaterThan(vec.w, 0.14)

        cinema.letterbox = false
        XCTAssertEqual(cinema.metalVector.w, 0.0, accuracy: 1e-5)
        XCTAssertEqual(CinemaCameraPreset.allCases.count, 5)
    }

    func testCinemaLetterboxMetalRenderProducesOpaqueBlackBars() throws {
        try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "No Metal device")
        let renderer = try XCTUnwrap(Self.renderer)
        let width = 320, height = 200
        let sim = Simulation()
        let earth = Catalog.body(.earth)
        let sun = -sim.ephemeris[.earth].position.normalizedOrZero
        let side = sun.cross(earth.pole).normalizedOrZero
        let up = (sun * 0.6 + side * 0.8).normalizedOrZero
        let along = (earth.pole - up * earth.pole.dot(up)).normalizedOrZero
        let r = earth.radius + 900.0
        sim.issue(.placeInOrbit(.earth, StateVector(position: up * r, velocity: along * (earth.mu / r).squareRoot())))
        let pose = CameraPose(position: sim.shipState.position + up * 1200.0, forward: -up, up: along, fieldOfView: 54, near: 0.05)
        let builder = SceneBuilder()
        let options = RenderOptions()
        let size = SIMD2<Float>(Float(width), Float(height))

        sim.cinemaMode.isActive = true
        sim.cinemaMode.letterbox = true
        let boxedScene = builder.flight(sim, rig: .flight(.orbit), pose: pose, size: size, options: options, clock: 5)
        XCTAssertGreaterThan(boxedScene.cinemaFX.w, 0.14)
        let boxedImg = try renderer.image(boxedScene, width: width, height: height)
        let boxed = pixels(boxedImg)

        for y in [4, 16, height - 17, height - 5] {
            for x in stride(from: 8, to: width - 8, by: 16) {
                let idx = (y * width + x) * 4
                XCTAssertEqual(boxed[idx], 0, "Expected black letterbox R at (\(x),\(y))")
                XCTAssertEqual(boxed[idx + 1], 0, "Expected black letterbox G at (\(x),\(y))")
                XCTAssertEqual(boxed[idx + 2], 0, "Expected black letterbox B at (\(x),\(y))")
                XCTAssertEqual(boxed[idx + 3], 255, "Expected opaque letterbox alpha at (\(x),\(y))")
            }
        }

        sim.cinemaMode.letterbox = false
        let fullScene = builder.flight(sim, rig: .flight(.orbit), pose: pose, size: size, options: options, clock: 5)
        XCTAssertEqual(fullScene.cinemaFX.w, 0.0, accuracy: 1e-5)
        let fullImg = try renderer.image(fullScene, width: width, height: height)
        let full = pixels(fullImg)
        XCTAssertNotEqual(boxed, full, "Toggling 2.39:1 letterbox must change rendered viewport output")
    }

    func testSelfCheckJSONPayloadIsPureAndValid() throws {
        let jsonText = try SelfCheckJSONReport.encodeJSON(
            tabs: ["Flight Deck", "Solar Orrery", "Maneuver Planner", "Solar Atlas", "Ship Engineering", "Settings"],
            elapsedSeconds: 42.125
        )
        let trimmed = jsonText.trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertTrue(trimmed.hasPrefix("{"), "JSON stdout must begin with '{'")
        XCTAssertTrue(trimmed.hasSuffix("}"), "JSON stdout must end with '}'")

        let data = try XCTUnwrap(trimmed.data(using: .utf8))
        let parsed = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(parsed["status"] as? String, "passed")
        XCTAssertEqual(parsed["version"] as? String, "1.16.0")
        XCTAssertEqual(parsed["build"] as? Int, 31)
        let subsystems = try XCTUnwrap(parsed["subsystems"] as? [String: Any])
        XCTAssertEqual(subsystems["staging200Parked"] as? Bool, true)
        XCTAssertEqual(subsystems["cinemaMode"] as? Bool, true)
    }

    func testTelemetryLabSnapshotStoresRealMetrics() {
        let snap = TelemetryLabSnapshot(
            gpuName: "Apple M1",
            frameTimeMs: 9.8,
            fps: 102.0,
            drawCalls: 24,
            instanceCount: 312,
            particleCount: 1400,
            computeBackend: "MLX GPU",
            usesGPU: true,
            lastSpectralMs: 1.4,
            lastRendezvousMs: 4.1,
            lastTerrainPathMs: 5.8,
            residentMemoryMB: 214.5
        )
        XCTAssertEqual(snap.gpuName, "Apple M1")
        XCTAssertTrue(snap.usesGPU)
        XCTAssertGreaterThan(snap.fps, 60)
        XCTAssertEqual(snap.drawCalls, 24)
        XCTAssertEqual(snap.residentMemoryMB, 214.5, accuracy: 1e-6)
    }
}
