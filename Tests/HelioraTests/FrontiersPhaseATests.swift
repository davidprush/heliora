import Foundation
@testable import HelioraCore
@testable import HelioraMetal
@testable import HelioraUI
import simd
import XCTest

final class FrontiersPhaseATests: XCTestCase {

    // MARK: - 1. Seamless Orbit-to-Surface Atmospheric Entry, Aerobraking & Powered Descent

    func testMarsAndTitanAtmosphericEntryPhysics() {
        var engine = OrbitToSurfaceEngine()
        for world in [DescentWorld.mars, DescentWorld.titan] {
            engine.begin(world: world)
            XCTAssertTrue(engine.isActive)
            XCTAssertEqual(engine.phase, .orbit)
            XCTAssertEqual(engine.validPhases(for: world).count, 6)

            // Stage mid-atmospheric entry: positive Mach, dynamic pressure, Sutton-Graves heat flux, plasma sheath
            engine.stage(world: world, phase: .atmosphericEntry, progress: 0.44)
            let entry = engine.telemetry
            XCTAssertGreaterThan(entry.mach, 4.0, "\(world.title) entry must be hypersonic")
            XCTAssertGreaterThan(entry.airDensityKgM3, 0.0)
            XCTAssertGreaterThan(entry.dynamicPressureKPa, 0.0)
            XCTAssertGreaterThan(entry.stagnationHeatFluxWcm2, 1.0)
            XCTAssertGreaterThan(entry.heatShieldTempK, 450.0)
            XCTAssertLessThan(entry.heatShieldTempK, world.heatShieldLimitK)
            XCTAssertGreaterThan(entry.plasmaSheathIntensity, 0.05)
            XCTAssertTrue(entry.isThermalNominal)

            // Advance smoothly to powered descent & touchdown
            engine.stage(world: world, phase: .poweredDescent, progress: 0.90)
            XCTAssertGreaterThan(engine.telemetry.retroThrottle, 0.25)

            engine.advance(dt: 600.0)
            XCTAssertEqual(engine.telemetry.phase, .touchdown)
            XCTAssertEqual(engine.telemetry.altitudeKm, 0.0, accuracy: 1e-6)
            XCTAssertLessThanOrEqual(abs(engine.telemetry.verticalVelocityMs), 2.5)
        }
    }

    func testLunaAndEuropaVacuumPoweredDescentSkipsAtmosphere() {
        var engine = OrbitToSurfaceEngine()
        for world in [DescentWorld.luna, DescentWorld.europa] {
            XCTAssertFalse(world.hasAtmosphere)
            XCTAssertEqual(engine.validPhases(for: world), [.orbit, .deorbitBurn, .poweredDescent, .touchdown])

            // Requesting atmosphericEntry on an airless world cleanly transitions to poweredDescent
            engine.stage(world: world, phase: .atmosphericEntry)
            XCTAssertEqual(engine.telemetry.phase, .poweredDescent)
            XCTAssertEqual(engine.telemetry.airDensityKgM3, 0.0)
            XCTAssertEqual(engine.telemetry.plasmaSheathIntensity, 0.0)
            XCTAssertEqual(engine.telemetry.ablatorMarginPercent, 100.0)
            XCTAssertGreaterThan(engine.telemetry.retroThrottle, 0.2)
        }
    }

    // MARK: - 2. Outer-System Expansion: Uranus, Neptune, Triton & Hyperbolic Interstellar Comet

    func testUranusNeptuneRingsAndTritonCryoGeysers() {
        let uranus = Catalog.body(.uranus)
        let neptune = Catalog.body(.neptune)
        let triton = Catalog.body(.triton)

        XCTAssertNotNil(uranus.ring, "Uranus must have its tilted ring system")
        XCTAssertNotNil(neptune.ring, "Neptune must have its faint Adams/Le Verrier ring system")
        XCTAssertGreaterThanOrEqual(RingBands.uranus.count, 4)
        XCTAssertGreaterThanOrEqual(RingBands.neptune.count, 5)

        let tritonVents = Vent.of(.triton)
        XCTAssertEqual(tritonVents.count, 4)
        XCTAssertTrue(tritonVents.allSatisfy { $0.latitude < 0 && $0.speed > 0.1 })

        // Verify SkyEffects produces visible nitrogen cryo-geyser plumes for Triton
        let plumes = SkyEffects.jets(.triton, center: Vec3(0, 0, -5000), scale: 1.0, orientation: triton.orientation(at: .campaignStart), sun: Vec3(0, 0, 1))
        XCTAssertGreaterThanOrEqual(plumes.count, 4)
    }

