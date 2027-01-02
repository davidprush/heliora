import CoreGraphics
import CoreText
import Foundation
import HelioraCore
import Metal
import simd

/// Mirrors Cockpit in Cockpit.metal.
struct CockpitData {
    var matrix = matrix_identity_float4x4, shadow = matrix_identity_float4x4, sun = SIMD4<Float>.zero, light = SIMD4<Float>(0.10, 0.17, 0.22, 0) * 0.55
    var screens = (SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero)
}
/// The flight deck around the camera.
struct CockpitScene {
    var state: CockpitState, data: CockpitData

    init(_ sim: Simulation, frame: FrameUniforms, pages: [CockpitPage] = CockpitPage.standard, machine: CockpitMachine = CockpitMachine()) {
        state = CockpitState(sim); state.pages = pages
        if pages.contains(.machine) { state.machine = machine }
        let e = CockpitMesh.eye
        data = CockpitData()
        data.matrix = frame.shipMatrix * simd_float4x4(translation: e)
        let sun = state.sun.float
        data.sun = SIMD4(sun, frame.panelsStarboard.w); data.light.w = Float(state.throttle)
        data.shadow = CockpitScene.shadow(sun: sun)
        let s = CockpitMesh.screens.flatMap { [SIMD4($0.middle, 0), SIMD4($0.right, 0), SIMD4($0.up, 0)] }
        data.screens = (s[0], s[1], s[2], s[3], s[4], s[5], s[6], s[7], s[8])
    }
    /// The deck as the Sun sees it: a box two metres to each side.
    static func shadow(sun: SIMD3<Float>) -> simd_float4x4 {
        let z = sun, x = simd_normalize(simd_cross(abs(z.z) < 0.9 ? [0, 0, 1] : [0, 1, 0], z)), y = simd_cross(z, x), k: Float = 1 / 1.9, d: Float = 1 / 6
        return simd_float4x4(rows: [SIMD4(x * k, 0), SIMD4(y * k, 0), SIMD4(z * -d, 0.5), SIMD4(0, 0, 0, 1)])
    }
}

/// Frames, consoles and glass, in metres around the pilot's eye.
enum CockpitMesh {
    typealias P = SIMD3<Float>
    /// The eye in ship metres.
    static let eye = P(21.6, 0, 3.05)
    enum Stuff: Float { case console = 0, frame, metal, lamp, cloth, handle }
    struct Screen { var middle, right, up: P }

    /// How far the near edge of the dash stands up, so that the screens clear the controls at the foot of the window. Its far edge stays under the sill.
    private static let raise: Float = 0.10
    /// The front of the dash in three wings: where each starts, which way it runs, and how long it is.
    private static let wings: [(start: P, along: P, length: Float)] = {
        let a: Float = 0.40, w: Float = 0.42, m: Float = 0.178
        return [(P(0.80, m, raise), P(-sin(a), cos(a), 0), w), (P(0.80, -m, raise), P(0, 1, 0), 2 * m), (P(0.80 - sin(a) * w, -m - cos(a) * w, raise), P(sin(a), cos(a), 0), w)]
    }()
    /// Slope of the instrument face: it leans away from the pilot at the top.
    private static let lean = simd_normalize(P(0.16, 0, 1))

    /// Port, middle and starboard screens.
    static let screens: [Screen] = wings.map { w in
        let out = simd_cross(w.along, P(0, 0, 1)), up = simd_normalize(out * 0.16 + P(0, 0, 1)), face = simd_normalize(simd_cross(-w.along, up)), wide: Float = w.length == 0.42 ? 0.118 : 0.140
        // Out points away from the pilot, so the face looks back at the eye.
        let base = w.start + w.along * (w.length * (w.length == 0.42 ? (w.start.y > 0 ? 0.335 : 0.665) : 0.5)) + P(0, 0, -0.325) + out * -0.055
        return Screen(middle: base + face * 0.012, right: -w.along * wide, up: up * (wide * 0.75))
    }

    /// Corners of the canopy: front sill, front top, side sill, side top and the rear pair, on the port side.
    static let corners = (sill: P(1.30, 0.60, -0.17), brow: P(0.66, 0.50, 0.66), side: P(0.06, 1.02, -0.22), top: P(-0.08, 0.74, 0.74), rearSill: P(-1.1, 1.05, -0.15), rearTop: P(-1.1, 0.74, 0.76))

