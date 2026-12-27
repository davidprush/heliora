import Foundation
import HelioraCore
import HelioraMetal
import HelioraMLX
import HelioraUI
import simd
import XCTest

final class LivingSolarTests: XCTestCase {
    // 1. 2549 Orbital Stations, Precision Docking & Ambient Civilian Traffic
    func testSevenOrbitalStationsAndStrobes() {
        XCTAssertEqual(StationID.allCases.count, 7)
        XCTAssertEqual(Station.table.count, 7)
        let bodies = Set(Station.table.map(\.body))
        XCTAssertTrue(bodies.contains(.earth))
        XCTAssertTrue(bodies.contains(.moon))
        XCTAssertTrue(bodies.contains(.mars))
        XCTAssertTrue(bodies.contains(.ceres))
        XCTAssertTrue(bodies.contains(.europa))
        XCTAssertTrue(bodies.contains(.titan))
        for st in Station.table {
            let state = st.local(at: .campaignStart)
            XCTAssertTrue(state.position.length > Catalog.body(st.body).radius)
            XCTAssertTrue(state.velocity.length > 0)
            let s0 = st.strobe(clock: 0.01)
            XCTAssertTrue((0...1).contains(s0))
        }
    }

    func testCivilianTrafficIsNonCombatWithTransponders() {
        XCTAssertGreaterThanOrEqual(Traffic.civilian.count, 8)
        for c in Traffic.civilian {
            XCTAssertNotEqual(c.kind, .targetDrone)
            XCTAssertNotEqual(c.allegiance, .hostile)
            XCTAssertTrue(c.hasTransponder)
            let st = c.state(at: .campaignStart)
            XCTAssertTrue(st.position.x.isFinite && st.velocity.x.isFinite)
        }
    }

    func testPrecisionDockingApproachAtNewStations() {
        let sim = Simulation()
        for id in [StationID.phobosAnchor, .ceresFoundry, .europaRelay, .titanOrbital] {
            XCTAssertEqual(sim.issue(.placeAtStation(id, distance: 0.12)), .applied)
            XCTAssertEqual(sim.docking?.station, id)
            let r = sim.dockingReadings(id)
            XCTAssertEqual(r.range, 0.12, accuracy: 0.01)
            XCTAssertTrue(r.angle < 5.0)
        }
    }

    // 2. Real-Time Eclipses, Solar CMEs & Optical Adaptation
    func testSolarCMEAndAuroraBoost() {
        let eph = EphemerisSnapshot(time: .campaignStart)
        let earthPos = eph[.earth].position
        let quiet = SolarWind.cme(at: earthPos, time: .campaignStart, forcedStorm: 0)
        let storm = SolarWind.cme(at: earthPos, time: .campaignStart, forcedStorm: 0.95)
        XCTAssertTrue(storm.isActive)
        XCTAssertGreaterThan(storm.fluxMultiplier, quiet.fluxMultiplier)
        XCTAssertGreaterThan(storm.radiationMSvPerHour, quiet.radiationMSvPerHour)
        XCTAssertGreaterThan(storm.auroraBoost, 1.8)
        let windStorm = SolarWind.at(earthPos, time: .campaignStart, forcedStorm: 0.95)
        XCTAssertTrue(windStorm.isStorm)
        XCTAssertGreaterThan(windStorm.auroraBoost, 1.8)
    }

    // 3. MLX Multi-Hop Interplanetary Mission Planner & Autopilot Execution
    func testMultiHopCPUSolverAndTradeoffs() throws {
        let solver = CPUMultiHopSolver()
        for preset in MultiHopPreset.allCases {
            let req = MultiHopRequest(preset: preset, epoch: .campaignStart, preference: .balanced, samplesPerLeg: 48)
            let plan = try solver.solve(req)
            XCTAssertEqual(plan.legs.count, preset.stops.count - 1)
            XCTAssertGreaterThan(plan.totalDeltaV, 0)
            XCTAssertGreaterThan(plan.totalDays, 30)
            XCTAssertEqual(plan.tradeoffs.count, 3)
            let minDV = plan.tradeoffs.first { $0.preference == .minDeltaV }!
            let fastest = plan.tradeoffs.first { $0.preference == .fastest }!
            XCTAssertLessThanOrEqual(fastest.totalDays, minDV.totalDays + 1.0)
            if preset.stops.count >= 3 {
                XCTAssertGreaterThan(plan.totalAssistSavings, 0)
            }
        }
    }

    func testMultiHopMLXGPUParity() throws {
        guard ProcessInfo.processInfo.environment["HELIORA_GPU_PARITY"] == "1" else {
            throw XCTSkip("Set HELIORA_GPU_PARITY=1 to run MLX GPU parity checks.")
        }
        let cpu = CPUMultiHopSolver()
        let gpu = MLXMultiHopSolver()
        for preset in MultiHopPreset.allCases {
            let req = MultiHopRequest(preset: preset, epoch: .campaignStart, preference: .balanced, samplesPerLeg: 64)
            let c = try cpu.solve(req)
            let g = try gpu.solve(req)
            XCTAssertTrue(g.usesGPU)
            XCTAssertEqual(c.legs.count, g.legs.count)
            XCTAssertEqual(c.totalDeltaV, g.totalDeltaV, accuracy: 1e-2)
            XCTAssertEqual(c.totalDays, g.totalDays, accuracy: 1e-2)
            XCTAssertEqual(c.totalAssistSavings, g.totalAssistSavings, accuracy: 1e-2)
        }
    }

