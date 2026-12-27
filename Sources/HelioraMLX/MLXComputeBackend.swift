import Foundation
import HelioraCore
import MLX
import simd

/// The same array mathematics as the CPU solver, run on the GPU through MLX. No model is loaded or run.
public final class MLXComputeBackend: ComputeBackend, @unchecked Sendable {
    public enum Failure: Error { case shaderLibraryMissing, selfCheckFailed }

    public let name = "MLX GPU"
    public let usesGPU = true

    /// Fails instead of crashing when the MLX shader library is missing or the GPU disagrees with the CPU solver.
    public init() throws {
        guard MLXComputeBackend.shaderLibraryURL() != nil else { throw Failure.shaderLibraryMissing }
        // Heliora's arrays are small, so MLX need not keep much memory for later.
        Memory.cacheLimit = 64 << 20
        let probe = AsteroidBelt(count: 64).batch, sources = [SIMD4<Float>(0, 0, 0, 1), SIMD4<Float>(5, 0, 0, 0.001)]
        let reference = CPUComputeBackend(), points = reference.positions(probe, at: 1.7e10)
        let gpu = try positions(probe, at: 1.7e10), pull = try accelerations(at: points, sources: sources)
        guard zip(gpu, points).allSatisfy({ simd_distance($0, $1) < 1e-4 }),
              zip(pull, reference.accelerations(at: points, sources: sources)).allSatisfy({ simd_distance($0, $1) < 1e-4 }) else { throw Failure.selfCheckFailed }
    }

    private func column(_ v: [SIMD3<Float>]) -> MLXArray { MLXArray(v.flatMap { [$0.x, $0.y, $0.z] }, [v.count, 3]) }
    private func vectors(_ a: MLXArray) -> [SIMD3<Float>] {
        let f = a.asArray(Float.self)
        return stride(from: 0, to: f.count, by: 3).map { SIMD3(f[$0], f[$0 + 1], f[$0 + 2]) }
    }

    public func positions(_ batch: OrbitBatch, at seconds: Double) throws -> [SIMD3<Float>] {
        guard batch.count > 0 else { return [] }
        return try MLXGate.run {
            let n = batch.count, m = MLXArray(batch.anomalies(at: seconds), [n, 1]), e = MLXArray(batch.eccentricity, [n, 1])
            var E = m + e * sin(m)
            for _ in 0..<keplerIterations { E = E - (E - e * sin(E) - m) / (1 - e * cos(E)) }
            let out = (cos(E) - e) * column(batch.axisP) + sin(E) * column(batch.axisQ)
            try checkedEval(out)
            return vectors(out)
        }
    }

    public func accelerations(at points: [SIMD3<Float>], sources: [SIMD4<Float>]) throws -> [SIMD3<Float>] {
        guard !points.isEmpty, !sources.isEmpty else { return points.map { _ in .zero } }
        return try MLXGate.run {
            let p = column(points).reshaped([points.count, 1, 3])
            let s = MLXArray(sources.flatMap { [$0.x, $0.y, $0.z] }, [1, sources.count, 3]), mu = MLXArray(sources.map(\.w), [1, sources.count, 1])
            let d = s - p, r2 = maximum((d * d).sum(axis: 2, keepDims: true), MLXArray(Float(1e-12)))
            let out = (d * mu / (r2 * sqrt(r2))).sum(axis: 1)
            try checkedEval(out)
            return vectors(out)
        }
    }

    static func shaderLibraryURL() -> URL? {
        let folders = [Bundle.main.executableURL?.deletingLastPathComponent(), Bundle.main.resourceURL].compactMap { $0 } + Bundle.allBundles.compactMap(\.resourceURL)
        for folder in folders {
            for path in ["mlx.metallib", "mlx-swift_Cmlx.bundle/Contents/Resources/default.metallib", "mlx-swift_Cmlx.bundle/default.metallib"] {
                let url = folder.appendingPathComponent(path)
                if FileManager.default.fileExists(atPath: url.path) { return url }
            }
        }
        return nil
    }
}

public enum ComputeBackends {
    private static let gpu: MLXComputeBackend? = try? MLXComputeBackend()

    /// The GPU solver when this Mac may use it and it passes its self check, otherwise the CPU solver.
    public static func make(_ preference: ComputePreference) -> any ComputeBackend {
        if preference.resolved() == .cpu { return CPUComputeBackend() }
        return gpu ?? CPUComputeBackend()
    }

    /// The particle engine and the trip solver that go with the same choice.
    public static func particles(_ preference: ComputePreference) -> any ParticleEngine { make(preference).usesGPU ? MLXParticleEngine() : CPUParticleEngine() }
    public static func sweeper(_ preference: ComputePreference) -> any TrajectorySweeper { make(preference).usesGPU ? MLXTrajectorySweeper() : CPUTrajectorySweeper() }
    public static func aerobraker(_ preference: ComputePreference) -> any AerobrakeSolver { make(preference).usesGPU ? MLXAerobrakeSolver() : CPUAerobrakeSolver() }
    public static func multiHop(_ preference: ComputePreference) -> any MultiHopSolver { make(preference).usesGPU ? MLXMultiHopSolver() : CPUMultiHopSolver() }
    public static func spectral(_ preference: ComputePreference) -> any SpectralAnalyzer { make(preference).usesGPU ? MLXSpectralAnalyzer() : CPUSpectralAnalyzer() }
    public static func rendezvous(_ preference: ComputePreference) -> any RendezvousSolver { make(preference).usesGPU ? MLXRendezvousSolver() : CPURendezvousSolver() }
    public static func terrainPathfinder(_ preference: ComputePreference) -> any TerrainPathfinder { make(preference).usesGPU ? MLXTerrainPathfinder() : CPUTerrainPathfinder() }
    /// Bytes that MLX holds now, once it has been started.
    public static func memory(usesGPU: Bool) -> Int { usesGPU ? Memory.activeMemory + Memory.cacheMemory : 0 }
}