    private struct Build {
        var out: [HullVertex] = []
        mutating func triangle(_ a: P, _ b: P, _ c: P, _ m: Stuff, _ o: Float = 1) {
            let n = simd_cross(b - a, c - a), l = simd_length(n)
            guard l > 1e-9 else { return }
            for p in [a, b, c] { out.append(HullVertex(p, n / l, material: m.rawValue, occlusion: o)) }
        }
        mutating func solid(_ lower: [P], _ upper: [P], _ m: Stuff, _ o: Float = 1) {
            let mid = (lower + upper).reduce(P.zero, +) / Float(lower.count * 2)
            func face(_ q: [P]) {
                let n = simd_cross(q[1] - q[0], q[2] - q[0]), at = q.reduce(P.zero, +) / Float(q.count), r = simd_dot(n, at - mid) >= 0 ? q : Array(q.reversed())
                for i in 1..<(r.count - 1) { triangle(r[0], r[i], r[i + 1], m, o) }
            }
            face(lower); face(upper)
            for i in lower.indices { let j = (i + 1) % lower.count; face([lower[i], lower[j], upper[j], upper[i]]) }
        }
        /// A box around a middle with three half axes.
        mutating func box(_ c: P, _ x: P, _ y: P, _ z: P, _ m: Stuff, _ o: Float = 1) { solid([c - x - y - z, c + x - y - z, c + x + y - z, c - x + y - z], [c - x - y + z, c + x - y + z, c + x + y + z, c - x + y + z], m, o) }
        /// A round beam between two points with smooth sides.
        mutating func beam(_ a: P, _ b: P, _ r: Float, _ m: Stuff, sides: Int = 10, flat: Float = 1) {
            let d = simd_normalize(b - a), u = simd_normalize(simd_cross(d, abs(d.z) < 0.9 ? P(0, 0, 1) : P(1, 0, 0))), v = simd_cross(d, u)
            func ray(_ k: Int) -> P { let t = 2 * Float.pi * Float(k) / Float(sides); return u * cos(t) + v * sin(t) * flat }
            for k in 0..<sides {
                let p = ray(k), q = ray(k + 1)
                for (c, n) in [(a + p * r, p), (b + p * r, p), (b + q * r, q), (a + p * r, p), (b + q * r, q), (a + q * r, q)] { out.append(HullVertex(c, simd_normalize(n), material: m.rawValue, occlusion: 1)) }
                triangle(a, a + q * r, a + p * r, m); triangle(b, b + p * r, b + q * r, m)
            }
        }
    }

    static func build() -> [HullVertex] {
        var b = Build()
        let z = P(0, 0, 1), flip = P(1, -1, 1)
        // Dash wings with a hood of cloth over the screens.
        for (i, w) in wings.enumerated() {
            let y = w.along * w.length, out = simd_cross(w.along, z), a = w.start - w.along * 0.004, e = w.start + y + w.along * 0.004
            // Where two wings meet, their far edges run on to the middle line of the joint, so no gap opens between them.
            let joint: Float = tan(0.2)
            func reach(_ p: P, _ far: Float) -> P { let isStart = simd_distance(p, a) < simd_distance(p, e); return p + out * far + w.along * (isStart ? (i < 2 ? -far * joint : 0) : (i > 0 ? far * joint : 0)) }
            func section(_ p: P) -> [P] { [p + z * -0.215, reach(p, 0.45) + z * (-0.215 - raise), reach(p, 0.45) + z * -0.95, p + out * -0.02 + z * -0.95, p + out * -0.085 + z * -0.52] }
            b.solid(section(a), section(e), .console, 0.75)
            func hood(_ p: P) -> [P] { [p + out * -0.075 + z * -0.196, p + out * -0.070 + z * -0.214, reach(p, 0.52) + z * (-0.214 - raise), reach(p, 0.52) + z * (-0.176 - raise)] }
            b.solid(hood(a), hood(e), .cloth)
            // A frame around the screen, keys under it and lamps beside it.
            let s = screens[i], r = simd_normalize(s.right), u = simd_normalize(s.up), n = simd_normalize(simd_cross(r, u)), wide = simd_length(s.right), high = simd_length(s.up), back = s.middle - n * 0.008
            for k: Float in [-1, 1] {
                b.box(back + r * k * (wide + 0.007), r * 0.007, u * (high + 0.014), n * 0.013, .frame); b.box(back + u * k * (high + 0.007), r * wide, u * 0.007, n * 0.013, .frame)
            }
            b.box(back - n * 0.006, r * wide, u * high, n * 0.003, .console, 0.4)
            for k in 0..<7 { let at = back - u * (high + 0.024) + r * (Float(k - 3) * wide * 0.27); b.box(at, r * 0.013, u * 0.008, n * 0.006, .metal); if k % 2 == 0 { b.box(at + n * 0.0065, r * 0.007, u * 0.0016, n * 0.0006, .lamp) } }
        }
        // Canopy frame.
        let c = corners
        func strut(_ p: P, _ q: P, _ r: Float) { b.beam(p, q, r, .frame, flat: 0.72); b.beam(p * flip, q * flip, r, .frame, flat: 0.72) }
        strut(c.sill, c.brow, 0.026); strut(c.brow, c.top, 0.026); strut(c.side, c.top, 0.034); strut(c.sill, c.side, 0.030); strut(c.side, c.rearSill, 0.034); strut(c.top, c.rearTop, 0.034); strut(c.rearSill, c.rearTop, 0.045)
        for (p, r) in [(c.brow, Float(0.026)), (c.top, 0.040), (c.rearTop, 0.045), (c.sill, 0.03)] { b.beam(p, p * flip, r, .frame) }
        // Bolted plates where the frames meet.
        for p in [c.sill, c.brow, c.side, c.top] { for s in [P(1, 1, 1), flip] { let at = p * s; b.box(at, P(0.034, 0, 0), P(0, 0.034, 0), P(0, 0, 0.030), .metal, 0.9) } }
        // Walls under the glass, side consoles and the floor.
        for s: Float in [1, -1] {
            func m(_ p: P) -> P { P(p.x, p.y * s, p.z) }
            b.solid([c.sill, c.side, c.rearSill, P(-1.1, 1.05, -1.1), P(1.30, 0.62, -1.1)].map(m), [c.sill, c.side, c.rearSill, P(-1.1, 1.05, -1.1), P(1.30, 0.62, -1.1)].map { m($0 + P(0, 0.05, 0)) }, .console, 0.6)
            b.solid([P(0.52, 0.52, -0.50), P(-0.9, 0.52, -0.50), P(-0.9, 1.0, -0.42), P(0.30, 0.98, -0.42)].map(m), [P(0.52, 0.52, -1.0), P(-0.9, 0.52, -1.0), P(-0.9, 1.0, -1.0), P(0.30, 0.98, -1.0)].map(m), .console, 0.7)
            for i in 0..<5 { for j in 0..<4 {
                let at = m(P(0.24 - Float(i) * 0.075, 0.66 + Float(j) * 0.062, -0.478 + Float(j) * 0.0104))
                b.box(at, P(0.016, 0, 0), P(0, 0.011, 0), P(0, 0, 0.010), (i + 2 * j) % 5 == 0 ? .handle : .metal); if (i * 3 + j) % 4 == 0 { b.box(at + P(0.028, 0, 0), P(0.004, 0, 0), P(0, 0.004, 0), P(0, 0, 0.010), .lamp) }
            } }
        }
        b.box(P(0, 0, -1.12), P(1.4, 0, 0), P(0, 1.1, 0), P(0, 0, 0.02), .console, 0.35)
        // Thrust lever to port and side stick to starboard.
        b.box(P(0.36, 0.575, -0.49), P(0.10, 0, 0), P(0, 0.035, 0), P(0, 0, 0.012), .metal); b.beam(P(0.36, 0.575, -0.48), P(0.40, 0.575, -0.36), 0.012, .metal); b.beam(P(0.40, 0.535, -0.355), P(0.40, 0.615, -0.355), 0.021, .handle, sides: 14)
        b.beam(P(0.34, -0.60, -0.50), P(0.34, -0.60, -0.46), 0.038, .cloth, sides: 16); b.beam(P(0.34, -0.60, -0.46), P(0.36, -0.60, -0.33), 0.019, .console, sides: 14); b.box(P(0.367, -0.60, -0.325), P(0.017, 0, 0.004), P(0, 0.020, 0), P(-0.003, 0, 0.014), .console); b.box(P(0.352, -0.60, -0.309), P(0.004, 0, 0), P(0, 0.004, 0), P(0, 0, 0.004), .handle)
        return b.out
    }

