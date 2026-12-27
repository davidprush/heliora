import Foundation
import simd

/// ISV Meridian, built from code: a faceted lifting body in white armour over a charcoal frame.
/// Ship axes in metres: +x nose, +y port, +z dorsal.
enum MeridianMesh {
    typealias P = SIMD3<Float>
    enum Material: Float { case armour = 0, carbon, nozzle, radiator, drive, light, trim }

    /// Where the drive and the thrusters sit. The renderer places plumes here.
    static let nozzleExit = P(-37.2, 0, 1.3)
    static let auxiliaryExits = [P(-33.4, 5.6, 0.9), P(-33.4, -5.6, 0.9)]
    static let thrusters: [(position: P, direction: P)] = [
        (P(25, 5.7, 0.2), P(0, 1, 0)), (P(25, -5.7, 0.2), P(0, -1, 0)), (P(24, 3, 1.5), P(0, 0, 1)), (P(24, -3, 1.5), P(0, 0, 1)),
        (P(24, 3, -1.4), P(0, 0, -1)), (P(24, -3, -1.4), P(0, 0, -1)), (P(-24, 12.4, 0.4), P(0, 1, 0)), (P(-24, -12.4, 0.4), P(0, -1, 0)),
        (P(-23, 8, 4.4), P(0, 0, 1)), (P(-23, -8, 4.4), P(0, 0, 1)), (P(-23, 8, -2.6), P(0, 0, -1)), (P(-23, -8, -2.6), P(0, 0, -1)),
        (P(28.8, 2.4, 0), P(1, 0, 0)), (P(28.8, -2.4, 0), P(1, 0, 0)), (P(-31.5, 8.2, 1.7), P(-1, 0, 0)), (P(-31.5, -8.2, 1.7), P(-1, 0, 0))
    ]

    struct Builder {
        var vertices: [HullVertex] = []

        mutating func triangle(_ a: P, _ b: P, _ c: P, _ m: Material, _ o: SIMD3<Float> = [1, 1, 1]) {
            let n = simd_cross(b - a, c - a), l = simd_length(n)
            guard l > 1e-6 else { return }
            for (p, ao) in [(a, o.x), (b, o.y), (c, o.z)] { vertices.append(HullVertex(p, n / l, material: m.rawValue, occlusion: ao)) }
        }
        /// Corners run counter-clockwise seen from outside.
        mutating func quad(_ a: P, _ b: P, _ c: P, _ d: P, _ m: Material, _ o: SIMD4<Float> = [1, 1, 1, 1]) {
            triangle(a, b, c, m, [o.x, o.y, o.z]); triangle(a, c, d, m, [o.x, o.z, o.w])
        }
        /// The same quad on both sides of the hull.
        mutating func pair(_ a: P, _ b: P, _ c: P, _ d: P, _ m: Material, _ o: SIMD4<Float> = [1, 1, 1, 1]) {
            func f(_ p: P) -> P { P(p.x, -p.y, p.z) }
            quad(a, b, c, d, m, o)
            quad(f(d), f(c), f(b), f(a), m, [o.w, o.z, o.y, o.x])
        }
        /// A closed prism between two matching outlines.
        mutating func prism(_ lower: [P], _ upper: [P], _ m: Material, mirrored: Bool) {
            let center = (lower + upper).reduce(P.zero, +) / Float(lower.count * 2)
            func face(_ q: [P]) {
                let n = simd_cross(q[1] - q[0], q[2] - q[0]), mid = q.reduce(P.zero, +) / Float(q.count)
                let r = simd_dot(n, mid - center) >= 0 ? q : Array(q.reversed())
                for i in 1..<(r.count - 1) {
                    triangle(r[0], r[i], r[i + 1], m)
                    if mirrored { let f = [r[0], r[i + 1], r[i]].map { P($0.x, -$0.y, $0.z) }; triangle(f[0], f[1], f[2], m) }
                }
            }
            face(lower); face(upper)
            for i in lower.indices { let j = (i + 1) % lower.count; face([lower[i], lower[j], upper[j], upper[i]]) }
        }
        /// A surface of revolution around the x axis. Points are (x, radius), front to back.
        mutating func lathe(_ profile: [SIMD2<Float>], at c: P, sides: Int, _ m: Material, inward: Bool = false) {
            for k in 0..<sides {
                let a = 2 * Float.pi * Float(k) / Float(sides), b = 2 * Float.pi * Float(k + 1) / Float(sides)
                func p(_ q: SIMD2<Float>, _ t: Float) -> P { c + P(q.x, q.y * cos(t), q.y * sin(t)) }
                for i in 0..<(profile.count - 1) {
                    let u = profile[i], v = profile[i + 1]
                    if inward { quad(p(u, a), p(v, a), p(v, b), p(u, b), m, [0.7, 0.45, 0.45, 0.7]) } else { quad(p(u, a), p(u, b), p(v, b), p(v, a), m) }
                }
            }
        }
        mutating func disc(x: Float, radius: Float, at c: P, sides: Int, _ m: Material) {
            for k in 0..<sides {
                let a = 2 * Float.pi * Float(k) / Float(sides), b = 2 * Float.pi * Float(k + 1) / Float(sides)
                triangle(c + P(x, 0, 0), c + P(x, radius * cos(b), radius * sin(b)), c + P(x, radius * cos(a), radius * sin(a)), m)
            }
        }
    }

