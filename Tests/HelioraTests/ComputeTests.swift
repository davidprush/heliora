import simd
import XCTest
@testable import HelioraCore
@testable import HelioraMLX

final class ComputeTests: XCTestCase {
    /// GPU checks run only when asked for, so machines that must stay on the CPU never start MLX.
    private func gpuAllowed() throws { try XCTSkipUnless(ProcessInfo.processInfo.environment["HELIORA_GPU_PARITY"] == "1", "Set HELIORA_GPU_PARITY=1 to compare MLX with the CPU.") }
    private var belt: OrbitBatch { AsteroidBelt(count: 1500).batch }

    func testCPUIsDeterministic() { let a = CPUComputeBackend(), t = 9.1e8; XCTAssertEqual(a.positions(belt, at: t), CPUComputeBackend().positions(belt, at: t)); XCTAssertFalse(a.usesGPU) }
    func testBatchMatchesTheScalarSolver() {
        var b = OrbitBatch()
        b.append(semiMajorAxis: 2.5, eccentricity: 0.2, inclination: 0.1, node: 0.4, periapsis: 1.0, meanAnomaly: 0.7, meanMotion: 1e-7)
        let t = 4e7, e = 0.2, E = Kepler.eccentricAnomaly(mean: 0.7 + 1e-7 * t, eccentricity: e), nu = 2 * atan2(sqrt(1 + e) * sin(E / 2), sqrt(1 - e) * cos(E / 2))
        let want = OrbitalElements(semiMajorAxis: 2.5, eccentricity: e, inclination: 0.1, ascendingNode: 0.4, argumentOfPeriapsis: 1.0, trueAnomaly: nu, mu: 1).position(atTrueAnomaly: nu)
        XCTAssertLessThan(simd_distance(CPUComputeBackend().positions(b, at: t)[0], want.float), 2e-5)
    }
    func testGravityOfOneSource() {
        let a = CPUComputeBackend().accelerations(at: [SIMD3(2, 0, 0)], sources: [SIMD4(0, 0, 0, 8)])[0]
        XCTAssertEqual(a.x, -2, accuracy: 1e-5); XCTAssertEqual(a.y, 0, accuracy: 1e-6)
    }
    func testCPUCanBeForced() throws {
        XCTAssertEqual(ComputePreference.gpu.resolved(environment: ["HELIORA_COMPUTE": "cpu"], support: nil), .cpu)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        XCTAssertEqual(ComputePreference.gpu.resolved(environment: [:], support: folder), .gpu)
        try Data().write(to: folder.appendingPathComponent("cpu-only"))
        XCTAssertEqual(ComputePreference.automatic.resolved(environment: [:], support: folder), .cpu)
        XCTAssertFalse(ComputeBackends.make(.cpu).usesGPU)
    }
    func testMLXMatchesTheCPU() throws {
        try gpuAllowed()
        let gpu = try MLXComputeBackend(), cpu = CPUComputeBackend(), t = 9.1e8
        for (a, b) in zip(try gpu.positions(belt, at: t), cpu.positions(belt, at: t)) { XCTAssertLessThan(simd_distance(a, b), 1e-4) }
    }
    func testMLXGravityMatchesTheCPU() throws {
        try gpuAllowed()
        let gpu = try MLXComputeBackend(), cpu = CPUComputeBackend(), points = (0..<64).map { SIMD3<Float>(Float($0) * 0.1 + 1, 0.5, -0.3) }, sources = [SIMD4<Float>(0, 0, 0, 1), SIMD4(0, 5, 0, 0.1)]
        for (a, b) in zip(try gpu.accelerations(at: points, sources: sources), cpu.accelerations(at: points, sources: sources)) { XCTAssertLessThan(simd_distance(a, b), 1e-4) }
    }
}
