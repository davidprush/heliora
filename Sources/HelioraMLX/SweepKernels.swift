import Foundation
import HelioraCore
import MLX
import simd

/// Solves the whole field of trips on the graphics chip: first every arc between two worlds, then every way to join them at a pass.
public final class MLXTrajectorySweeper: TrajectorySweeper, @unchecked Sendable {
    public let name = "MLX GPU", usesGPU = true
    private let arcs, direct, join, tour: MLXFast.MLXFastKernel

    init() {
        arcs = MLXFast.metalKernel(name: "heliora_arcs", inputNames: ["starts", "startSpeeds", "goals", "goalSpeeds", "scale"], outputNames: ["leaving", "arriving"], source: SweepKernels.arcs, header: SweepKernels.header)
        direct = MLXFast.metalKernel(name: "heliora_direct", inputNames: ["leaving", "arriving", "ends"], outputNames: ["cells"], source: SweepKernels.direct, header: SweepKernels.header)
        join = MLXFast.metalKernel(name: "heliora_join", inputNames: ["leaving", "nearing", "parting", "arriving", "passes", "arrivals", "ends"], outputNames: ["cells"], source: SweepKernels.join, header: SweepKernels.header)
        tour = MLXFast.metalKernel(name: "heliora_tour", inputNames: ["leaving", "nearing", "parting", "meeting", "going", "arriving", "passes", "later", "arrivals", "ends"], outputNames: ["cells"], source: SweepKernels.tour, header: SweepKernels.header)
    }

    private func array(_ v: [SIMD4<Float>]) -> MLXArray { v.withUnsafeBytes { MLXArray($0, [v.count, 4], type: Float.self) } }

    public func sweep(_ r: SweepRequest) throws -> SweepResult {
        let t = SweepTable(r), began = DispatchTime.now().uptimeNanoseconds, n = r.departures.count, rows = r.arrivals.count
        let cells: [SIMD4<Float>] = try MLXGate.run {
            let speed = Float(SweepTable.speed), ends = MLXArray([t.ends.x, t.ends.y, t.pass.x, t.pass.y, t.pass.z, Float(SweepTable.time), Float(n), Float(t.passes.count), 0] as [Float]), group = (32, 4, 1)
            func legs(_ p: [SIMD4<Float>], _ pv: [SIMD4<Float>], _ q: [SIMD4<Float>], _ qv: [SIMD4<Float>]) -> [MLXArray] {
                let shape = [p.count * q.count, 4]
                return arcs([array(p), array(pv), array(q), array(qv), MLXArray([speed, Float(p.count)] as [Float])], grid: (p.count, q.count, 1), threadGroup: group, outputShapes: [shape, shape], outputDTypes: [.float32, .float32])
            }
            let out: MLXArray
            if r.via == nil {
                let l = legs(t.departures, t.departureSpeeds, t.arrivals, t.arrivalSpeeds)
                out = direct([l[0], l[1], ends], grid: (n * rows, 1, 1), threadGroup: (256, 1, 1), outputShapes: [[n * rows, 4]], outputDTypes: [.float32])[0]
            } else if r.onward != nil {
                let a = legs(t.departures, t.departureSpeeds, t.passes, t.passSpeeds), b = legs(t.passes, t.passSpeeds, t.later, t.laterSpeeds), c = legs(t.later, t.laterSpeeds, t.arrivals, t.arrivalSpeeds)
                let all = MLXArray([t.ends.x, t.ends.y, t.pass.x, t.pass.y, t.pass.z, Float(SweepTable.time), Float(n), Float(t.passes.count), Float(t.later.count), t.laterPass.x, t.laterPass.y, t.laterPass.z] as [Float])
                out = tour([a[0], a[1], b[0], b[1], c[0], c[1], array(t.passes), array(t.later), array(t.arrivals), all], grid: (n, rows, 1), threadGroup: group, outputShapes: [[n * rows, 4]], outputDTypes: [.float32])[0]
            } else {
                let a = legs(t.departures, t.departureSpeeds, t.passes, t.passSpeeds), b = legs(t.passes, t.passSpeeds, t.arrivals, t.arrivalSpeeds)
                out = join([a[0], a[1], b[0], b[1], array(t.passes), array(t.arrivals), ends], grid: (n, rows, 1), threadGroup: group, outputShapes: [[n * rows, 4]], outputDTypes: [.float32])[0]
            }
            try checkedEval(out)
            return out.asData(access: .noCopyIfContiguous).data.withUnsafeBytes { Array($0.bindMemory(to: SIMD4<Float>.self)) }
        }
        return SweepResult(request: r, cells: cells, milliseconds: Double(DispatchTime.now().uptimeNanoseconds - began) / 1e6, solver: name, usesGPU: true)
    }
}