    static func glass() -> [HullVertex] {
        var b = Build()
        let c = corners, flip = P(1, -1, 1)
        func pane(_ q: [P]) { b.triangle(q[0], q[1], q[2], .frame); b.triangle(q[0], q[2], q[3], .frame) }
        pane([c.sill, c.brow, c.brow * flip, c.sill * flip]); pane([c.brow, c.top, c.top * flip, c.brow * flip]); pane([c.top, c.rearTop, c.rearTop * flip, c.top * flip])
        for s in [P(1, 1, 1), flip] { pane([c.sill, c.side, c.top, c.brow].map { $0 * s }); pane([c.side, c.rearSill, c.rearTop, c.top].map { $0 * s }) }
        return b.out
    }
}

/// Keeps the three screens between the side panels and above the controls of the Flight Deck.
public enum CockpitFit {
    /// Points that the panels take on each side and at the foot of the view.
    public static let side = 274.0, foot = 149.0
    /// The corners of the glass from the pilot's seat, in units of the distance ahead: right and down.
    static let corners: [SIMD2<Double>] = CockpitMesh.screens.flatMap { s in [(-1, 1), (1, 1), (1, -1), (-1, -1)].map { (i: Float, j: Float) in
        let p = Vec3(s.middle + s.right * i + s.up * j), a = CameraRig.flight(.cockpit).pitch, ahead = p.x * cos(a) - p.z * sin(a)
        return SIMD2(-p.y / ahead, -(p.x * sin(a) + p.z * cos(a)) / ahead)
    } }
    /// The screen under a place in the view, from the top left in shares of its size: port, middle or starboard. It follows the pilot's gaze.
    public static func screen(at p: SIMD2<Double>, aspect: Double, rig: CameraRig) -> Int? {
        let k = tan(rig.fieldOfView.radians / 2), look = simd_quatd(angle: rig.yaw, axis: [0, 0, 1]) * simd_quatd(angle: rig.pitch, axis: [0, 1, 0])
        let forward = look.act([1, 0, 0]), port = Vec3(0, 0, 1).cross(forward).normalizedOrZero, up = forward.cross(port), d = forward + port * ((1 - p.x * 2) * k * aspect) + up * ((1 - p.y * 2) * k)
        return CockpitMesh.screens.firstIndex { s in
            let m = Vec3(s.middle), r = Vec3(s.right), u = Vec3(s.up), n = r.cross(u).normalizedOrZero, t = m.dot(n) / d.dot(n); guard t.isFinite, t > 0 else { return false }
            let q = d * t - m; return abs(q.dot(r) / r.dot(r)) <= 1.06 && abs(q.dot(u) / u.dot(u)) <= 1.06
        }
    }
    /// Where the corners of the glass are drawn, in points from the top left.
    static func place(width: Double, height: Double, fieldOfView: Double) -> [SIMD2<Double>] { let k = height / 2 / tan(fieldOfView.radians / 2); return corners.map { SIMD2(width / 2 + $0.x * k, height / 2 + $0.y * k) } }
    /// The angle of view, opened as far as a small window needs.
    public static func fieldOfView(_ angle: Double, width: Double, height: Double) -> Double {
        let base = tan(CameraRig.flight(.cockpit).fieldOfView.radians / 2), wide = corners.map { abs($0.x) }.max()!, low = corners[4..<8].map(\.y).max()!
        let across = wide * height / 2 / max(width / 2 - side - 4, 40), down = low * height / 2 / max(height / 2 - foot - 4, 40)
        return min(2 * atan(tan(angle.radians / 2) * max(1, across / base, down / base)).degrees, 110)
    }
}