    /// Three legs. They swing down from the belly and lock with their pads under the hull.
    static func gear(extension out: Float) -> [HullVertex] {
        var b = Builder()
        for (hinge, foot, sense) in [(P(13.6, 0, -1.3), P(16, 0, -5.6), Float(1)), (P(-13.4, 7.4, -1.2), P(-15, 8.6, -5.6), Float(-1)), (P(-13.4, -7.4, -1.2), P(-15, -8.6, -5.6), Float(-1))] {
            var leg = Builder()
            func beam(_ a: P, _ c: P, _ r: Float, _ m: Material) {
                let d = simd_normalize(c - a), u = simd_normalize(simd_cross(d, abs(d.y) < 0.9 ? P(0, 1, 0) : P(1, 0, 0))), v = simd_cross(d, u)
                func ring(_ p: P) -> [P] { (0..<8).map { let t = Float($0) * .pi / 4 + .pi / 8; return p + (u * cos(t) + v * sin(t)) * r } }
                leg.prism(ring(a), ring(c), m, mirrored: false)
            }
            let knee = hinge + (foot - hinge) * 0.52, ankle = foot + P(0, 0, 0.42)
            beam(hinge, knee, 0.46, .armour); beam(knee - (foot - hinge) * 0.06, ankle, 0.27, .nozzle); beam(knee, knee + (foot - hinge) * 0.05, 0.56, .carbon)
            beam(hinge + P(-3.4 * sense, 0, 0.1), knee, 0.17, .carbon)
            for s: Float in [-1, 1] { beam(hinge + P(0.2, 1.1 * s, 0), knee + P(0, 0.35 * s, 0), 0.10, .trim) }
            beam(foot + P(0, 0, 0.06), foot + P(0, 0, 0.30), 1.15, .carbon); beam(foot, foot + P(0, 0, 0.08), 1.32, .trim); beam(foot + P(0, 0, 0.28), foot + P(0, 0, 0.62), 0.48, .armour)
            let a = (1 - out) * 1.45 * sense, c = cos(a), s = sin(a)
            func turn(_ x: Float, _ z: Float) -> (Float, Float) { (c * x - s * z, s * x + c * z) }
            b.vertices += leg.vertices.map { v in
                var v = v
                let p = turn(v.x - hinge.x, v.z - hinge.z), n = turn(v.nx, v.nz)
                v.x = hinge.x + p.0; v.z = hinge.z + p.1; v.nx = n.0; v.nz = n.1
                return v
            }
        }
        return b.vertices
    }