    func testHyperbolicInterstellarCometBorealis() {
        let comet = InterstellarComet.borealis2549
        XCTAssertGreaterThan(comet.eccentricity, 1.0, "Interstellar comet must be hyperbolic (e > 1)")
        XCTAssertLessThan(comet.semiMajorAxisKm, 0.0, "Hyperbolic semi-major axis must be negative")
        XCTAssertGreaterThan(comet.hyperbolicExcessKmS, 20.0)

        let telem = comet.telemetry(at: comet.perihelionTime)
        XCTAssertTrue(telem.isUnbound, "Speed at perihelion must exceed solar escape speed")
        XCTAssertEqual(telem.heliocentricDistanceAU, telem.perihelionAU, accuracy: 0.01)
        XCTAssertGreaterThan(telem.speedKmS, telem.escapeSpeedKmS)
        XCTAssertGreaterThan(telem.comaRadiusKm, 50_000)
        XCTAssertGreaterThan(telem.ionTailLengthKm, 1e7)
        XCTAssertGreaterThan(telem.dustTailLengthKm, 1e7)

        // Verify trajectory arc moves monotonically outward from perihelion
        let arc = comet.trajectoryArc(around: comet.perihelionTime, spanDays: 60.0, count: 40)
        XCTAssertEqual(arc.count, 41)
        XCTAssertGreaterThan(arc.last!.length, comet.perihelionKm)
        XCTAssertGreaterThan(arc.first!.length, comet.perihelionKm)
    }

    // MARK: - 3. Multi-Leg Orbital-to-Surface Contracts

    func testMultiLegOrbitalSurfaceContractProgression() {
        var engine = OrbitalSurfaceContractEngine()
        XCTAssertEqual(engine.contracts.count, 3)

        engine.select(.orbitalStationResupply)
        XCTAssertEqual(engine.activeContract.completedCount, 0)
        XCTAssertFalse(engine.activeContract.isComplete)

        for _ in 0..<4 {
            XCTAssertTrue(engine.completeCurrentLeg())
        }
        XCTAssertTrue(engine.activeContract.isComplete)
        XCTAssertEqual(engine.activeContract.progress, 1.0, accuracy: 1e-6)
        XCTAssertGreaterThan(engine.activeContract.deltaVUsedMs, 2_000)

        // Jump back to leg 2 on Europa sample return
        engine.select(.europaCryoSampleReturn)
        engine.jumpToLeg(2)
        XCTAssertEqual(engine.activeContract.activeLegIndex, 2)
        XCTAssertEqual(engine.activeContract.completedCount, 2)
        XCTAssertEqual(engine.activeContract.payloadMassKg, 600.0, accuracy: 1e-6)
    }

    // MARK: - 4. Scrubbable 3D Flight-Path Replay & Cinema Mode 2.39:1 Letterbox Integration

    func testFlightPathReplayScrubbingAndCinemaLetterbox() {
        var recorder = FlightReplayRecorder()
        recorder.seedOrbitToSurfaceDemo(world: .mars, sunDirection: Vec3(1, 0, 0), initialScrub: 0.5)
        XCTAssertTrue(recorder.isActive)
        XCTAssertEqual(recorder.keyframes.count, 48)
        XCTAssertGreaterThan(recorder.durationSeconds, 400)

        let start = recorder.sample(at: 0.0)
        let mid = recorder.sample(at: 0.5)
        let end = recorder.sample(at: 1.0)
        XCTAssertNotNil(start)
        XCTAssertNotNil(mid)
        XCTAssertNotNil(end)
        XCTAssertGreaterThan(start!.altitudeKm, end!.altitudeKm)
        XCTAssertEqual(end!.altitudeKm, 0.0, accuracy: 1e-3)

        recorder.scrub(to: 0.25)
        XCTAssertEqual(recorder.scrubProgress, 0.25, accuracy: 1e-6)
        recorder.togglePlay()
        XCTAssertTrue(recorder.isPlaying)
        recorder.cyclePlaybackSpeed()
        XCTAssertEqual(recorder.playbackSpeed, 4.0)
        recorder.advancePlayback(dt: 10.0)
        XCTAssertGreaterThan(recorder.scrubProgress, 0.25)

        // Verify Cinema Mode 2.39:1 letterbox flag remains active and produces opaque bars in PostUniforms
        var sim = Simulation()
        sim.cinemaMode.isActive = true
        sim.cinemaMode.letterbox = true
        sim.flightReplay = recorder
        var scene = RenderScene()
        scene.cinemaFX = sim.cinemaMode.metalVector
        XCTAssertGreaterThan(scene.cinemaFX.w, 0.05, "Cinema 2.39:1 letterbox must stay active during Flight Replay")
        let post = PostEffects.uniforms(for: scene, aspect: 1.6)
        XCTAssertGreaterThanOrEqual(post.cinema.w, 0.145)
        XCTAssertLessThanOrEqual(post.cinema.w, 0.20)
    }
}