/// SweepRules once more, in Metal's language.
enum SweepKernels {
    static let header = """
    static float2 stumpff(float z) {
        if (z > 0.5f) { float q = sqrt(z); return float2((1 - cos(q)) / z, (q - sin(q)) / (q * z)); }
        if (z < -0.5f) { float q = sqrt(-z); return float2((cosh(q) - 1) / -z, (sinh(q) - q) / (q * -z)); }
        return float2(0.5f - z * (1.0f / 24 - z * (1.0f / 720 - z / 40320)), 1.0f / 6 - z * (1.0f / 120 - z * (1.0f / 5040 - z / 362880)));
    }
    struct Flight { float t, y; };
    static Flight flightTime(float z, float a, float b, float A) {
        float2 q = stumpff(z); Flight f; f.y = a + b + A * (z * q.y - 1) / sqrt(q.x); float w = f.y / q.x; f.t = f.y > 0 ? w * sqrt(w) * q.y + A * sqrt(f.y) : -1; return f;
    }
    static bool lambert(float3 r1, float3 r2, float3 v1, float seconds, thread float3 &out1, thread float3 &out2) {
        if (seconds <= 1e-4f) return false;
        float a = length(r1), b = length(r2), cosine = clamp(dot(r1, r2) / (a * b), -1.0f, 1.0f); float3 way = cross(r1, r2), up = cross(r1, v1);
        float sine = length(way) / (a * b); if (dot(way, up) < 0) sine = -sine; if (1 - cosine <= 1e-6f) return false;
        float A = sine * sqrt(a * b / (1 - cosine)); if (abs(A) <= 2e-3f * sqrt(a * b)) return false;
        float lo = -400, hi = 39.46f; if (flightTime(hi, a, b, A).t <= seconds) return false;
        for (int i = 0; i < 32; i++) { float m = (lo + hi) * 0.5f; if (flightTime(m, a, b, A).t > seconds) hi = m; else lo = m; }
        float y = flightTime((lo + hi) * 0.5f, a, b, A).y; if (y <= 0) return false;
        float f = 1 - y / a, g = A * sqrt(y), gd = 1 - y / b; out1 = (r2 - f * r1) / g; out2 = (gd * r2 - r1) / g; return true;
    }
    static float burnOf(float excess2, float end) { return sqrt(excess2 + 2 * end) - sqrt(end); }
    static float passBurn(float3 vin, float3 vout, float mu, float low, float reach, float after) {
        float i2 = max(dot(vin, vin), 1e-6f), o2 = max(dot(vout, vout), 1e-6f), vi = sqrt(i2), vo = sqrt(o2);
        float need = acos(clamp(dot(vin, vout) / (vi * vo), -1.0f, 1.0f)), most = asin(1 / (1 + low * i2 / mu)) + asin(1 / (1 + low * o2 / mu)), short_ = max(0.0f, need - most);
        float near = clamp(mu / (vi * vo) * (1 / max(sin(need * 0.5f), 1e-4f) - 1), low, reach * 0.8f);
        float even = abs(sqrt(i2 + 2 * mu / near) - sqrt(o2 + 2 * mu / near)) + 2 * min(vi, vo) * sin(min(short_, 3.14159265f) * 0.5f);
        return even * (short_ < 0.002f ? 1.0f : 1.6f) + max(0.0f, reach / vo / after - 0.05f) * 40;
    }
    #define LOAD4(a, i) float4(a[4 * (i)], a[4 * (i) + 1], a[4 * (i) + 2], a[4 * (i) + 3])
    #define STORE4(a, i, v) { float4 v_ = v; for (uint c = 0; c < 4; c++) a[4 * (i) + c] = v_[c]; }

    """
    static let arcs = """
    uint2 id = thread_position_in_grid.xy; uint k = id.y * uint(scale[1]) + id.x;
    float4 p = LOAD4(starts, id.x), u = LOAD4(startSpeeds, id.x), q = LOAD4(goals, id.y), w = LOAD4(goalSpeeds, id.y); float3 a = 0, b = 0;
    bool good = lambert(p.xyz, q.xyz, u.xyz, q.w - p.w, a, b);
    STORE4(leaving, k, float4((a - u.xyz) * scale[0], good ? 1 : 0)); STORE4(arriving, k, float4((b - w.xyz) * scale[0], good ? 1 : 0));
    """
    static let direct = """
    uint k = thread_position_in_grid.x; float4 a = LOAD4(leaving, k), b = LOAD4(arriving, k); float c3 = dot(a.xyz, a.xyz), e = dot(b.xyz, b.xyz);
    STORE4(cells, k, a.w > 0.5f ? float4(burnOf(c3, ends[0]) + burnOf(e, ends[1]), c3, sqrt(e), 0) : float4(INFINITY, 0, 0, 0));
    """
    static let join = """
    uint2 id = thread_position_in_grid.xy; uint n = uint(ends[6]), m = uint(ends[7]); float4 best = float4(INFINITY, 0, 0, 0); float there = arrivals[4 * id.y + 3];
    for (uint k = 0; k < m; k++) {
        uint i = k * n + id.x, j = id.y * m + k; if (leaving[4 * i + 3] < 0.5f || parting[4 * j + 3] < 0.5f) continue;
        float4 a = LOAD4(leaving, i), b = LOAD4(arriving, j); float c3 = dot(a.xyz, a.xyz), e = dot(b.xyz, b.xyz), total = burnOf(c3, ends[0]) + burnOf(e, ends[1]);
        if (total >= best.x) continue;
        total += passBurn(LOAD4(nearing, i).xyz, LOAD4(parting, j).xyz, ends[2], ends[3], ends[4], (there - passes[4 * k + 3]) * ends[5]);
        if (total < best.x) best = float4(total, c3, sqrt(e), float(k));
    }
    STORE4(cells, id.y * n + id.x, best);
    """
    static let tour = """
    uint2 id = thread_position_in_grid.xy; uint n = uint(ends[6]), m = uint(ends[7]), w = uint(ends[8]); float4 best = float4(INFINITY, 0, 0, 0); float there = arrivals[4 * id.y + 3];
    for (uint l = 0; l < w; l++) {
        uint j = id.y * w + l; if (going[4 * j + 3] < 0.5f) continue;
        float3 c = LOAD4(arriving, j).xyz, away = LOAD4(going, j).xyz; float e = dot(c, c), stop = burnOf(e, ends[1]), when = later[4 * l + 3], after = (there - when) * ends[5];
        for (uint k = 0; k < m; k++) {
            uint i = k * n + id.x, h = l * m + k; if (leaving[4 * i + 3] < 0.5f || parting[4 * h + 3] < 0.5f) continue;
            float3 a = LOAD4(leaving, i).xyz; float c3 = dot(a, a), total = burnOf(c3, ends[0]) + stop; if (total >= best.x) continue;
            total += passBurn(LOAD4(nearing, i).xyz, LOAD4(parting, h).xyz, ends[2], ends[3], ends[4], (when - passes[4 * k + 3]) * ends[5]) + passBurn(LOAD4(meeting, h).xyz, away, ends[9], ends[10], ends[11], after);
            if (total < best.x) best = float4(total, c3, sqrt(e), float(k + 1024 * l));
        }
    }
    STORE4(cells, id.y * n + id.x, best);
    """
}