    func testAutopilotBurnSequenceAndManualOverride() {
        var ap = AutopilotExecution()
        ap.start(destination: .mars, deltaV: 4.5, legIndex: 0, totalLegs: 3)
        XCTAssertEqual(ap.stage, .aligning)
        _ = ap.step(realSeconds: 0.5, alignmentDegrees: 1.0)
        XCTAssertEqual(ap.stage, .countdown)
        _ = ap.step(realSeconds: 3.1, alignmentDegrees: 1.0)
        XCTAssertEqual(ap.stage, .burning)
        let burnOut = ap.step(realSeconds: 1.0, alignmentDegrees: 1.0)
        XCTAssertEqual(burnOut.throttle, 1.0, accuracy: 1e-6)
        ap.overrideManual()
        XCTAssertEqual(ap.stage, .overridden)
        XCTAssertFalse(ap.stage.isActive)
    }

    // 4. Visible 3D Articulated Surface Rover & Science Beacons
    func testSurfaceRoverDrivingAndScienceBeaconDeployment() {
        let sim = Simulation()
        let spot = SurfacePoint(latitude: -14.6, longitude: -175.4)
        sim.setTime(SunClock.time(.mars, spot.direction, sun: 28, evening: false))
        XCTAssertEqual(sim.issue(.placeOnGround(.mars, spot, heading: 0.3)), .applied)
        for _ in 0..<4 { sim.advance(by: 1.0 / 60) }
        XCTAssertTrue(sim.surface.isLanded)
        XCTAssertTrue(sim.deployRover())
        XCTAssertTrue(sim.rover.isDeployed)
        let startDist = sim.rover.distanceFromShip
        for _ in 0..<30 { sim.stepRover(throttle: 1.0, steer: 0.25, seconds: 0.1) }
        XCTAssertGreaterThan(abs(sim.rover.speed), 1.0)
        XCTAssertGreaterThan(sim.rover.dustIntensity, 0.2)
        XCTAssertNotEqual(sim.rover.distanceFromShip, startDist)
        XCTAssertNotNil(sim.roverPlacement())

        sim.toggleRoverCamera()
        XCTAssertEqual(sim.rover.cameraMode, .firstPersonCab)
        sim.toggleRoverCamera()
        XCTAssertEqual(sim.rover.cameraMode, .thirdPersonChase)

        let beacon = sim.deployScienceBeacon(label: "Mars Test Beacon")
        XCTAssertNotNil(beacon)
        XCTAssertEqual(beacon?.body, .mars)
        XCTAssertGreaterThan(beacon?.gravity ?? 0, 3.0)
        XCTAssertTrue(sim.missionLog.contains { $0.title.contains("Mars Test Beacon") })
    }

    // 5. One-Click Showcase Director Mode & Staging200 Invisibility
    @MainActor
    func testShowcasePresetsAndManualTakeoverAndStaging200Invisible() {
        XCTAssertEqual(ShowcasePreset.allCases.count, 6)
        let model = AppModel(still: true)
        for preset in ShowcasePreset.allCases {
            model.launchShowcasePreset(preset)
            XCTAssertEqual(model.activeShowcasePreset, preset)
            // Strictly verify Staging200 combat & co-op remain parked and invisible
            XCTAssertFalse(model.simulation.systems.rules.hasSystems)
            XCTAssertEqual(model.simulation.systems.rules, .freeFlight)
            XCTAssertFalse(preset.title.localizedCaseInsensitiveContains("combat"))
            XCTAssertFalse(preset.title.localizedCaseInsensitiveContains("dyson"))
            XCTAssertFalse(preset.caption.localizedCaseInsensitiveContains("clients"))
        }
        model.takeoverFromShowcase()
        XCTAssertNil(model.activeShowcasePreset)
        // Verify AppTab has no combat/dyson/co-op tabs
        for tab in AppTab.allCases {
            XCTAssertFalse(tab.title.localizedCaseInsensitiveContains("combat"))
            XCTAssertFalse(tab.title.localizedCaseInsensitiveContains("dyson"))
            XCTAssertFalse(tab.title.localizedCaseInsensitiveContains("co-op"))
        }
    }

    // Render smoke test for 1.10.0 scenes (station docking, rover, solar CME)
    func testRender110Scenes() throws {
        let renderer = try Renderer()
        let builder = SceneBuilder()
        var opt = RenderOptions()
        opt.samples = 1
        opt.atmosphereSteps = 8

        let simDock = Simulation()
        simDock.issue(.placeAtStation(.ceresFoundry, distance: 0.14))
        let dockScene = builder.flight(simDock, rig: .flight(.chase), size: [640, 400], options: opt, clock: 12)
        let dockImg = try renderer.image(dockScene, width: 640, height: 400)
        XCTAssertEqual(dockImg.width, 640)

        let simRover = Simulation()
        let spot = SurfacePoint(latitude: -14.6, longitude: -175.4)
        simRover.setTime(SunClock.time(.mars, spot.direction, sun: 28, evening: false))
        simRover.issue(.placeOnGround(.mars, spot, heading: 0.4))
        for _ in 0..<4 { simRover.advance(by: 1.0 / 60) }
        simRover.deployRover()
        simRover.deployScienceBeacon()
        let roverScene = builder.flight(simRover, rig: .flight(.surface), size: [640, 400], options: opt, clock: 12)
        let roverImg = try renderer.image(roverScene, width: 640, height: 400)
        XCTAssertEqual(roverImg.width, 640)
    }
}
