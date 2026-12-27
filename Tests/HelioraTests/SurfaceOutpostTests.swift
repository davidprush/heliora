import Foundation
import HelioraCore
import HelioraMLX
import XCTest

final class SurfaceOutpostTests: XCTestCase {
    func testFourWorldsIncludeEuropaAndLowGravityParameters() {
        XCTAssertEqual(RoverWorld.allCases.count, 4)
        XCTAssertTrue(RoverWorld.allCases.contains(.europa))
        XCTAssertEqual(RoverWorld.europa.body, .europa)
        XCTAssertEqual(RoverWorld.europa.outpostName, "Conamara Chaos")
        XCTAssertLessThan(RoverWorld.europa.gravityMPS2, 1.5)
        XCTAssertTrue(RoverWorld.europa.prefersRTG)
        XCTAssertTrue(RoverWorld.titan.prefersRTG)
        XCTAssertFalse(RoverWorld.mars.prefersRTG)
        XCTAssertFalse(RoverWorld.luna.prefersRTG)
    }

    func testModularSurfaceOutpostPlacementAndBudgets() {
        var outpost = SurfaceOutpostState(world: .europa)
        XCTAssertEqual(outpost.modules.count, 3)
        XCTAssertGreaterThan(outpost.netPowerKW, 10)
        XCTAssertTrue(outpost.hasCommsRelay)
        XCTAssertEqual(outpost.crewCapacity, 6)
        XCTAssertTrue(outpost.modules.contains(where: { $0.usesRTG }))

        let addedHab = outpost.placeModule(.habitat)
        XCTAssertEqual(outpost.modules.count, 4)
        XCTAssertEqual(outpost.crewCapacity, 12)
        XCTAssertEqual(addedHab.kind, .habitat)

        let removed = outpost.removeLastModule()
        XCTAssertEqual(removed?.id, addedHab.id)
        XCTAssertEqual(outpost.modules.count, 3)
    }

    func testAdaptiveMissionDirectorRecommendsWorldObjectives() {
        let outpost = SurfaceOutpostState(world: .europa)
        let path = CPUTerrainPathfinder().solve(TerrainPathRequest(world: .europa))
        let objectives = SurfaceMissionDirector.recommend(world: .europa, outpost: outpost, coreSampleCount: 0, path: path)
        XCTAssertFalse(objectives.isEmpty)
        XCTAssertTrue(objectives.contains(where: { $0.id == "europa-cryo-vent" }))
        XCTAssertTrue(objectives.contains(where: { $0.id == "drill-core" }))
    }

    func testTerrainPathfinderCPUAndGPUParity() throws {
        let req = TerrainPathRequest(
            world: .europa,
            startEastMeters: 24.0,
            startNorthMeters: 20.0,
            goalEastMeters: -26.0,
            goalNorthMeters: -44.0,
            gridSize: 24,
            cellSizeMeters: 6.0
        )
        let cpu = CPUTerrainPathfinder().solve(req)
        XCTAssertGreaterThanOrEqual(cpu.waypoints.count, 6)
        XCTAssertGreaterThan(cpu.totalDistanceMeters, 40.0)
        XCTAssertGreaterThanOrEqual(cpu.maxSlopeDeg, 0.0)
        XCTAssertGreaterThan(cpu.estimatedDriveSeconds, 5.0)

        guard ProcessInfo.processInfo.environment["HELIORA_GPU_PARITY"] == "1" else {
            throw XCTSkip("Set HELIORA_GPU_PARITY=1 to verify MLX GPU terrain pathfinding parity")
        }
        let gpu = MLXTerrainPathfinder().solve(req)
        XCTAssertTrue(gpu.usesGPU)
        XCTAssertEqual(gpu.backendName, "MLX GPU")
        XCTAssertEqual(gpu.waypoints.count, cpu.waypoints.count)
        XCTAssertEqual(gpu.totalDistanceMeters, cpu.totalDistanceMeters, accuracy: 1e-2)
        XCTAssertEqual(gpu.maxSlopeDeg, cpu.maxSlopeDeg, accuracy: 1e-2)
        XCTAssertEqual(gpu.meanHazardScore, cpu.meanHazardScore, accuracy: 1e-3)
    }
}