    static func build() -> [HullVertex] {
        var b = Builder()
        // Cross sections: x, deck half-width and height, shoulder, chine, belly.
        let s: [[Float]] = [
            [28.5, 3.9, 0.95, 5.0, 0.62, 5.5, 0.05, 4.6, -0.85],
            [24.0, 4.1, 1.55, 5.7, 0.98, 6.4, 0.05, 5.1, -1.25],
            [14.0, 4.3, 2.85, 6.8, 1.75, 8.1, 0.05, 6.0, -1.80],
            [3.0, 4.7, 4.55, 8.0, 2.85, 10.1, 0.08, 7.1, -2.30],
            [-8.0, 4.9, 5.75, 8.9, 3.80, 11.9, 0.12, 8.1, -2.60],
            [-18.0, 4.7, 6.05, 9.2, 4.20, 12.8, 0.18, 8.5, -2.65],
            [-27.0, 4.2, 5.45, 8.6, 3.80, 12.2, 0.25, 8.1, -2.35],
            [-31.0, 3.6, 4.20, 7.4, 3.05, 10.6, 0.25, 6.9, -1.75]
        ]
        func deck(_ r: [Float]) -> P { P(r[0], r[1], r[2]) }
        func shoulder(_ r: [Float]) -> P { P(r[0], r[3], r[4]) }
        func chine(_ r: [Float]) -> P { P(r[0], r[5], r[6]) }
        func belly(_ r: [Float]) -> P { P(r[0], r[7], r[8]) }
        func flip(_ p: P) -> P { P(p.x, -p.y, p.z) }
        for i in 0..<(s.count - 1) {
            let f = s[i], r = s[i + 1], nose = i == 0
            let skin: Material = nose ? .carbon : .armour
            b.quad(deck(f), deck(r), flip(deck(r)), flip(deck(f)), skin)
            b.pair(shoulder(f), shoulder(r), deck(r), deck(f), skin)
            // The flank is split: white above, charcoal along the chine.
            let mf = shoulder(f) + (chine(f) - shoulder(f)) * 0.52, mr = shoulder(r) + (chine(r) - shoulder(r)) * 0.52
            b.pair(mf, mr, shoulder(r), shoulder(f), skin, [0.9, 0.9, 1, 1])
            b.pair(chine(f), chine(r), mr, mf, .carbon, [0.8, 0.8, 0.9, 0.9])
            b.pair(belly(f), belly(r), chine(r), chine(f), .carbon, [0.7, 0.7, 0.8, 0.8])
            b.quad(flip(belly(f)), flip(belly(r)), belly(r), belly(f), .carbon, [0.75, 0.75, 0.75, 0.75])
        }
        // Blunt nose and stern plates.
        let n = s[0], t = s[s.count - 1]
        b.quad(flip(shoulder(n)), flip(deck(n)), deck(n), shoulder(n), .carbon)
        b.quad(flip(chine(n)), flip(shoulder(n)), shoulder(n), chine(n), .carbon)
        b.quad(flip(belly(n)), flip(chine(n)), chine(n), belly(n), .carbon)
        b.quad(shoulder(t), deck(t), flip(deck(t)), flip(shoulder(t)), .carbon, [0.6, 0.6, 0.6, 0.6])
        b.quad(chine(t), shoulder(t), flip(shoulder(t)), flip(chine(t)), .carbon, [0.6, 0.6, 0.6, 0.6])
        b.quad(belly(t), chine(t), flip(chine(t)), flip(belly(t)), .carbon, [0.6, 0.6, 0.6, 0.6])

        // Swept chine blades: long, thin and dark at the edge.
        let rootF = P(12, 8.2, 0.12), rootA = P(-26, 12.0, 0.35), tipF = P(-13, 17.6, -0.35), tipA = P(-24.5, 18.4, -0.35)
        let midF = rootF + (tipF - rootF) * 0.86 + P(-2.6, 0, 0), midA = rootA + (tipA - rootA) * 0.80
        let up = P(0, 0, 0.36)
        b.prism([rootF, midF, midA, rootA].map { $0 - up }, [rootF, midF, midA, rootA].map { $0 + up }, .armour, mirrored: true)
        b.prism([rootF + P(2.4, 0, 0), tipF, tipA, midA, midF, rootF].map { $0 - up * 0.7 }, [rootF + P(2.4, 0, 0), tipF, tipA, midA, midF, rootF].map { $0 + up * 0.7 }, .carbon, mirrored: true)

        // Raked frames that wrap the canopy and rise over the drive.
        let frame: [(P, P)] = [(P(5, 5.0, 4.45), P(6, 7.7, 2.75)), (P(-8, 5.3, 6.1), P(-7, 8.9, 4.0)), (P(-19, 5.1, 6.9), P(-18, 9.6, 4.7)), (P(-29.5, 4.4, 6.5), P(-30, 9.0, 4.3))]
        for i in 0..<(frame.count - 1) {
            let (a0, a1) = frame[i], (c0, c1) = frame[i + 1], down = P(0, 0, i == 0 ? 0.30 : 0.75)
            b.prism([a1 - down, c1 - down, c0 - down, a0 - down], [a1 + P(0, 0, 0.12), c1 + P(0, 0, 0.12), c0 + P(0, 0, 0.12), a0 + P(0, 0, 0.12)], .carbon, mirrored: true)
        }
        // Dorsal spine, which carries the staged spinal mount.
        b.prism([P(20, -0.9, 1.9), P(20, 0.9, 1.9), P(4, 1.4, 4.2), P(4, -1.4, 4.2)], [P(19, -0.6, 2.75), P(19, 0.6, 2.75), P(4, 1.0, 4.95), P(4, -1.0, 4.95)], .trim, mirrored: false)
        b.prism([P(-19, -1.5, 5.8), P(-19, 1.5, 5.8), P(-30.5, 1.7, 4.2), P(-30.5, -1.7, 4.2)], [P(-20, -1.0, 6.9), P(-20, 1.0, 6.9), P(-31, 1.2, 5.9), P(-31, -1.2, 5.9)], .carbon, mirrored: false)
        // Canted fins.
        b.prism([P(-18, 9.4, 4.0), P(-30, 9.5, 3.6), P(-34, 13.6, 9.4), P(-29, 13.2, 9.3)], [P(-18, 9.9, 3.8), P(-30, 10.0, 3.4), P(-34, 13.9, 9.3), P(-29, 13.5, 9.2)], .carbon, mirrored: true)
        // Radiators: three glowing panels a side, folded back along the flank.
        for k in 0..<3 {
            let offset = P(-12.5 - Float(k) * 5.4, 0, 0), thickness = P(0, 0, 0.18)
            let panel: [P] = [P(0, 9.6, 3.35), P(-4.7, 9.7, 3.45), P(-5.6, 14.9, 2.15), P(-1.1, 14.6, 2.05)].map { $0 + offset }
            b.prism(panel, panel.map { $0 + thickness }, .radiator, mirrored: true)
        }
        // Main magnetic nozzle with its coil rings, and two auxiliaries.
        let c = P(0, 0, 1.3)
        b.lathe([[-29, 3.4], [-31.5, 3.5], [-32.2, 2.7], [-34, 2.9], [-37.2, 3.9]], at: c, sides: 40, .nozzle)
        b.lathe([[-32.4, 1.7], [-35, 2.7], [-37.2, 3.75]], at: c, sides: 40, .nozzle, inward: true)
        b.lathe([[-37.2, 3.9], [-37.2, 3.75]], at: c, sides: 40, .nozzle)
        b.disc(x: -32.6, radius: 1.9, at: c, sides: 40, .drive)
        for (x, r) in [(Float(-32.9), Float(3.35)), (-34.5, 3.75), (-36.1, 4.2)] { b.lathe([[x + 0.34, r - 0.45], [x + 0.26, r], [x - 0.26, r], [x - 0.34, r - 0.45]], at: c, sides: 40, .trim) }
        for side in [Float(5.6), -5.6] {
            let q = P(0, side, 0.9)
            b.lathe([[-29.5, 1.6], [-31.5, 1.5], [-33.4, 1.95]], at: q, sides: 26, .nozzle)
            b.lathe([[-31.4, 0.9], [-33.4, 1.85]], at: q, sides: 26, .nozzle, inward: true)
            b.disc(x: -31.5, radius: 1.0, at: q, sides: 26, .drive)
        }
        // A short bell of eight sides around every thruster port.
        for t in thrusters {
            let d = t.direction, u = abs(d.z) < 0.9 ? simd_normalize(simd_cross(d, P(0, 0, 1))) : P(1, 0, 0), v = simd_cross(d, u)
            func ring(_ along: Float, _ r: Float) -> [P] { (0..<8).map { let a = (Float($0) + 0.5) * .pi / 4; return t.position + d * along + (u * cos(a) + v * sin(a)) * r } }
            b.prism(ring(-0.45, 0.34), ring(0.10, 0.44), .nozzle, mirrored: false)
        }
        // Navigation strips.
        b.prism([P(8, 7.55, 2.05), P(-6, 9.05, 3.35), P(-6, 9.12, 3.24), P(8, 7.62, 1.94)], [P(8, 7.62, 2.10), P(-6, 9.12, 3.40), P(-6, 9.19, 3.29), P(8, 7.69, 1.99)], .light, mirrored: true)
        return b.vertices
    }

