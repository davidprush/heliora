import HelioraAudio
import HelioraCore
import HelioraMetal
import HelioraMLX
import HelioraUI
import XCTest

final class DeepSpaceMasteryTests: XCTestCase {
    func testCometHelioraDualTailActivity() {
        let comet = ActiveComet.heliora2549
        XCTAssertEqual(comet.name, "Comet C/2549 Heliora")
        let cState = comet.state(at: .campaignStart)
        let tails = comet.tails(at: .campaignStart)
        XCTAssertTrue(tails.isActive)
        XCTAssertGreaterThan(tails.coma, 50_000)
        XCTAssertGreaterThan(tails.ion.length, 500_000)
        XCTAssertGreaterThan(tails.dust.length, 500_000)
        // Ion tail points anti-solar (dot with radial-outward position > 0.7).
        let out = cState.position.normalizedOrZero
        XCTAssertGreaterThan(tails.ion.normalizedOrZero.dot(out), 0.7)
    }

    func testAsteroidBeltWaypointsAndCluster() {
        XCTAssertEqual(BeltSurveyWaypoint.all.count, 3)
        let cluster = LocalAsteroidCluster(count: 96, spreadKm: 160, seed: 254911)
        XCTAssertEqual(cluster.rocks.count, 96)
        XCTAssertTrue(cluster.rocks.allSatisfy { $0.radiusKm > 0 && $0.glint >= 0.2 && $0.glint <= 1.0 })
    }

    func testEnceladusAndIoVolcanicPlumes() {
        XCTAssertGreaterThanOrEqual(Vent.of(.enceladus).count, 4)
        XCTAssertGreaterThanOrEqual(Vent.of(.io).count, 4)
    }

    func testCameraSuiteIncludesDockingAndFlyby() {
        XCTAssertTrue(CameraPreset.allCases.contains(.docking))
        XCTAssertTrue(CameraPreset.allCases.contains(.flyby))
        let dockRig = CameraRig.flight(.docking)
        let flybyRig = CameraRig.flight(.flyby)
        XCTAssertEqual(dockRig.preset, .docking)
        XCTAssertEqual(flybyRig.preset, .flyby)
    }

    func testSpectralScannerCPU() {
        let cpu = CPUSpectralAnalyzer()
        for body in [BodyID.halley, .enceladus, .io, .titan, .mars, .moon, .ceres] {
            let reading = cpu.analyze(body: body, phaseAngle: 0.6, distanceKm: 450, clock: 12.0)
            XCTAssertEqual(reading.reflectance.count, SpectralReading.bandCount)
            XCTAssertFalse(reading.usesGPU)
            XCTAssertNotNil(reading.anomaly)
            let comp = reading.composition
            XCTAssertEqual(comp.waterIce + comp.methane + comp.silicates + comp.ironNickel + comp.organics, 1.0, accuracy: 1e-4)
            XCTAssertTrue(reading.reflectance.allSatisfy { $0 >= 0.02 && $0 <= 1.0 })
        }
    }

    func testSpectralScannerMLXGPUParity() throws {
        guard ProcessInfo.processInfo.environment["HELIORA_GPU_PARITY"] == "1" else {
            throw XCTSkip("Set HELIORA_GPU_PARITY=1 to verify MLX GPU spectral scanner parity")
        }
        let cpu = CPUSpectralAnalyzer()
        let gpu = MLXSpectralAnalyzer()
        for body in [BodyID.halley, .enceladus, .titan, .mars] {
            let rCPU = cpu.analyze(body: body, phaseAngle: 0.72, distanceKm: 1200, clock: 5.5)
            let rGPU = try gpu.analyze(body: body, phaseAngle: 0.72, distanceKm: 1200, clock: 5.5)
            XCTAssertTrue(rGPU.usesGPU)
            XCTAssertEqual(rCPU.reflectance.count, rGPU.reflectance.count)
            for (a, b) in zip(rCPU.reflectance, rGPU.reflectance) {
                XCTAssertEqual(a, b, accuracy: 1e-4, "Spectral parity mismatch on \(body.rawValue)")
            }
        }
    }

    func testMultiBodyRoverOutpostsAndCoreDrill() {
        XCTAssertEqual(RoverWorld.allCases.count, 4)
        let sim = Simulation()
        for world in RoverWorld.allCases {
            let coords = world.coordinates
            let spot = SurfacePoint(latitude: coords.latitude, longitude: coords.longitude)
            sim.issue(.placeOnGround(world.body, spot, heading: 0.3))
            sim.deployRover()
            XCTAssertTrue(sim.rover.isDeployed)
            let sample = sim.drillCoreSample()
            XCTAssertNotNil(sample)
            XCTAssertEqual(sample?.body, world.body)
            let profile = sim.roverElevationProfile(samples: 12)
            XCTAssertEqual(profile.count, 12)
            let link = sim.roverTelemetryLink()
            XCTAssertTrue(link.isLocked)
            XCTAssertGreaterThan(link.uplinkKbps, 100)
        }
    }

    func testProceduralAudioVoicesAndSilentDefault() {
        let settings = AudioSettings()
        XCTAssertFalse(settings.isOn)
        XCTAssertEqual(settings.gain(.exterior), 0)
        let voice = RoverServoVoice()
        var buffer = [Float](repeating: 0, count: 256)
        buffer.withUnsafeMutableBufferPointer { ptr in
            voice.render(into: ptr, sampleRate: 48_000, levels: SoundLevels(roverSpeed: 0.8))
        }
        XCTAssertGreaterThan(buffer.map(abs).max() ?? 0, 0.001)
        XCTAssertGreaterThan(Chime.dockingLatch.duration, 0.3)
        XCTAssertGreaterThan(Chime.spectralScan.duration, 0.3)
    }

    @MainActor
    func testShowcasePresetsAndStaging200RemainsParked() {
        XCTAssertEqual(ShowcasePreset.allCases.count, 6)
        let model = AppModel(quiet: true)
        XCTAssertFalse(model.simulation.systems.rules.hasSystems)
        XCTAssertFalse(model.isSoundOn)
        for preset in ShowcasePreset.allCases {
            model.launchShowcasePreset(preset)
            XCTAssertEqual(model.activeShowcasePreset, preset)
            XCTAssertFalse(model.simulation.systems.rules.hasSystems)
        }
        model.takeoverFromShowcase()
        XCTAssertNil(model.activeShowcasePreset)
    }
}
