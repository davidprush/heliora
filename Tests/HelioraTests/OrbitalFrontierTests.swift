import Foundation
import HelioraCore
import HelioraMLX
import simd
import XCTest

final class OrbitalFrontierTests: XCTestCase {
    func testModularStationAssemblyGraphAndBudgets() {
        var assembly = OrbitalStationAssembly(station: .meridianDock)
        XCTAssertEqual(assembly.modules.count, 5)
        XCTAssertGreaterThan(assembly.totalMassTonnes, 150)
        XCTAssertGreaterThan(assembly.netPowerKW, 100)
        XCTAssertGreaterThanOrEqual(assembly.dockingBays.count, 2)
        XCTAssertFalse(assembly.openConstructionPorts.isEmpty)

        let baselineSig = assembly.meshSignature
        let added = assembly.attachModule(.habitat)
        XCTAssertNotNil(added)
        XCTAssertEqual(assembly.modules.count, 6)
        XCTAssertNotEqual(assembly.meshSignature, baselineSig)

        let bayBefore = assembly.activeDockingBay?.id
        assembly.cycleActiveDockingBay()
        XCTAssertNotEqual(assembly.activeDockingBay?.id, bayBefore)

        assembly.setDockState(.hardDocked)
        XCTAssertEqual(assembly.dockState, .hardDocked)
        XCTAssertEqual(assembly.activeDockingBay?.dockedVessel, "ISV Meridian")

        let detached = assembly.detachLastModule()
        XCTAssertEqual(detached?.id, added?.id)
        XCTAssertEqual(assembly.modules.count, 5)
    }

    func testZeroGEVA6DOFAndTetherPhysics() {
        var eva = EVASuitState.deployed(at: .meridianDock)
        let prop0 = eva.propellantKg
        let dv0 = eva.remainingDeltaVMPS
        XCTAssertGreaterThan(dv0, 50)

        // Apply 6-DOF forward + yaw impulse
        let input = EVAInput(surge: 1.0, sway: 0.2, heave: 0.3, pitch: 0.1, yaw: 0.4, roll: 0, killRot: false)
        for _ in 0..<10 {
            EVAPhysics.step(&eva, input: input, dt: 0.1)
        }
        XCTAssertLessThan(eva.propellantKg, prop0)
        XCTAssertGreaterThan(eva.speedMPS, 0.1)
        XCTAssertGreaterThan(simd_length(eva.angularVelocityRad), 0.01)

        // Push suit past max tether length and verify elastic restoring tension engages
        eva.tetherAttached = true
        eva.positionMeters = eva.tether.localPositionMeters + SIMD3(eva.tether.maxLengthMeters + 2.5, 0, 0)
        eva.velocityMPS = SIMD3(1.2, 0, 0)
        EVAPhysics.step(&eva, input: EVAInput(), dt: 0.1)
        XCTAssertTrue(eva.isTetherTaut)
        XCTAssertGreaterThan(eva.tetherTensionN, 50.0)
        XCTAssertLessThan(eva.velocityMPS.x, 1.2)

        // Engage magnetic boots and verify immediate zero-velocity lock
        eva.magneticBootsEngaged = true
        EVAPhysics.step(&eva, input: EVAInput(surge: 1.0), dt: 0.1)
        XCTAssertEqual(eva.speedMPS, 0, accuracy: 1e-9)
    }

    func testRendezvousSolverCPUAndGPUParity() throws {
        let req = RendezvousRequest(
            body: .earth,
            station: .meridianDock,
            chaserAltitudeKm: 415.0,
            targetAltitudeKm: 540.0,
            phaseAngleDeg: 14.5,
            shipPropellantDeltaVMPS: 2400.0,
            waypointCount: 48
        )
        let cpu = CPURendezvousSolver().solve(req)
        XCTAssertEqual(cpu.waypoints.count, 48)
        XCTAssertGreaterThan(cpu.transferTimeSeconds, 1000)
        XCTAssertGreaterThan(cpu.burn1DeltaVMPS, 10)
        XCTAssertGreaterThan(cpu.burn2DeltaVMPS, 10)
        XCTAssertEqual(cpu.totalDeltaVMPS, cpu.burn1DeltaVMPS + cpu.burn2DeltaVMPS, accuracy: 1e-6)
        // Final waypoint must converge onto station docking origin (0, 0, 0)
        let last = try XCTUnwrap(cpu.waypoints.last)
        XCTAssertEqual(last.radialOffsetKm, 0, accuracy: 1e-4)
        XCTAssertEqual(last.alongTrackOffsetKm, 0, accuracy: 1e-4)
        XCTAssertEqual(last.crossTrackOffsetKm, 0, accuracy: 1e-4)

        // Run MLX GPU parity check when HELIORA_GPU_PARITY=1
        guard ProcessInfo.processInfo.environment["HELIORA_GPU_PARITY"] == "1" else {
            throw XCTSkip("Set HELIORA_GPU_PARITY=1 to verify MLX GPU rendezvous parity")
        }
        let gpu = MLXRendezvousSolver().solve(req)
        XCTAssertTrue(gpu.usesGPU)
        XCTAssertEqual(gpu.backendName, "MLX GPU")
        XCTAssertEqual(gpu.waypoints.count, cpu.waypoints.count)
        for (c, g) in zip(cpu.waypoints, gpu.waypoints) {
            XCTAssertEqual(c.radialOffsetKm, g.radialOffsetKm, accuracy: 1e-3)
            XCTAssertEqual(c.alongTrackOffsetKm, g.alongTrackOffsetKm, accuracy: 1e-3)
            XCTAssertEqual(c.crossTrackOffsetKm, g.crossTrackOffsetKm, accuracy: 1e-3)
            XCTAssertEqual(c.speedMPS, g.speedMPS, accuracy: 1e-1)
        }
    }
}