    /// Flat-shaded lumpy rock as (position, normal) pairs.
    static func rock(seed: Float) -> [SIMD3<Float>] {
        let g: Float = 1.618_034
        let v: [P] = [[-1, g, 0], [1, g, 0], [-1, -g, 0], [1, -g, 0], [0, -1, g], [0, 1, g], [0, -1, -g], [0, 1, -g], [g, 0, -1], [g, 0, 1], [-g, 0, -1], [-g, 0, 1]].map { simd_normalize($0) }
        let f = [[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11], [1, 5, 9], [5, 11, 4], [11, 10, 2], [10, 7, 6], [7, 1, 8], [3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9], [4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1]]
        func lump(_ p: P) -> P {
            let n = simd_normalize(p)
            let broad: Float = sin(n.x * 4.1 + seed) * cos(n.y * 3.7 - seed), fine: Float = sin(n.z * 7.3 + seed * 2)
            return n * (0.82 + 0.20 * broad + 0.12 * fine)
        }
        var out: [P] = []
        for t in f {
            let (a, b, c) = (v[t[0]], v[t[1]], v[t[2]]), ab = a + b, bc = b + c, ca = c + a
            for tri in [[a, ab, ca], [ab, b, bc], [ca, bc, c], [ab, bc, ca]] {
                let q = tri.map(lump), n = simd_normalize(simd_cross(q[1] - q[0], q[2] - q[0]))
                for p in q { out.append(p); out.append(n) }
            }
        }
        return out
    }
}
