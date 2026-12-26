import Foundation
import HelioraCore
import simd

/// Stations and probes built from code, in metres. Station axes: +x to the docking port, +y to the left, +z away from the planet.
/// The materials read as: armour white panels, carbon dark structure, nozzle bare metal, radiator solar cells, drive gold foil, light lamps, trim walls with windows.
enum StationMesh {
    typealias P = SIMD3<Float>
    typealias Material = MeridianMesh.Material
    enum Lamp: Float { case red = 0.2, green = 0.4, amber = 0.6, white = 1 }

    struct Kit {
        var b = MeridianMesh.Builder()
        /// Parts added while this is on turn with the crew ring.
        var turns = false

        private mutating func add(_ make: (inout MeridianMesh.Builder) -> Void) {
            let from = b.vertices.count
            make(&b)
            if turns { for i in from..<b.vertices.count { b.vertices[i].occlusion *= -1 } }
        }
        private static func frame(_ d: P) -> (P, P) { let u = simd_normalize(simd_cross(d, abs(d.z) < 0.9 ? P(0, 0, 1) : P(0, 1, 0))); return (u, simd_cross(d, u)) }
        mutating func tube(_ a: P, _ c: P, _ r0: Float, _ r1: Float? = nil, sides: Int = 20, _ m: Material) {
            let d = simd_normalize(c - a), (u, v) = Kit.frame(d), r1 = r1 ?? r0
            func ring(_ p: P, _ r: Float) -> [P] { (0..<sides).map { let t = Float($0) * 2 * .pi / Float(sides); return p + (u * cos(t) + v * sin(t)) * r } }
            add { $0.prism(ring(a, r0), ring(c, r1), m, mirrored: false) }
        }
        mutating func box(_ c: P, _ s: P, _ m: Material) {
            let h = s / 2, low = [P(-h.x, -h.y, -h.z), P(h.x, -h.y, -h.z), P(h.x, h.y, -h.z), P(-h.x, h.y, -h.z)].map { $0 + c }
            add { $0.prism(low, low.map { $0 + P(0, 0, s.z) }, m, mirrored: false) }
        }
        /// A flat panel from its corner along two edges.
        mutating func panel(_ o: P, _ a: P, _ c: P, _ m: Material, thick: Float = 0.12) {
            let n = simd_normalize(simd_cross(a, c)) * thick / 2, low = [o, o + a, o + a + c, o + c]
            add { $0.prism(low.map { $0 - n }, low.map { $0 + n }, m, mirrored: false) }
        }
        mutating func ball(_ c: P, _ r: Float, _ m: Material, sides: Int = 18, rows: Int = 10) {
            add { b in
                func p(_ i: Int, _ j: Int) -> P { let t = Float(i) / Float(rows) * .pi, a = Float(j) / Float(sides) * 2 * .pi; return c + P(cos(t), sin(t) * cos(a), sin(t) * sin(a)) * r }
                for i in 0..<rows { for j in 0..<sides { b.quad(p(i, j), p(i + 1, j), p(i + 1, j + 1), p(i, j + 1), m) } }
            }
        }
        /// A ring around the x axis with a square section.
        mutating func hoop(x: Float, radius r: Float, width: Float, depth: Float, sides: Int = 48, inner: Material, outer: Material, side: Material) {
            add { b in
                for k in 0..<sides {
                    let a = Float(k) / Float(sides) * 2 * .pi, c = Float(k + 1) / Float(sides) * 2 * .pi
                    func p(_ x0: Float, _ q: Float, _ t: Float) -> P { P(x0, cos(t) * q, sin(t) * q) }
                    let f = x + width / 2, g = x - width / 2, o = r + depth / 2, i = r - depth / 2
                    b.quad(p(g, o, a), p(f, o, a), p(f, o, c), p(g, o, c), outer); b.quad(p(f, i, a), p(g, i, a), p(g, i, c), p(f, i, c), inner, [0.7, 0.7, 0.7, 0.7])
                    b.quad(p(f, o, a), p(f, i, a), p(f, i, c), p(f, o, c), side); b.quad(p(g, i, a), p(g, o, a), p(g, o, c), p(g, i, c), side)
                }
            }
        }
        /// An open girder of four rails with cross pieces.
        mutating func girder(_ a: P, _ c: P, width w: Float, bays: Int, rail: Float = 0.16, _ m: Material = .nozzle) {
            let d = simd_normalize(c - a), (u, v) = Kit.frame(d), corners = [u + v, u - v, -u - v, v - u].map { $0 * w / 2 }
            for q in corners { tube(a + q, c + q, rail, sides: 6, m) }
            for k in 0...bays {
                let p = a + (c - a) * Float(k) / Float(bays)
                for i in 0..<4 {
                    tube(p + corners[i], p + corners[(i + 1) % 4], rail * 0.7, sides: 4, m)
                    if k < bays { let n = a + (c - a) * Float(k + 1) / Float(bays); tube(p + corners[i], n + corners[(i + 1) % 4], rail * 0.55, sides: 4, m) }
                }
            }
        }
        mutating func lamp(_ p: P, _ l: Lamp, _ r: Float = 0.35) {
            let from = b.vertices.count
            box(p, P(repeating: r * 2), .light)
            for i in from..<b.vertices.count { b.vertices[i].occlusion = turns ? -l.rawValue : l.rawValue }
        }
        /// The port that every station shares, with its face at x = 32.
        mutating func port(from x: Float) {
            tube(P(x, 0, 0), P(26.5, 0, 0), 3.4, 2.6, sides: 24, .armour)
            tube(P(26.5, 0, 0), P(30.6, 0, 0), 1.9, sides: 24, .carbon)
            hoop(x: 27.0, radius: 2.7, width: 0.9, depth: 0.5, sides: 32, inner: .carbon, outer: .nozzle, side: .nozzle)
            hoop(x: 31.3, radius: 1.55, width: 1.4, depth: 0.42, sides: 32, inner: .nozzle, outer: .armour, side: .nozzle)
            tube(P(30.4, 0, 0), P(30.9, 0, 0), 1.3, sides: 24, .drive)
            // A white cross stands off the hatch, so a pilot sees any offset at once.
            box(P(31.1, 0, 0), P(0.1, 1.5, 0.14), .light); box(P(31.1, 0, 0), P(0.1, 0.14, 1.5), .light)
            for k in 0..<3 { let t = Float(k) * 2 * .pi / 3 + .pi / 2, d = P(0, cos(t), sin(t)); tube(P(30.7, 0, 0) + d * 1.9, P(32.3, 0, 0) + d * 1.72, 0.30, 0.16, sides: 6, .carbon) }
            for (p, l) in [(P(26.6, 3.6, 0), Lamp.red), (P(26.6, -3.6, 0), .green), (P(26.6, 0, 3.6), .white), (P(26.6, 0, -3.6), .white)] { tube(P(26.6, p.y * 0.7, p.z * 0.7), p, 0.12, sides: 6, .nozzle); lamp(p, l, 0.42) }
        }
        /// A wing of solar cells on a mast.
        mutating func wing(root: P, along: P, chord: P, length: Float, bays: Int) {
            let d = simd_normalize(along), c = simd_normalize(chord), w = simd_length(chord)
            tube(root, root + d * (length + 1), 0.32, sides: 8, .nozzle)
            for k in 0..<bays {
                let step = length / Float(bays), at = root + d * (2 + Float(k) * step)
                for s: Float in [-1, 1] { panel(at + c * (s > 0 ? 0.6 : -0.6 - w), d * (step - 0.5), c * w, .radiator); panel(at + c * (s > 0 ? 0.45 : -0.6), d * (step - 0.5), c * 0.15, .carbon, thick: 0.3) }
            }
            lamp(root + d * (length + 1.4), .amber, 0.4)
        }
    }

