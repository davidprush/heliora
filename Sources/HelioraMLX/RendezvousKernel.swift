import Foundation
import HelioraCore
import MLX

/// MLX GPU-accelerated Clohessy-Wiltshire & Hohmann two-burn orbital rendezvous solver.
/// Evaluates the full batched LVLH state-transition trajectory on Apple Silicon GPU via MLXArray.
public final class MLXRendezvousSolver: RendezvousSolver, @unchecked Sendable {
    public let backendName = "MLX GPU"
    public let usesGPU = true

    public init() {}

    public func solve(_ request: RendezvousRequest) -> RendezvousSolution {
        let began = DispatchTime.now().uptimeNanoseconds
        let p = RendezvousCore.parameters(for: request)
        let count = request.waypointCount

        do {
            let result: ([Float], [Float], [Float], [Float]) = try MLXGate.run {
                let fracs = (0..<count).map { Float($0) / Float(count - 1) }
                let fArr = MLXArray(fracs, [count])
                let tArr = fArr * Float(p.transferTime)
                let n = Float(p.nTarget)
                let nt = tArr * n
                let s = sin(nt)
                let c = cos(nt)

                let x0 = Float(p.x0), y0 = Float(p.y0), z0 = Float(p.z0)
                let vx0 = Float(p.vx0), vy0 = Float(p.vy0), vz0 = Float(p.vz0)

                let x = (Float(4.0) - Float(3.0) * c) * x0 + (s / n) * vx0 + (Float(2.0) * (Float(1.0) - c) / n) * vy0
                let y = Float(6.0) * (s - nt) * x0 + y0 - (Float(2.0) * (Float(1.0) - c) / n) * vx0 + ((Float(4.0) * s - Float(3.0) * nt) / n) * vy0
                let z = c * z0 + (s / n) * vz0

                let vx = Float(3.0) * n * s * x0 + c * vx0 + Float(2.0) * s * vy0
                let vy = Float(6.0) * n * (c - Float(1.0)) * x0 - Float(2.0) * s * vx0 + (Float(4.0) * c - Float(3.0)) * vy0
                let vz = -n * s * z0 + c * vz0
                let spd = sqrt(vx * vx + vy * vy + vz * vz) * Float(1000.0)

                try checkedEval(x, y, z, spd)
                return (x.asArray(Float.self), y.asArray(Float.self), z.asArray(Float.self), spd.asArray(Float.self))
            }

            var waypoints: [RendezvousWaypoint] = []
            waypoints.reserveCapacity(count)
            for i in 0..<count {
                let frac = Double(i) / Double(count - 1)
                waypoints.append(RendezvousWaypoint(
                    fraction: frac,
                    timeSeconds: frac * p.transferTime,
                    radialOffsetKm: Double(result.0[i]),
                    alongTrackOffsetKm: Double(result.1[i]),
                    crossTrackOffsetKm: Double(result.2[i]),
                    speedMPS: Double(result.3[i])
                ))
            }

            let totalDV = p.dv1MPS + p.dv2MPS
            let margin = request.shipPropellantDeltaVMPS - totalDV
            let ms = Double(DispatchTime.now().uptimeNanoseconds - began) / 1e6
            return RendezvousSolution(
                request: request,
                transferTimeSeconds: p.transferTime,
                phaseLeadDeg: p.phaseLeadDeg,
                burn1DeltaVMPS: p.dv1MPS,
                burn2DeltaVMPS: p.dv2MPS,
                totalDeltaVMPS: totalDV,
                fuelMarginMPS: margin,
                corridorStatus: RendezvousCore.status(fuelMarginMPS: margin),
                waypoints: waypoints,
                backendName: backendName,
                usesGPU: true,
                solveTimeMs: ms
            )
        } catch {
            // Clean deterministic fallback if MLX shader library is unavailable
            return CPURendezvousSolver().solve(request)
        }
    }
}
