import Foundation
import HelioraCore
import MLX

/// MLX GPU-accelerated terrain slope, roughness, and hazard-grid evaluator for safe rover pathfinding.
/// Computes the full 2D gradient, slope angle, and roughness hazard tensor on Apple Silicon GPU via MLXArray.
public final class MLXTerrainPathfinder: TerrainPathfinder, @unchecked Sendable {
    public let backendName = "MLX GPU"
    public let usesGPU = true

    public init() {}

    public func solve(_ request: TerrainPathRequest) -> TerrainPathSolution {
        let began = DispatchTime.now().uptimeNanoseconds
        let n = request.gridSize
        let step = Float(request.cellSizeMeters)
        let safeSlope = Float(request.world.maxSafeSlopeDeg)
        let (originE, originN, elevations) = TerrainPathCore.sampleElevations(for: request)

        do {
            let (slopes, hazards): ([Float], [Float]) = try MLXGate.run {
                let h = MLXArray(elevations, [n, n])
                // Replicate-edge padded slices matching CPU clamped neighbor indices
                let left = concatenated([h[0..., 0..<1], h[0..., 0..<(n - 1)]], axis: 1)
                let right = concatenated([h[0..., 1..<n], h[0..., (n - 1)..<n]], axis: 1)
                let down = concatenated([h[0..<1, 0...], h[0..<(n - 1), 0...]], axis: 0)
                let up = concatenated([h[1..<n, 0...], h[(n - 1)..<n, 0...]], axis: 0)

                let gx = (right - left) / Float(2.0 * step)
                let gy = (up - down) / Float(2.0 * step)
                let grad = sqrt(gx * gx + gy * gy)
                let slopeDeg = atan(grad) * Float(180.0 / Float.pi)
                let meanNbr = Float(0.25) * (left + right + down + up)
                let roughness = abs(h - meanNbr)
                let hazard = clip((slopeDeg / safeSlope) * Float(0.72) + roughness * Float(0.28), min: Float(0.0), max: Float(1.0))

                let flatSlopes = slopeDeg.reshaped([n * n])
                let flatHazards = hazard.reshaped([n * n])
                try checkedEval(flatSlopes, flatHazards)
                return (flatSlopes.asArray(Float.self), flatHazards.asArray(Float.self))
            }

            let ms = Double(DispatchTime.now().uptimeNanoseconds - began) / 1e6
            return TerrainPathCore.extractPath(
                request: request,
                originEast: originE,
                originNorth: originN,
                elevations: elevations,
                slopesDeg: slopes,
                hazards: hazards,
                backendName: backendName,
                usesGPU: true,
                solveTimeMs: ms
            )
        } catch {
            return CPUTerrainPathfinder().solve(request)
        }
    }
}