/// Mirrors Stroke and Ball in Cockpit.metal.
struct StrokeData { var box: SIMD4<Float>, color: SIMD4<Float>, style: SIMD4<Float> }
struct BallData { var up = SIMD4<Float>.zero, north = SIMD4<Float>.zero, east = SIMD4<Float>.zero, marks = (SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero) }

/// Lines, boxes and letters of the three screens, in points of the whole strip.
struct ScreenPainter {
    static let width: Float = 768, height: Float = 576
    static let letters = Array(" !\"#$%&'()*+,-./0123456789:;<=>?@ABCDEFGHIJKLMNOPQRSTUVWXYZ[\\]^_abcdefghijklmnopqrstuvwxyz{|}~°Δ·∞−→²")
    private static let index = Dictionary(uniqueKeysWithValues: letters.enumerated().map { ($1, $0) })
    static let columns = 16, rows = 8
    var strokes: [StrokeData] = []
    private var left: Float = 0
    static let cyan = SIMD3<Float>(0.45, 0.88, 1.0), white = SIMD3<Float>(0.88, 0.94, 1.0), dim = SIMD3<Float>(0.36, 0.50, 0.62), label = SIMD3<Float>(0.52, 0.68, 0.80), amber = SIMD3<Float>(1.0, 0.70, 0.26), green = SIMD3<Float>(0.45, 1.0, 0.52), red = SIMD3<Float>(1.0, 0.34, 0.26), pink = SIMD3<Float>(1.0, 0.50, 1.0)

    mutating func line(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD3<Float>, _ w: Float = 2, _ k: Float = 1) { strokes.append(StrokeData(box: SIMD4(a.x + left, a.y, b.x + left, b.y), color: SIMD4(c, k), style: SIMD4(0, w, 0, 0))) }
    mutating func fill(_ x: Float, _ y: Float, _ w: Float, _ h: Float, _ c: SIMD3<Float>, _ k: Float = 1) { strokes.append(StrokeData(box: SIMD4(x + left, y, x + w + left, y + h), color: SIMD4(c, k), style: SIMD4(1, 0, 0, 0))) }
    mutating func frame(_ x: Float, _ y: Float, _ w: Float, _ h: Float, _ c: SIMD3<Float>, _ k: Float = 1) { for (a, b) in [(SIMD2(x, y), SIMD2(x + w, y)), (SIMD2(x + w, y), SIMD2(x + w, y + h)), (SIMD2(x + w, y + h), SIMD2(x, y + h)), (SIMD2(x, y + h), SIMD2(x, y))] { line(a, b, c, 1.5, k) } }
    mutating func ring(_ m: SIMD2<Float>, _ r: Float, _ c: SIMD3<Float>, _ w: Float = 2, from: Float = 0, to: Float = 0, isFull: Bool = false, _ k: Float = 1) { strokes.append(StrokeData(box: SIMD4(m.x + left, m.y, w, isFull ? 1 : 0), color: SIMD4(c, k), style: SIMD4(2, r, from, to))) }
    /// Letters of one width. Size is their height; the anchor is the left, the middle (0.5) or the right (1) end.
    mutating func text(_ s: String, _ x: Float, _ y: Float, _ size: Float, _ c: SIMD3<Float>, anchor: Float = 0, _ k: Float = 1) {
        let step = size * 0.602, start = x + left - step * Float(s.count) * anchor
        for (i, ch) in s.enumerated() {
            guard ch != " ", let n = ScreenPainter.index[ch] ?? ScreenPainter.index["?"] else { continue }
            let u = Float(n % ScreenPainter.columns) / Float(ScreenPainter.columns), v = Float(n / ScreenPainter.columns) / Float(ScreenPainter.rows), at = start + step * Float(i)
            // A cell is 0.7 wide and 1.25 high for letters of height 1.
            strokes.append(StrokeData(box: SIMD4(at - size * 0.049, y - size * 0.125, at + size * 0.651, y + size * 1.125), color: SIMD4(c, k), style: SIMD4(3, u, 1 / Float(ScreenPainter.columns), v)))
        }
    }
    private mutating func header(_ title: String, _ right: String) {
        fill(0, 0, ScreenPainter.width, ScreenPainter.height, SIMD3(0.004, 0.010, 0.016)); fill(0, 0, ScreenPainter.width, 46, SIMD3(0.03, 0.09, 0.13))
        text(title, 22, 9, 29, ScreenPainter.cyan); text(right, ScreenPainter.width - 22, 9, 29, ScreenPainter.white, anchor: 1); line([0, 46], [ScreenPainter.width, 46], ScreenPainter.cyan, 1.5, 0.6)
    }
    private mutating func row(_ name: String, _ value: String, _ x: Float, _ y: Float, _ w: Float, _ c: SIMD3<Float> = ScreenPainter.white) { text(name, x, y + 4, 23, ScreenPainter.label); text(value, x + w, y, 29, c, anchor: 1) }

    static func paint(_ s: CockpitState) -> (strokes: [StrokeData], ball: BallData) {
        var p = ScreenPainter()
        for (i, page) in s.pages.prefix(3).enumerated() {
            p.left = width * Float(i)
            switch page { case .attitude: p.attitude(s); case .orbit: p.orbit(s); case .propulsion: p.drive(s); case .thermal: p.thermal(s); case .machine: p.machine(s) }
            // One dot for each page in the title bar.
            for (k, q) in CockpitPage.allCases.enumerated() { p.ring([350 + Float(k) * 17, 23], q == page ? 5 : 3.2, q == page ? cyan : dim, 1, isFull: true) }
        }
        var b = BallData()
        b.up = SIMD4(s.up.float, 0); b.north = SIMD4(s.north.float, 0); b.east = SIMD4(s.east.float, 0)
        b.marks = (SIMD4(s.prograde.float, 1), SIMD4((s.prograde * -1).float, 1), SIMD4(s.target.float, 1), SIMD4(s.sun.float, 1))
        return (p.strokes, b)
    }

