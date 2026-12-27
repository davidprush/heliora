import Foundation
import HelioraCore
import MLX
import simd

/// Flies every arrival through the air at once on the graphics chip, each one step by step on its own thread.
public final class MLXAerobrakeSolver: AerobrakeSolver, @unchecked Sendable {
    public let name = "MLX GPU", usesGPU = true
    private let kernel: MLXFast.MLXFastKernel

    init() { kernel = MLXFast.metalKernel(name: "heliora_aerobrake", inputNames: ["heights", "speeds", "world"], outputNames: ["cells"], source: MLXAerobrakeSolver.source) }

    public func solve(_ r: AerobrakeRequest) throws -> AerobrakeResult {
        let began = DispatchTime.now().uptimeNanoseconds, n = r.heights.count, rows = r.speeds.count
        let cells: [SIMD4<Float>] = try MLXGate.run {
            var world = r.numbers; world[7] = Float(n)
            let out = kernel([MLXArray(r.heights.map { Float($0) }), MLXArray(r.speeds.map { Float($0) }), MLXArray(world)], grid: (n, rows, 1), threadGroup: (32, 4, 1), outputShapes: [[n * rows, 4]], outputDTypes: [.float32])[0]
            try checkedEval(out)
            return out.asData(access: .noCopyIfContiguous).data.withUnsafeBytes { Array($0.bindMemory(to: SIMD4<Float>.self)) }
        }
        return AerobrakeResult(request: r, cells: cells, milliseconds: Double(DispatchTime.now().uptimeNanoseconds - began) / 1e6, solver: name, usesGPU: true)
    }

    /// AerobrakeRules once more, in Metal's language.
    private static let source = """
    uint2 id = thread_position_in_grid.xy; float mu = world[0], R = world[1], rho = world[2], H = world[3], top = R + world[4], load = world[5], hot = world[6], height = heights[id.x], excess = speeds[id.y];
    float low = R + height, turn = low * sqrt(excess * excess + 2 * mu / low), across = turn / top, fast = excess * excess + 2 * mu / top;
    float2 p = float2(top, 0), v = float2(-sqrt(max(fast - across * across, 0.0f)), across); float q = 0, heat = 0, pull = 0, ds = 2 * sqrt(top * top - low * low) / 360; float4 cell = 0; bool done = false;
    for (int k = 0; k < 1080 && !done; k++) {
        float s = length(v), dt = ds / s, r = length(p); float2 a = p * (-mu / (r * r * r)) - v * (500 * rho * exp(-(r - R) / H) * s * load);
        float2 vm = v + a * (dt * 0.5f), pm = p + v * (dt * 0.5f); r = length(pm); s = length(vm); float2 b = pm * (-mu / (r * r * r)) - vm * (500 * rho * exp(-(r - R) / H) * s * load);
        p += vm * dt; v += b * dt; r = length(p); float h = r - R;
        if (h <= 0) { cell = float4(0, q, heat, pull); done = true; break; }
        float thick = rho * exp(-h / H), w = dot(v, v); q = max(q, 500 * thick * w); heat = max(heat, hot * sqrt(thick) * w * sqrt(w) * 1000); pull = max(pull, 500 * thick * w * load * 101.97162f);
        if (r >= top && dot(p, v) > 0) {
            float e = w * 0.5f - mu / r; done = true;
            if (e >= 0) cell = float4(-1, q, heat, pull);
            else { float a_ = -mu / (2 * e), l = p.x * v.y - p.y * v.x, k_ = sqrt(max(1 - l * l / (mu * a_), 0.0f)); cell = float4(max(a_ * (1 + k_) - R, 0.001f), q, heat, pull); }
        }
    }
    if (!done) cell = float4(0, q, heat, pull);
    uint i = id.y * uint(world[7]) + id.x; for (uint c = 0; c < 4; c++) cells[4 * i + c] = cell[c];
    """
}