    static func build(_ id: StationID) -> [HullVertex] {
        var k = Kit()
        switch id {
        case .meridianDock:
            k.port(from: 14)
            k.tube(P(-46, 0, 0), P(14, 0, 0), 4.6, sides: 28, .trim)
            k.hoop(x: 14, radius: 4.6, width: 1.4, depth: 1.0, sides: 32, inner: .carbon, outer: .carbon, side: .carbon); k.hoop(x: -30, radius: 4.8, width: 1.6, depth: 1.0, sides: 32, inner: .carbon, outer: .carbon, side: .carbon)
            // The crew ring turns for weight. Its hub runs on the spine.
            k.turns = true
            k.hoop(x: -12, radius: 40, width: 8.5, depth: 5.5, sides: 64, inner: .armour, outer: .armour, side: .trim)
            k.hoop(x: -12, radius: 43.1, width: 5, depth: 0.7, sides: 64, inner: .carbon, outer: .carbon, side: .carbon)
            k.hoop(x: -12, radius: 6.4, width: 6, depth: 2.6, sides: 32, inner: .carbon, outer: .armour, side: .carbon)
            for i in 0..<4 {
                let t = Float(i) * .pi / 2, d = P(0, cos(t), sin(t)), o = P(-12, 0, 0)
                k.tube(o + d * 7, o + d * 37.4, 1.55, sides: 14, .armour); k.tube(o + d * 20, o + d * 23, 2.1, sides: 14, .carbon); k.lamp(o + d * 43.9, .red, 0.45)
            }
            for i in 0..<8 { let t = Float(i) * .pi / 4, d = P(0, cos(t), sin(t)); k.tube(P(-12, 0, 0) + d * 37.6, P(-12, 0, 0) + d * 42.9, 4.5, 4.5, sides: 6, .carbon) }
            k.turns = false
            // Shipyard cradle at the stern, power and radiators.
            k.tube(P(-46, 0, 0), P(-54, 0, 0), 7.5, 5.0, sides: 20, .armour); k.tube(P(-54, 0, 0), P(-57, 0, 0), 3.0, sides: 16, .drive)
            for s: Float in [-1, 1] {
                k.wing(root: P(-50, 7 * s, 0), along: P(0, s, 0), chord: P(9, 0, 0), length: 58, bays: 5)
                k.panel(P(-52, -7, 7 * s), P(0, 14, 0), P(0, 0, 30 * s), .armour, thick: 0.3)
                for j in 0..<6 { k.tube(P(-51.7, -6 + Float(j) * 2.4, 7 * s), P(-51.7, -6 + Float(j) * 2.4, 37 * s), 0.18, sides: 5, .nozzle) }
                k.girder(P(-38, 0, 6 * s), P(8, 0, 6 * s), width: 1.6, bays: 14)
            }
            for i in 0..<5 { let t = Float(i) * 2 * .pi / 5; k.ball(P(-40, cos(t) * 8, sin(t) * 8), 3.1, .drive) }
        case .seleneGateway:
            k.port(from: 16)
            k.tube(P(4, 0, 0), P(16, 0, 0), 3.4, sides: 24, .armour); k.tube(P(-12, 0, 0), P(4, 0, 0), 4.4, sides: 28, .trim)
            k.ball(P(-15, 0, 0), 5.4, .armour, sides: 24, rows: 14)
            // Habitats on both sides of the node.
            for s: Float in [-1, 1] {
                k.tube(P(-15, 4 * s, 0), P(-15, 9 * s, 0), 1.7, sides: 16, .carbon); k.tube(P(-15, 9 * s, 0), P(-15, 25 * s, 0), 4.2, sides: 24, .trim)
                k.tube(P(-15, 25 * s, 0), P(-15, 28 * s, 0), 4.2, 2.2, sides: 24, .armour); k.lamp(P(-15, 28.6 * s, 0), s > 0 ? .red : .green, 0.5)
            }
            k.tube(P(-15, 0, 5), P(-15, 0, 13), 2.6, sides: 18, .armour); k.tube(P(-15, 0, 13), P(-15, 0, 15), 3.4, 1.6, sides: 18, .carbon)
            // A girder with tanks of oxygen and hydrogen from the lunar poles.
            k.girder(P(-20, 0, 0), P(-74, 0, 0), width: 4.2, bays: 12, rail: 0.24)
            for i in 0..<4 { let x = -28 - Float(i) * 10.5; for s: Float in [-1, 1] { k.ball(P(x, 0, 6.9 * s), 4.3, i % 2 == 0 ? .armour : .drive); k.tube(P(x, 0, 2 * s), P(x, 0, 3.4 * s), 0.8, sides: 10, .nozzle) } }
            for s: Float in [-1, 1] {
                // Round fans of solar cells.
                let c = P(-52, 33 * s, 0)
                k.tube(P(-52, 2 * s, 0), c, 0.45, sides: 8, .nozzle)
                for j in 0..<12 {
                    let a = Float(j) * .pi / 6 + 0.02, e = Float(j + 1) * .pi / 6 - 0.02
                    func q(_ t: Float, _ r: Float) -> P { c + P(cos(t) * r, 0, sin(t) * r) }
                    let low = [q(a, 1.2), q(a, 15), q((a + e) / 2, 15.3), q(e, 15), q(e, 1.2)], n = P(0, 0.06, 0)
                    k.b.prism(low.map { $0 - n }, low.map { $0 + n }, .radiator, mirrored: false)
                    k.tube(q(a - 0.02, 1.2), q(a - 0.02, 15.4), 0.14, sides: 5, .nozzle)
                }
                k.tube(c - P(0, 0.6, 0), c + P(0, 0.6, 0), 1.5, sides: 16, .drive); k.lamp(c + P(0, 1.2 * s, 0), .amber, 0.4)
            }
            k.tube(P(-74, 0, 0), P(-79, 0, 0), 3.2, 1.8, sides: 18, .carbon)
            for j in 0..<4 { let t = Float(j) * .pi / 2 + .pi / 4; k.tube(P(-78, cos(t) * 2, sin(t) * 2), P(-81, cos(t) * 2.6, sin(t) * 2.6), 0.5, 1.0, sides: 10, .nozzle) }
        case .aresSpire:
            k.port(from: 12)
            k.tube(P(-14, 0, 0), P(12, 0, 0), 6.0, 5.0, sides: 24, .trim); k.hoop(x: 12, radius: 5.2, width: 1.6, depth: 1.2, sides: 28, inner: .carbon, outer: .drive, side: .carbon)
            // The spire hangs towards Mars. A counterweight above keeps it upright.
            func deck(_ a: Float, _ r0: Float, _ c: Float, _ r1: Float, _ m: Material) { k.tube(P(-14, 0, a), P(-14, 0, c), r0, r1, sides: 24, m) }
            deck(-9, 9.5, 9, 9.5, .armour); deck(9, 8.0, 34, 4.4, .trim); deck(34, 5.6, 37, 5.6, .carbon); deck(37, 3.2, 74, 2.0, .armour); deck(74, 3.4, 77, 3.4, .carbon)
            deck(-9, 8.0, -40, 4.6, .trim); deck(-40, 6.0, -43, 6.0, .carbon); deck(-43, 3.4, -86, 1.7, .armour); deck(-86, 3.0, -89, 3.0, .drive); deck(-89, 1.2, -116, 0.25, .nozzle)
            k.ball(P(-14, 0, 86), 9.5, .carbon, sides: 24, rows: 14); k.tube(P(-14, 0, 84), P(-14, 0, 88), 9.9, sides: 28, .drive)
            for (z, r) in [(Float(22), Float(12.5)), (-24, 13.5), (-60, 9.0)] {
                // Decks with windows stand out on short arms.
                let low = (0..<28).map { let t = Float($0) * 2 * .pi / 28; return P(-14 + cos(t) * r, sin(t) * r, z - 1.7) }
                k.b.prism(low, low.map { $0 + P(0, 0, 3.4) }, .trim, mirrored: false)
                for j in 0..<4 { let t = Float(j) * .pi / 2 + .pi / 4; k.lamp(P(-14 + cos(t) * (r + 0.4), sin(t) * (r + 0.4), z), j % 2 == 0 ? .amber : .white, 0.4) }
            }
            for j in 0..<6 {
                // Petals of solar cells open behind the hub.
                let t = Float(j) * .pi / 3 + .pi / 6, d = P(0, cos(t), sin(t)), c = P(0, -sin(t), cos(t))
                if abs(d.z) > 0.95 { continue }
                k.wing(root: P(-24, 0, 0) + d * 10, along: d, chord: c * 5.2, length: 38, bays: 4)
            }
            k.tube(P(-24, 0, 0), P(-14, 0, 0), 5, 7, sides: 20, .carbon); k.tube(P(-28, 0, 0), P(-24, 0, 0), 10.5, sides: 24, .armour)
            k.lamp(P(-14, 0, 96.5), .red, 0.7); k.lamp(P(-14, 0, -116.5), .red, 0.5)
        }
        return k.b.vertices
    }