    private mutating func attitude(_ s: CockpitState) {
        let m = SIMD2<Float>(384, 306), r: Float = 206
        header("ATTITUDE", Catalog.body(s.reference).name.uppercased())
        strokes.append(StrokeData(box: SIMD4(m.x + left, m.y, 0, 0), color: SIMD4(1, 1, 1, 1), style: SIMD4(4, r, 0, 0)))
        ring(m, r + 6, ScreenPainter.dim, 2)
        for k in 0..<36 { let a = Float(k) * .pi / 18, long: Float = k % 3 == 0 ? 16 : 8; line(m + SIMD2(cos(a), sin(a)) * (r + 9), m + SIMD2(cos(a), sin(a)) * (r + 9 + long), ScreenPainter.dim, 2) }
        // The ship itself, fixed in the middle, and the roll pointer.
        for k: Float in [-1, 1] { line(m + [k * 74, 0], m + [k * 28, 0], ScreenPainter.amber, 5); line(m + [k * 28, 0], m + [k * 14, 13], ScreenPainter.amber, 5) }
        ring(m, 4, ScreenPainter.amber, 2, isFull: true)
        let a = Float(-90 - s.roll) * .pi / 180, d = SIMD2(cos(a), sin(a)), n = SIMD2(-d.y, d.x)
        line(m + d * (r + 8), m + d * (r + 27) + n * 9, ScreenPainter.amber, 3); line(m + d * (r + 8), m + d * (r + 27) - n * 9, ScreenPainter.amber, 3)
        func corner(_ t: String, _ v: String, _ x: Float, _ y: Float, _ anchor: Float) { text(t, x, y, 23, ScreenPainter.label, anchor: anchor); text(v, x, y + 27, 34, ScreenPainter.white, anchor: anchor) }
        corner("HEADING", String(format: "%03.0f°", s.heading.rounded() == 360 ? 0 : s.heading), 20, 66, 0); corner("PITCH", String(format: "%+.0f°", s.pitch), 748, 66, 1)
        corner("ROLL", String(format: "%+.0f°", s.roll), 20, 500, 0); corner("RATE", String(format: "%.1f°/s", s.rates.length), 748, 500, 1)
        for (i, (t, c)) in [("PRO", ScreenPainter.green), ("RET", ScreenPainter.red), ("TGT", ScreenPainter.pink), ("SUN", ScreenPainter.amber)].enumerated() { let y = Float(238 + i * 34); ring([30, y + 9], 7, c, 2.5); text(t, 46, y - 2, 23, c) }
    }

    private mutating func orbit(_ s: CockpitState) {
        header(s.isLow ? "APPROACH" : "ORBIT", "TGT " + Catalog.body(s.goal).name.uppercased())
        let path = s.path(), far = path.map { simd_length($0) }.max() ?? 1, box = SIMD2<Float>(232, 292)
        var lo = SIMD2(-s.bodyRadius, -s.bodyRadius), hi = SIMD2(s.bodyRadius, s.bodyRadius)
        for q in path where simd_length(q) <= max(far, s.bodyRadius) { lo = simd_min(lo, q); hi = simd_max(hi, q) }
        let scale = 190 / max((hi - lo).max() / 2, 1), mid = (lo + hi) / 2
        func at(_ q: SIMD2<Double>) -> SIMD2<Float> { box + SIMD2(Float((q.x - mid.x) * scale), Float(-(q.y - mid.y) * scale)) }
        let r = Float(s.bodyRadius * scale)
        ring(at(.zero), max(r, 4), SIMD3(0.06, 0.20, 0.30), 0, isFull: true); ring(at(.zero), max(r, 4), ScreenPainter.cyan, 2, 0.7)
        for i in 1..<path.count { line(at(path[i - 1]), at(path[i]), ScreenPainter.green, 2.4, 0.9) }
        let low = path[path.count / 2]
        ring(at(low), 6, ScreenPainter.amber, 2.5); text("PE", at(low).x + 17, at(low).y - 9, 18, ScreenPainter.amber)
        if s.eccentricity < 1, s.apoapsis - s.periapsis > s.bodyRadius * 0.02 { ring(at(path[0]), 6, ScreenPainter.cyan, 2.5); text("AP", at(path[0]).x + 17, at(path[0]).y - 9, 18, ScreenPainter.cyan) }
        let here = at(s.place)
        ring(here, 7, ScreenPainter.white, 2, isFull: true); ring(here, 13, ScreenPainter.white, 2)
        let x: Float = 462, w: Float = 286
        var rows: [(String, String, SIMD3<Float>)] = s.isLow ? [("HEIGHT", Readout.distance(s.clearance), s.clearance < 1 ? ScreenPainter.amber : ScreenPainter.white), ("V/S", String(format: "%+.0f m/s", s.verticalSpeed), ScreenPainter.white), ("GROUND", Readout.speed(s.groundSpeed / 1000), ScreenPainter.white), ("MACH", String(format: "%.1f", s.mach), ScreenPainter.white)]
            : [("ALT", Readout.distance(s.altitude), ScreenPainter.white), ("SPEED", Readout.speed(s.speed), ScreenPainter.white), ("AP", Readout.distance(s.apoapsis), ScreenPainter.cyan), ("PE", Readout.distance(s.periapsis), s.periapsis < 0 ? ScreenPainter.red : ScreenPainter.amber)]
        rows += [("ECC", String(format: "%.4f", s.eccentricity), ScreenPainter.white), ("INC", String(format: "%.1f°", s.inclination), ScreenPainter.white), ("PERIOD", Readout.duration(s.period), ScreenPainter.white), ("RANGE", Readout.distance(s.range), ScreenPainter.pink)]
        for (i, v) in rows.enumerated() { let y = Float(70 + i * 60); row(v.0, v.1, x, y, w, v.2); line([x, y + 42], [x + w, y + 42], ScreenPainter.dim, 1, 0.35) }
    }

