import Foundation
import HelioraCore
import Metal
import MLX
import simd

/// Flies the particles as MLX arrays on the graphics chip. Metal then draws from the very memory that MLX wrote, so nothing is copied.
public final class MLXParticleEngine: ParticleEngine, @unchecked Sendable {
    private struct Arrays { var places, speeds: MLXArray; let seeds, origins: MLXArray }
    /// Keeps arrays alive for as long as a picture draws from them.
    private final class Owner { let places, speeds: MLXArray; init(_ p: MLXArray, _ v: MLXArray) { places = p; speeds = v } }
    public let name = "MLX GPU", usesGPU = true
    private var arrays: [ParticleKind: Arrays] = [:]
    private let kernels: [ParticleKind: MLXFast.MLXFastKernel]
    private let device = MTLCreateSystemDefaultDevice()

    init() {
        kernels = Dictionary(uniqueKeysWithValues: ParticleKind.allCases.map { k in
            (k, MLXFast.metalKernel(name: "heliora_\(k.rawValue)", inputNames: ["places", "speeds", "seeds", "origins", "law"], outputNames: ["placesOut", "speedsOut"], source: ParticleKernels.source(k), header: ParticleKernels.header))
        })
    }

    private static func array(_ v: [SIMD4<Float>]) -> MLXArray { v.withUnsafeBytes { MLXArray($0, [v.count, 4], type: Float.self) } }

    public func reset(_ s: ParticleState) throws {
        try MLXGate.run {
            let a = Arrays(places: MLXParticleEngine.array(s.places), speeds: MLXParticleEngine.array(s.speeds), seeds: MLXParticleEngine.array(s.seeds), origins: MLXParticleEngine.array(s.origins))
            eval(a.places, a.speeds, a.seeds, a.origins)
            arrays[s.kind] = a
        }
    }

    public func step(_ kind: ParticleKind, _ law: ParticleLaw) throws -> ParticleFrame {
        try MLXGate.run {
            guard var a = arrays[kind], let kernel = kernels[kind] else { throw ParticleFailure.notStarted }
            let n = kind.count, shape = [n, 4]
            let out = kernel([a.places, a.speeds, a.seeds, a.origins, MLXArray(law.numbers)], grid: (n, 1, 1), threadGroup: (256, 1, 1), outputShapes: [shape, shape], outputDTypes: [.float32, .float32])
            try checkedEval(out)
            a.places = out[0]; a.speeds = out[1]
            arrays[kind] = a
            let p = a.places.asData(access: .noCopyIfContiguous).data, v = a.speeds.asData(access: .noCopyIfContiguous).data
            return ParticleFrame(kind: kind, count: n, places: p.withUnsafeBytes { $0.baseAddress! }, speeds: v.withUnsafeBytes { $0.baseAddress! },
                                 sharedPlaces: device.flatMap { a.places.asMTLBuffer(device: $0, noCopy: true) }, sharedSpeeds: device.flatMap { a.speeds.asMTLBuffer(device: $0, noCopy: true) }, owner: Owner(a.places, a.speeds))
        }
    }
}

/// One door to MLX, so that two threads never use it at once.
enum MLXGate {
    private static let lock = NSLock()
    static func run<T>(_ work: () throws -> T) throws -> T { lock.lock(); defer { lock.unlock() }; return try withError { try work() } }
}