    /// An instrument carrier: gold body, dish, boom and two small wings. About four metres across.
    static func probe() -> [HullVertex] {
        var k = Kit()
        k.tube(P(-0.9, 0, 0), P(0.9, 0, 0), 0.75, sides: 8, .drive); k.tube(P(0.9, 0, 0), P(1.05, 0, 0), 0.55, sides: 16, .carbon)
        k.tube(P(1.05, 0, 0), P(1.5, 0, 0), 0.25, 1.15, sides: 20, .armour); k.tube(P(-1.2, 0, 0), P(-0.9, 0, 0), 0.45, 0.25, sides: 12, .nozzle)
        for s: Float in [-1, 1] { k.panel(P(-0.55, 0.9 * s, 0), P(1.1, 0, 0), P(0, 1.7 * s, 0), .radiator, thick: 0.04) }
        k.tube(P(0, 0, 0.7), P(0, 0, 3.0), 0.05, sides: 6, .nozzle); k.box(P(0, 0, 3.0), P(repeating: 0.24), .carbon); k.lamp(P(0, 0, -0.77), .green, 0.035)
        return k.b.vertices
    }
    /// The docking ring that unfolds on the ship's nose. Ship axes; its face is 30 m from the centre.
    static func noseRing() -> [HullVertex] {
        var b = MeridianMesh.Builder()
        b.lathe([SIMD2(30.0, 1.32), SIMD2(30.0, 1.62), SIMD2(29.2, 1.62), SIMD2(28.2, 1.15)], at: P(0, 0, -0.1), sides: 28, .nozzle); b.lathe([SIMD2(30.0, 1.32), SIMD2(28.9, 1.25)], at: P(0, 0, -0.1), sides: 28, .carbon, inward: true)
        b.disc(x: 28.95, radius: 1.25, at: P(0, 0, -0.1), sides: 28, .trim)
        return b.vertices
    }
}

/// One station or probe in a frame.
struct StructureUniforms {
    var matrix = matrix_identity_float4x4, shadow = matrix_identity_float4x4
    var sun = SIMD4<Float>.zero, planetLight = SIMD4<Float>.zero, planetColor = SIMD4<Float>.zero, info = SIMD4<Float>.zero
}
struct StructureDraw {
    enum Mesh: Hashable { case station(StationID), probe }
    var mesh: Mesh
    var uniforms: StructureUniforms
}
struct HandleInstance { var at, along, color: SIMD4<Float> }

/// A handle of the planned burn as it stands on the screen.
public struct ScreenHandle: Sendable {
    public var handle: NodeHandle
    /// Where to take hold of it, in 0...1 from the top left.
    public var point: SIMD2<Double>
    /// How the tip moves across the screen along its arrow, in shares of the view height, from the node to the tip.
    public var along: SIMD2<Double>
}