    private mutating func gauge(_ name: String, _ share: Double, _ value: String, _ x: Float, _ c: SIMD3<Float>, mark: Double? = nil) {
        let top: Float = 96, high: Float = 290, f = Float(share.clamped(0, 1))
        text(name, x + 34, 64, 23, ScreenPainter.label, anchor: 0.5); frame(x, top, 68, high, ScreenPainter.dim, 0.7); fill(x + 5, top + 5 + (high - 10) * (1 - f), 58, (high - 10) * f, c, 0.85)
        for k in 1..<10 { line([x + 68, top + high * Float(k) / 10], [x + (k == 5 ? 84 : 77), top + high * Float(k) / 10], ScreenPainter.dim, 1.5) }
        if let mark { let y = top + 5 + (high - 10) * Float(1 - mark); line([x - 6, y], [x + 74, y], ScreenPainter.red, 3) }
        text(value, x + 34, 396, 29, c, anchor: 0.5)
    }

    /// Air and heat on the way down, or the weather outside once the ship stands.
    private mutating func thermal(_ s: CockpitState) {
        let e = s.entry, body = Catalog.body(s.reference)
        header("THERMAL-ATMO", s.station != nil ? "LANDED" : e.regime.title.uppercased())
        func tint(_ x: Double) -> SIMD3<Float> { x > 1 ? ScreenPainter.red : x > 0.7 ? ScreenPainter.amber : ScreenPainter.cyan }
        let q = e.pressure / Aerodynamics.pressureLimit, h = e.heating / Aerodynamics.heatLimit
        // The red marks are the limits of the hull and of the heat shield.
        gauge("Q kPa", q / 1.25, String(format: e.pressure < 10 ? "%.1f" : "%.0f", e.pressure), 40, tint(q), mark: 0.8); gauge("MW/m²", h / 1.25, String(format: "%.2f", e.heating), 158, tint(h), mark: 0.8)
        gauge("SKIN K", e.wall / 3000, String(format: "%.0f", e.wall), 276, tint(e.wall / 2600)); gauge("BRAKE g", e.braking / 6, String(format: "%.1f", e.braking), 394, tint(e.braking / 5))
        let x: Float = 506, w: Float = 242
        var rows: [(String, String)]
        if let g = s.station {
            rows = [("GRAV", String(format: "%.2f m/s²", g.gravity)), ("GROUND", String(format: "%.0f K", g.temperature)), ("AIR", g.pressure <= 0 ? "−" : g.pressure < 0.01 ? String(format: "%.2f mbar", g.pressure * 1000) : String(format: "%.2f bar", g.pressure)), ("SUN EL", String(format: "%+.1f°", g.sun)), ("SUN", String(format: "%.0f%%", s.sunlight * 100)), ("SHIP", String(format: "%.0f K", s.temperature))]
        } else {
            rows = [("MACH", e.mach > 0.01 ? String(format: "%.1f", e.mach) : "−"), ("ALT", s.isLow ? Readout.distance(s.clearance) : Readout.distance(s.altitude)), ("CONE", e.mach > 1 ? String(format: "%.1f°", e.cone) : "−"), ("GAS", e.gas > 0 ? String(format: "%.0f K", e.gas) : "−"), ("V/S", String(format: "%+.0f m/s", s.verticalSpeed)), ("SHIP", String(format: "%.0f K", s.temperature))]
        }
        for (i, v) in rows.enumerated() { let y = Float(72 + i * 56); row(v.0, v.1, x, y, w); line([x, y + 40], [x + w, y + 40], ScreenPainter.dim, 1, 0.35) }
        fill(20, 446, 728, 108, SIMD3(0.02, 0.07, 0.10))
        let worst = max(q, h), word = s.station != nil ? "SURFACE" : worst > 1 ? "OVER LIMIT" : worst > 0.7 ? "HIGH LOAD" : e.regime == .none ? "NO AIR" : "NOMINAL"
        text("HEAT SHIELD", 40, 458, 24, ScreenPainter.label); text(word, 40, 494, 44, worst > 0.7 ? tint(worst) : ScreenPainter.green)
        text("WORLD", 728, 458, 24, ScreenPainter.label, anchor: 1); text(body.name.uppercased(), 728, 494, 44, ScreenPainter.white, anchor: 1)
    }