/// ParticleRules once more, in Metal's language.
enum ParticleKernels {
    static let header = """
    static uint mixBits(uint h) { h ^= h >> 16; h *= 0x7FEB352Du; h ^= h >> 15; h *= 0x846CA68Bu; h ^= h >> 16; return h; }
    static float3 chance(uint i, uint step_) {
        uint a = mixBits(i * 0x9E3779B1u + step_ * 0x85EBCA77u), b = mixBits(a + 0x9E3779B9u), c = mixBits(b + 0x9E3779B9u);
        return float3(uint3(a, b, c) >> 8) / 8388608.0f - 1.0f;
    }
    """
    private static let open = """
    uint i = thread_position_in_grid.x;
    float4 p = float4(places[4 * i], places[4 * i + 1], places[4 * i + 2], places[4 * i + 3]), v = float4(speeds[4 * i], speeds[4 * i + 1], speeds[4 * i + 2], speeds[4 * i + 3]);
    float4 seed = float4(seeds[4 * i], seeds[4 * i + 1], seeds[4 * i + 2], seeds[4 * i + 3]);
    float dt = law[0], rate = law[2], level_ = law[3], stir = law[7]; uint number = uint(law[1]); float3 way = float3(law[4], law[5], law[6]), box = float3(law[8], law[9], law[10]);
    float3 g = chance(i, number);
    """
    private static let close = """
    for (uint k = 0; k < 4; k++) { placesOut[4 * i + k] = p[k]; speedsOut[4 * i + k] = v[k]; }
    """
    static func source(_ kind: ParticleKind) -> String { open + "\n" + rules(kind) + "\n" + close }
    private static func rules(_ kind: ParticleKind) -> String {
        switch kind {
        case .ice: """
            float W = rate, shear = 1.5f * W;
            p.xyz -= way; v.y += shear * way.x; float up = p.z + level_;
            v.x += (2 * W * v.y + 3 * W * W * p.x) * dt; v.y -= 2 * W * v.x * dt; v.z -= 13 * W * W * up * dt;
            float rub = min(1.6f * W * dt, 0.5f), kick = stir * sqrt(2 * rub);
            v.x += -v.x * rub + g.x * kick; v.y += -(v.y + shear * p.x) * rub + g.y * kick; v.z += -v.z * rub + g.z * kick * 0.4f;
            p.xyz += v.xyz * dt;
            float wide = 2 * box.x, along = 2 * box.y, k_ = floor(p.x / wide + 0.5f); p.x -= k_ * wide; v.y += k_ * shear * wide; p.y -= floor(p.y / along + 0.5f) * along;
            p.w += dt * (0.12f + 0.5f * seed.x * seed.x); if (p.w > 6.2831855f) p.w -= 6.2831855f;
            """
        case .sparks: """
            float life = 0.28f + 0.95f * seed.x * seed.x; bool waits = false; p.w += dt / life;
            if (p.w >= 1) {
                if (seed.w < level_) { float late = fmod(p.w - 1, 1.0f) * life; v = float4(way * (14 + 30 * seed.y) + g * 7, 0); p = float4(float3(origins[4 * i], origins[4 * i + 1], origins[4 * i + 2]) + way * (rate * 0.02f * late), late / life); }
                else { p.w = 1.5f; waits = true; }
            }
            if (!waits) { float pull = min((1.1f + 3.4f * seed.z) * dt, 1.0f), rough = 26 * sqrt(dt); v.xyz += (way * rate - v.xyz) * pull + g * rough; p.xyz += v.xyz * dt; }
            """
        case .dust: """
            float life = 5 + 9 * seed.x; bool waits = false; p.w += dt / life;
            if (p.w >= 1) {
                if (seed.w < level_) { float late = fmod(p.w - 1, 1.0f), s = sqrt(max(dot(g, g), 1e-3f)); v = float4(g / s * (0.6f + 1.5f * seed.y) + way * 0.4f, 0); p = float4(0, 0, 0, late); }
                else { p.w = 1.5f; waits = true; }
            }
            if (!waits) { float push = rate * (0.15f + 1.35f * seed.z * seed.z); v.xyz += (way * push + box * push * p.w) * dt; p.xyz += v.xyz * dt; }
            """
        case .belt: """
            float4 Q = float4(origins[4 * i], origins[4 * i + 1], origins[4 * i + 2], origins[4 * i + 3]); float turn = p.w + Q.w * dt, m = turn - rint(turn / 6.2831855f) * 6.2831855f, e = v.w, E = m + e * sin(m);
            for (int k = 0; k < 5; k++) E -= (E - e * sin(E) - m) / (1 - e * cos(E));
            p.xyz = (cos(E) - e) * v.xyz + sin(E) * Q.xyz; p.w = m;
            """
        case .fountain: """
            float4 o = float4(origins[4 * i], origins[4 * i + 1], origins[4 * i + 2], origins[4 * i + 3]); float life = box.y * (0.45f + 0.55f * seed.x), age = p.w + dt / life; float3 x = p.xyz, u = v.xyz; bool waits = false;
            if (age < 1 && dot(x, x) < box.x * box.x) age = 1;
            if (age >= 1) {
                if (seed.w < level_) {
                    float late = fmod(age - 1, 1.0f), t = late * life, speed = o.w * (1 - box.z * seed.y), fall = rate / (box.x * box.x); float3 up = o.xyz / length(o.xyz);
                    u = up * speed + (g - up * dot(g, up)) * (stir * speed); x = o.xyz + u * t - up * (0.5f * fall * t * t); u -= up * (fall * t); age = late;
                    if (dot(x, up) < box.x) { x = o.xyz; u += up * (fall * t); age = 0; }
                } else { p.w = 1.5f; waits = true; }
            }
            if (!waits) { float r2 = dot(x, x), pull = rate / (r2 * sqrt(r2)); u -= x * (pull * dt); x += u * dt; p = float4(x, age); v = float4(u, 0); }
            """
        case .kickup: """
            float life = box.z * (0.25f + 0.75f * seed.x); bool waits = false; p.xy -= way.xy; p.w += dt / life;
            if (p.w >= 1) {
                if (seed.w < level_) {
                    float late = fmod(p.w - 1, 1.0f), a = (g.x + 1) * 3.1415927f, r = box.y * (0.35f + 0.65f * fabs(g.y)), speed = stir * (0.30f + 0.70f * seed.z), c = cos(a), s = sin(a);
                    v = float4(c * speed, s * speed, speed * (0.05f + 0.30f * seed.y * seed.y), 0); p = float4(c * r, s * r, 0.05f, late);
                } else { p.w = 1.5f; waits = true; }
            }
            if (!waits) {
                float rub = max(1 - box.x * (0.4f + seed.y) * dt, 0.0f); v.xy *= rub; v.z = v.z * rub - rate * dt; p.xyz += v.xyz * dt;
                if (p.z < 0) { p.z = 0; v.xy *= 0.6f; v.z *= -0.25f; }
            }
            """
        }
    }
}
