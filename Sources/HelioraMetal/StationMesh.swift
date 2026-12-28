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
        case .phobosAnchor:
            k.port(from: 14)
            k.tube(P(-26, 0, 0), P(14, 0, 0), 3.6, 3.0, sides: 24, .armour)
            k.turns = true
            k.hoop(x: -6, radius: 19, width: 4.0, depth: 3.4, sides: 44, inner: .trim, outer: .armour, side: .carbon)
            for j in 0..<3 {
                let t = Float(j) * 2 * .pi / 3
                k.tube(P(-6, cos(t) * 3.2, sin(t) * 3.2), P(-6, cos(t) * 17.5, sin(t) * 17.5), 1.1, sides: 12, .nozzle)
                k.lamp(P(-6, cos(t) * 21.1, sin(t) * 21.1), j == 0 ? .amber : .white, 0.45)
            }
            k.turns = false
            k.girder(P(-26, 0, 0), P(-58, 0, 0), width: 3.8, bays: 8, rail: 0.22)
            for s: Float in [-1, 1] {
                k.wing(root: P(-36, 2.2 * s, 0), along: P(0, s, 0), chord: P(7.0, 0, 0), length: 24, bays: 5)
                k.ball(P(-48, 0, 5.5 * s), 3.6, .drive)
            }
            k.lamp(P(-59, 0, 0), .red, 0.55)
        case .ceresFoundry:
            k.port(from: 16)
            k.tube(P(-54, 0, 0), P(16, 0, 0), 4.8, 3.8, sides: 24, .carbon)
            k.turns = true
            for xRing: Float in [-8, -28] {
                k.hoop(x: xRing, radius: 28, width: 5.2, depth: 4.2, sides: 52, inner: .trim, outer: .armour, side: .carbon)
                for j in 0..<4 {
                    let t = Float(j) * .pi / 2 + (xRing < -15 ? .pi / 4 : 0)
                    k.tube(P(xRing, cos(t) * 4.4, sin(t) * 4.4), P(xRing, cos(t) * 26.2, sin(t) * 26.2), 1.4, sides: 14, .nozzle)
                    k.lamp(P(xRing, cos(t) * 30.5, sin(t) * 30.5), j % 2 == 0 ? .amber : .green, 0.5)
                }
            }
            k.turns = false
            k.girder(P(-54, 0, 0), P(-96, 0, 0), width: 5.4, bays: 10, rail: 0.28)
            for i in 0..<3 {
                let x = -62 - Float(i) * 11
                for s: Float in [-1, 1] { k.ball(P(x, 6.8 * s, 0), 4.8, .drive) }
            }
            for s: Float in [-1, 1] {
                k.panel(P(-92, 0, 3.5 * s), P(34, 0, 0), P(0, 0, 14 * s), .radiator, thick: 0.18)
                k.lamp(P(-95, 0, 18 * s), s > 0 ? .red : .green, 0.55)
            }
        case .europaRelay:
            k.port(from: 14)
            k.tube(P(-42, 0, 0), P(14, 0, 0), 4.6, 3.4, sides: 24, .armour)
            k.turns = true
            k.hoop(x: -12, radius: 24, width: 5.6, depth: 4.8, sides: 48, inner: .trim, outer: .armour, side: .drive)
            for j in 0..<6 {
                let t = Float(j) * .pi / 3
                k.tube(P(-12, cos(t) * 4.2, sin(t) * 4.2), P(-12, cos(t) * 21.8, sin(t) * 21.8), 1.2, sides: 12, .carbon)
                k.lamp(P(-12, cos(t) * 26.8, sin(t) * 26.8), j % 2 == 0 ? .white : .amber, 0.45)
            }
            k.turns = false
            k.girder(P(-42, 0, 0), P(-82, 0, 0), width: 4.6, bays: 9, rail: 0.24)
            k.tube(P(-64, 0, 2.5), P(-64, 0, 14), 1.0, sides: 12, .nozzle)
            k.tube(P(-64, 0, 14), P(-64, 0, 17.5), 1.6, 9.5, sides: 28, .armour)
            for s: Float in [-1, 1] {
                k.wing(root: P(-52, 2.8 * s, 0), along: P(0, s, 0), chord: P(8.0, 0, 0), length: 30, bays: 6)
                k.lamp(P(-82, 0, 4.5 * s), .amber, 0.5)
            }
        case .titanOrbital:
            k.port(from: 16)
            k.tube(P(-48, 0, 0), P(16, 0, 0), 5.0, 3.6, sides: 24, .trim)
            k.turns = true
            k.hoop(x: -14, radius: 26, width: 5.0, depth: 4.2, sides: 52, inner: .trim, outer: .carbon, side: .armour)
            for j in 0..<4 {
                let t = Float(j) * .pi / 2
                k.tube(P(-14, cos(t) * 4.6, sin(t) * 4.6), P(-14, cos(t) * 24.0, sin(t) * 24.0), 1.35, sides: 14, .nozzle)
                k.lamp(P(-14, cos(t) * 28.6, sin(t) * 28.6), .amber, 0.52)
            }
            k.turns = false
            k.girder(P(-48, 0, 0), P(-92, 0, 0), width: 5.0, bays: 10, rail: 0.26)
            for i in 0..<4 {
                let x = -56 - Float(i) * 9.5
                for s: Float in [-1, 1] { k.ball(P(x, 0, 6.4 * s), 4.2, i % 2 == 0 ? .armour : .drive) }
            }
            for s: Float in [-1, 1] {
                k.panel(P(-86, 4.0 * s, 0), P(28, 0, 0), P(0, 14 * s, 0), .radiator, thick: 0.16)
                k.lamp(P(-93, 0, 0), .red, 0.6)
            }
        }
        return k.b.vertices
    }

    /// Visible 3D articulated 6-wheel surface rover (+x forward, +y left, +z up), in metres.
    static func rover() -> [HullVertex] {
        var k = Kit()
        // Chamfered lower carbon skid pan + stepped faceted white/armour warm-box equipment deck
        k.box(P(-0.05, 0, 0.98), P(3.6, 1.85, 0.28), .carbon)
        k.box(P(0.05, 0, 1.38), P(3.9, 2.08, 0.62), .armour)
        k.box(P(0.15, 0, 1.78), P(3.1, 1.66, 0.24), .armour)
        // Sloped aerodynamic forward instrument brow & front bumper
        k.box(P(1.92, 0, 1.24), P(0.75, 1.72, 0.34), .trim)
        k.tube(P(2.22, -0.92, 1.16), P(2.22, 0.92, 1.16), 0.08, sides: 10, .nozzle)
        // Aft sloped MMRTG nuclear power pack (gold core + radiator cooling fins)
        k.tube(P(-1.72, 0, 1.48), P(-2.68, 0, 1.92), 0.30, 0.24, sides: 14, .drive)
        for j in 0..<4 {
            let a = Float(j) * .pi / 2 + .pi / 4
            k.panel(P(-2.50, cos(a) * 0.26, 1.82 + sin(a) * 0.26), P(0.85, 0, -0.34), P(0, cos(a) * 0.34, sin(a) * 0.34), .nozzle, thick: 0.04)
        }
        // Rear tilted solar / radiator science deck
        k.panel(P(-1.95, -0.82, 2.02), P(1.45, 0, 0.14), P(0, 1.64, 0), .radiator, thick: 0.06)
        // Articulated rocker-bogie suspension arms, differential bar, and 6 detailed wheels
        k.tube(P(0.25, -1.08, 1.56), P(0.25, 1.08, 1.56), 0.08, sides: 10, .nozzle)
        for s: Float in [-1, 1] {
            let yArm: Float = 1.26 * s
            // Rocker pivot -> front wheel knuckle & rear bogie pivot
            k.tube(P(0.25, yArm, 1.38), P(1.68, 1.44 * s, 0.88), 0.09, sides: 8, .nozzle)
            k.tube(P(1.68, 1.44 * s, 0.88), P(1.78, 1.52 * s, 0.54), 0.08, sides: 8, .armour)
            k.tube(P(0.25, yArm, 1.38), P(-0.88, yArm, 1.06), 0.09, sides: 8, .nozzle)
            // Bogie arm -> mid wheel & rear wheel
            k.tube(P(-0.88, yArm, 1.06), P(-0.08, 1.48 * s, 0.54), 0.08, sides: 8, .armour)
            k.tube(P(-0.88, yArm, 1.06), P(-1.74, 1.50 * s, 0.54), 0.08, sides: 8, .armour)
            for xWheel: Float in [-1.74, -0.08, 1.78] {
                k.tube(P(xWheel, 1.34 * s, 0.54), P(xWheel, 1.84 * s, 0.54), 0.54, sides: 20, .carbon)
                k.tube(P(xWheel, 1.46 * s, 0.54), P(xWheel, 1.87 * s, 0.54), 0.34, sides: 16, .nozzle)
                k.tube(P(xWheel, 1.58 * s, 0.54), P(xWheel, 1.91 * s, 0.54), 0.16, sides: 12, .armour)
            }
        }
        // Tall articulated MastCam / NavCam stereo mast & pan-tilt optical head
        k.tube(P(1.05, 0.52, 1.86), P(1.05, 0.52, 3.32), 0.09, 0.07, sides: 12, .armour)
        k.tube(P(1.05, 0.52, 2.55), P(1.05, 0.52, 2.65), 0.13, sides: 12, .nozzle)
        k.box(P(1.12, 0.52, 3.44), P(0.48, 0.84, 0.32), .armour)
        k.box(P(1.34, 0.52, 3.44), P(0.08, 0.72, 0.20), .carbon)
        k.lamp(P(1.40, 0.30, 3.44), .green, 0.08)
        k.lamp(P(1.40, 0.74, 3.44), .green, 0.08)
        k.lamp(P(1.40, 0.52, 3.48), .white, 0.07)
        // High-gain parabolic dish antenna + feed horn + UHF whip on aft deck
        k.tube(P(-0.72, -0.56, 1.86), P(-0.72, -0.56, 2.48), 0.06, sides: 10, .nozzle)
        k.tube(P(-0.72, -0.56, 2.48), P(-0.46, -0.56, 2.84), 0.10, 0.62, sides: 20, .armour)
        k.tube(P(-0.62, -0.56, 2.60), P(-0.34, -0.56, 2.98), 0.03, sides: 8, .carbon)
        k.tube(P(-1.35, 0.68, 1.86), P(-1.42, 0.72, 3.25), 0.03, 0.02, sides: 8, .nozzle)
        // Articulated front robotic sampling arm with coring turret
        k.tube(P(1.98, -0.42, 1.28), P(2.58, -0.58, 1.56), 0.06, sides: 8, .nozzle)
        k.tube(P(2.58, -0.58, 1.56), P(2.96, -0.32, 1.18), 0.05, sides: 8, .armour)
        k.box(P(3.04, -0.26, 1.12), P(0.24, 0.28, 0.24), .drive)
        // Twin bright white LED headlights & amber/red aft beacons
        for s: Float in [-1, 1] {
            k.lamp(P(2.30, 0.78 * s, 1.28), .white, 0.18)
            k.lamp(P(-1.92, 0.78 * s, 1.52), .red, 0.12)
        }
        k.lamp(P(-1.42, 0.72, 3.30), .amber, 0.09)
        return k.b.vertices
    }

    /// Deployable 3D surface science beacon pylon (+z up), in metres.
    static func beacon() -> [HullVertex] {
        var k = Kit()
        for j in 0..<3 {
            let a = Float(j) * 2 * .pi / 3
            k.tube(P(0, 0, 1.25), P(cos(a) * 1.15, sin(a) * 1.15, 0.0), 0.08, 0.06, sides: 8, .nozzle)
        }
        k.tube(P(0, 0, 0.85), P(0, 0, 1.95), 0.48, 0.42, sides: 16, .drive)
        for s: Float in [-1, 1] {
            k.panel(P(-0.35, 0.55 * s, 1.55), P(0.7, 0, 0), P(0, 0.85 * s, 0), .radiator, thick: 0.05)
        }
        k.tube(P(0, 0, 1.95), P(0, 0, 3.65), 0.07, 0.04, sides: 8, .armour)
        k.lamp(P(0, 0, 3.78), .green, 0.22)
        k.lamp(P(0, 0, 1.45), .amber, 0.14)
        return k.b.vertices
    }

    /// Ambient civilian solar-system freighter / shuttle (+x forward), in metres.
    static func freighter() -> [HullVertex] {
        var k = Kit()
        k.tube(P(-28, 0, 0), P(18, 0, 0), 2.4, 2.2, sides: 16, .armour)
        k.box(P(21, 0, 0.6), P(8.5, 5.2, 3.6), .trim)
        k.girder(P(-26, 0, 0), P(14, 0, 0), width: 3.4, bays: 8, rail: 0.16)
        for i in 0..<4 {
            let x = -18 + Float(i) * 8.5
            for s: Float in [-1, 1] {
                k.box(P(x, 4.2 * s, 0), P(6.6, 3.2, 3.4), i % 2 == 0 ? .armour : .drive)
            }
        }
        k.tube(P(-33, 0, 0), P(-28, 0, 0), 3.4, 1.8, sides: 18, .nozzle)
        for s: Float in [-1, 1] {
            k.panel(P(-16, 0, 2.8 * s), P(18, 0, 0), P(0, 0, 8.5 * s), .radiator, thick: 0.12)
            k.lamp(P(24, 2.8 * s, 1.2), s > 0 ? .red : .green, 0.35)
        }
        k.lamp(P(-33.4, 0, 0), .white, 0.65)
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
    enum Mesh: Hashable { case station(StationID), modularStation(Int), evaSuit, outpostHab, outpostSolar, outpostRTG, outpostComms, probe, rover, beacon, freighter, wingmanMeridian }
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