    /// What Metal and MLX are doing.
    private mutating func machine(_ s: CockpitState) {
        let m = s.machine
        header("MLX TELEMETRY", m.engine.uppercased())
        func size(_ b: Int) -> String { b >= 1 << 30 ? String(format: "%.2f GB", Double(b) / 1_073_741_824) : String(format: "%.0f MB", Double(b) / 1_048_576) }
        func some(_ v: Double, _ f: String) -> String { v > 0 ? String(format: f, v) : "−" }
        let left_ = [("PICTURES", some(m.framesPerSecond, "%.0f FPS")), ("GPU FRAME", some(m.frame, "%.1f ms")), ("MLX STEP", some(m.step, "%.2f ms")), ("SOLVER", some(m.solver, "%.1f ms"))]
        let right = [("PARTICLES", m.particles.formatted()), ("BODIES", "\(m.bodies)"), ("METAL", size(m.metal)), ("MLX", size(m.mlx))]
        for (i, v) in left_.enumerated() { let y = Float(68 + i * 54); row(v.0, v.1, 24, y, 346); line([24, y + 40], [370, y + 40], ScreenPainter.dim, 1, 0.35) }
        for (i, v) in right.enumerated() { let y = Float(68 + i * 54); row(v.0, v.1, 398, y, 346); line([398, y + 40], [744, y + 40], ScreenPainter.dim, 1, 0.35) }
        // GPU time of the last frames under the 16.7 ms of a picture.
        let x: Float = 24, y: Float = 318, w: Float = 720, h: Float = 200, most: Float = 20
        fill(x, y, w, h, SIMD3(0.012, 0.036, 0.052)); frame(x, y, w, h, ScreenPainter.dim, 0.6)
        let limit = y + h * (1 - 16.7 / most); line([x, limit], [x + w, limit], ScreenPainter.amber, 2, 0.8); text("16.7 ms", x + w - 8, limit + 5, 19, ScreenPainter.amber, anchor: 1)
        let n = max(m.history.count, 1), wide = w / Float(max(n, 48))
        for (i, v) in m.history.enumerated() { let k = h * min(v / most, 1); fill(x + Float(i) * wide + 1.5, y + h - k, max(wide - 3, 1), k, v > 16.7 ? ScreenPainter.red : ScreenPainter.cyan, 0.80) }
        text("GPU TIME OF EACH READING", x, y + h + 12, 19, ScreenPainter.label)
        if m.trips > 0 { text("\(m.trips.formatted()) TRIPS A SEARCH", x + w, y + h + 12, 19, ScreenPainter.label, anchor: 1) }
    }

    private mutating func drive(_ s: CockpitState) {
        header("PROPULSION", s.throttle > 0.005 ? "DRIVE ON" : "DRIVE READY")
        func bar(_ name: String, _ share: Double, _ value: String, _ x: Float, _ c: SIMD3<Float>) { gauge(name, share, value, x, c) }
        let hot = s.heatLoad > 0.9 ? ScreenPainter.red : s.heatLoad > 0.7 ? ScreenPainter.amber : ScreenPainter.green
        bar("THRUST", s.throttle, String(format: "%.0f%%", s.throttle * 100), 40, ScreenPainter.cyan); bar("FUEL", s.propellant, String(format: "%.0f%%", s.propellant * 100), 158, ScreenPainter.green)
        bar("HEAT", s.heatLoad, String(format: "%.0f%%", s.heatLoad * 100), 276, hot); bar("TEMP", s.temperature / max(s.temperatureLimit, 1), String(format: "%.0f K", s.temperature), 394, hot)
        let x: Float = 506, w: Float = 242
        for (i, v) in [("FORCE", String(format: "%.2f MN", s.thrust / 1e6)), ("ACCEL", String(format: "%.2f g", s.acceleration / 9.806_65)), ("SUN", String(format: "%.0f%%", s.sunlight * 100)), ("MACH", s.mach > 0.01 ? String(format: "%.1f", s.mach) : "−"), ("Q", s.pressure > 0.001 ? String(format: "%.1f kPa", s.pressure) : "−"), ("FLUX", s.heating > 0.001 ? String(format: "%.2f MW", s.heating) : "−")].enumerated() { let y = Float(72 + i * 56); row(v.0, v.1, x, y, w); line([x, y + 40], [x + w, y + 40], ScreenPainter.dim, 1, 0.35) }
        fill(20, 446, 728, 108, SIMD3(0.02, 0.07, 0.10)); text("Δv LEFT", 40, 458, 24, ScreenPainter.label); text(Readout.speed(s.deltaV), 40, 494, 44, ScreenPainter.cyan)
        text("RADIATORS", 728, 458, 24, ScreenPainter.label, anchor: 1); text(s.heatLoad > 0.9 ? "HOT" : s.heatLoad > 0.7 ? "WARM" : "NOMINAL", 728, 494, 44, hot, anchor: 1)
    }

    /// All letters as one picture, sixteen in a row.
    static func atlas(device: MTLDevice) throws -> MTLTexture {
        let size = 64.0, cell = (w: Int(size * 0.70), h: Int(size * 1.25)), w = cell.w * columns, h = cell.h * rows
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { throw RendererError.texture("letters") }
        c.setFillColor(gray: 0, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        let font = CTFontCreateWithName("Menlo-Bold" as CFString, size, nil)
        for (i, ch) in letters.enumerated() {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: String(ch), attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1)]))
            c.textPosition = CGPoint(x: Double(i % columns * cell.w) + size * 0.049, y: Double(h - (i / columns + 1) * cell.h) + size * 0.36)
            CTLineDraw(line, c)
        }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: w, height: h, mipmapped: false)
        d.usage = .shaderRead
        guard let t = device.makeTexture(descriptor: d), let data = c.data else { throw RendererError.texture("letters") }
        t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: data, bytesPerRow: w)
        return t
    }
}

/// Draws the flight deck and its live screens.
final class CockpitRenderer {
    private let mesh, glass: MTLBuffer, count: Int, panes: Int
    private let letters: MTLTexture, shadowMap: MTLTexture, painter, shadowState: MTLRenderPipelineState
    let screens: MTLTexture
    private var shaded: simd_float4x4?, painted: CockpitState?

    init(device: MTLDevice, library: MTLLibrary, registry: PipelineRegistry) throws {
        let m = CockpitMesh.build(), g = CockpitMesh.glass()
        guard let a = device.makeBuffer(bytes: m, length: m.count * MemoryLayout<HullVertex>.stride), let b = device.makeBuffer(bytes: g, length: g.count * MemoryLayout<HullVertex>.stride) else { throw RendererError.render("no buffer memory") }
        mesh = a; glass = b; count = m.count; panes = g.count; letters = try ScreenPainter.atlas(device: device)
        let s = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: Int(ScreenPainter.width) * 3, height: Int(ScreenPainter.height), mipmapped: true)
        s.usage = [.renderTarget, .shaderRead]; s.storageMode = .private; s.mipmapLevelCount = 4
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: 2048, height: 2048, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]; d.storageMode = .private
        guard let t = device.makeTexture(descriptor: s), let q = device.makeTexture(descriptor: d) else { throw RendererError.texture("cockpit") }
        screens = t; shadowMap = q
        let p = MTLRenderPipelineDescriptor()
        p.vertexFunction = library.makeFunction(name: "strokeVertex"); p.fragmentFunction = library.makeFunction(name: "strokeFragment")
        let c = p.colorAttachments[0]!
        c.pixelFormat = .rgba16Float; c.isBlendingEnabled = true; c.sourceRGBBlendFactor = .one; c.sourceAlphaBlendFactor = .one; c.destinationRGBBlendFactor = .oneMinusSourceAlpha; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        painter = try registry.makeRenderPipeline(descriptor: p)
        let z = MTLRenderPipelineDescriptor()
        z.vertexFunction = library.makeFunction(name: "cabinShadowVertex"); z.depthAttachmentPixelFormat = .depth32Float
        shadowState = try registry.makeRenderPipeline(descriptor: z)
    }

    /// Paints the screens and the deck's shadow map when they have changed.
    func prepare(_ s: inout CockpitScene, shadowDepth: MTLDepthStencilState, clock: PassClock?, commands: MTLCommandBuffer, store: ([StrokeData]) -> (MTLBuffer, Int)?) {
        if painted != s.state {
            painted = s.state
            var (list, ball) = ScreenPainter.paint(s.state), size = SIMD4<Float>(ScreenPainter.width * 3, ScreenPainter.height, 0, 0)
            let d = MTLRenderPassDescriptor()
            d.colorAttachments[0].texture = screens; d.colorAttachments[0].loadAction = .clear; d.colorAttachments[0].storeAction = .store
            if let at = store(list), let e = PassClock.render(clock, .screens, d, commands) {
                e.setRenderPipelineState(painter); e.setVertexBuffer(at.0, offset: at.1, index: 0); e.setFragmentBuffer(at.0, offset: at.1, index: 0); e.setVertexBytes(&size, length: 16, index: 1); e.setFragmentBytes(&ball, length: MemoryLayout<BallData>.stride, index: 2); e.setFragmentTexture(letters, index: 0)
                e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: list.count); e.endEncoding()
                if let b = commands.makeBlitCommandEncoder() { b.generateMipmaps(for: screens); b.endEncoding() }
            }
            list = []
        }
        if s.data.sun.w > 0, shaded.map({ !simd_almost_equal_elements($0, s.data.shadow, 2e-4) }) ?? true {
            shaded = s.data.shadow
            let d = MTLRenderPassDescriptor()
            d.depthAttachment.texture = shadowMap; d.depthAttachment.clearDepth = 1; d.depthAttachment.loadAction = .clear; d.depthAttachment.storeAction = .store
            if let e = PassClock.render(clock, .shadows, d, commands) {
                e.setRenderPipelineState(shadowState); e.setDepthStencilState(shadowDepth); e.setDepthBias(1.2, slopeScale: 2, clamp: 0.01); e.setVertexBuffer(mesh, offset: 0, index: 1); e.setVertexBytes(&s.data, length: MemoryLayout<CockpitData>.stride, index: 2)
                e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: count); e.endEncoding()
            }
        }
        // The map belongs to the light it was drawn with.
        if let shaded { s.data.shadow = shaded }
    }

    func draw(_ s: CockpitScene, cabin: MTLRenderPipelineState, screen: MTLRenderPipelineState, canopy: MTLRenderPipelineState, write: MTLDepthStencilState, read: MTLDepthStencilState, encoder e: MTLRenderCommandEncoder, isGlass: Bool) {
        var data = s.data
        e.setVertexBytes(&data, length: MemoryLayout<CockpitData>.stride, index: 2); e.setFragmentBytes(&data, length: MemoryLayout<CockpitData>.stride, index: 2)
        e.setFragmentTexture(screens, index: 19)
        if isGlass {
            e.setRenderPipelineState(canopy); e.setDepthStencilState(read); e.setVertexBuffer(glass, offset: 0, index: 1)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: panes); return
        }
        e.setFragmentTexture(shadowMap, index: 4); e.setDepthStencilState(write)
        e.setRenderPipelineState(cabin); e.setVertexBuffer(mesh, offset: 0, index: 1); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: count)
        e.setRenderPipelineState(screen); e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: 3)
    }
}
