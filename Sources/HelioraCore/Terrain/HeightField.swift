import Foundation
import simd

/// A named shape pressed into the terrain: a crater, a volcano, a canyon and so on.
public struct Landform: Sendable {
    public enum Shape: Float, Sendable { case crater = 1, volcano, canyon, basin, ridge, massif, plain, cliff, sea, chaos, patera, spot, cells }
    public var shape: Shape
    public var latitude, longitude: Double
    /// Radius in km, or half the length of a long shape.
    public var radius: Double
    /// Height or depth in metres. Plains and seas are levelled to it.
    public var height: Double
    /// Direction of a long shape in degrees north of east, and half its width in km.
    public var turn = 0.0, width = 0.0
    /// What it means depends on the shape: central peak, scarp, rings, cells or lava glow.
    public var extra = 0.0
    /// Colour mixed into the ground, and how strongly.
    public var tint = SIMD4<Float>.zero
    public var seed: UInt32 = 1

    public var direction: Vec3 { Landmark.direction(latitude: latitude, longitude: longitude) }
    public var axis: Vec3 {
        let d = direction, up = abs(d.z) > 0.9999 ? Vec3(1, 0, 0) : Vec3(0, 0, 1), east = up.cross(d).normalizedOrZero, north = d.cross(east), a = turn.radians
        return cos(a) * east + sin(a) * north
    }
}

/// How rough a body is, from its broad swells down to pebbles.
public struct TerrainStyle: Sendable {
    /// Largest height of the broad swells in metres.
    public var relief: Double
    /// Height in metres of detail 1 km across, and how fast smaller detail shrinks.
    public var rough: Double
    public var fade = 0.95
    /// Share of sharp ridges.
    public var ridge = 0.0
    /// Roughness of the smoothest and the wildest regions.
    public var calm = 0.3, wild = 1.7
    public var craters = 0.0
    /// Offset of the crater grid, shared with the orbital view.
    public var craterOffset = 0.0
    public var craterScale = 4.2
    /// Height of the sea in metres, where there is one.
    public var sea: Double?
    public var seed: UInt32 = 7
}

/// Ground height anywhere on a body. The Metal shaders evaluate the same function, so contact matches what is drawn.
public final class HeightField: Sendable {
    public let body: Body
    public let style: TerrainStyle
    public let landforms: [Landform]
    public let relief: ReliefMap?
    public let octaves: [Octave]
    public let craters: [CraterLayer]
    let shapes: [Shape]
    /// The lowest and highest ground to expect, in km.
    public let range: ClosedRange<Double>
    /// Level of the finest tiles, which are about 32 m wide.
    public let finestLevel: Int
    /// Spacing of the finest texels in radii.
    public var finestTexel: Double { HeightField.texel(level: finestLevel) }
    public static let texelsPerTile = 256
    public static func texel(level: Int) -> Double { .pi / 2 / Double(1 << level) / Double(texelsPerTile) }

    public struct Octave: Sendable { public var frequency, height: Double; public var seed: UInt32 }
    public struct CraterLayer: Sendable {
        public var frequency, offset, density, weight: Double
        /// The first layers copy the craters of the orbital view.
        public var orbital: Bool
        public var seed: UInt32
    }
    struct Shape: Sendable { var direction, axis, side: Vec3; var reach, ratio: Double; var form: Landform }

    /// Craters with a larger radius, in km, have flat floors and are shallower for their size.
    public let complexRadius: Double

    public init(body: Body, style: TerrainStyle, landforms: [Landform]) {
        self.body = body; self.style = style; self.landforms = landforms
        let map = ReliefMap.of(body.id), r = body.radius
        relief = map
        finestLevel = min(19, max(2, Int((log2(r * .pi / 2 / 0.032)).rounded(.up))))
        // A measured map already holds the broad shape, so noise starts below its grid.
        let grid = map.map { 2 * .pi * r / Double($0.width) } ?? .infinity
        octaves = (0..<26).compactMap { k -> Octave? in
            let f = 1.5 * pow(2, Double(k)), wave = r / f
            guard wave > 0.0005 else { return nil }
            var h = min(style.relief * 0.55, style.rough * pow(wave, style.fade))
            if map != nil { h *= 1 - TerrainNoise.smooth(0.8, 2.5, wave / grid) }
            return Octave(frequency: f, height: h, seed: style.seed &+ UInt32(k) &* 131)
        }
        craters = style.craters <= 0 ? [] : (0..<20).compactMap { i -> CraterLayer? in
            let f = style.craterScale * pow(2.3, Double(i)), cell = r / f
            guard cell > 0.012, cell < grid * 2.4 else { return nil }
            let fine = i >= 5
            return CraterLayer(frequency: f, offset: style.craterOffset * f + Double(i) * 11.3, density: style.craters * (fine ? 0.42 : 1), weight: pow(0.86, Double(min(i, 8))),
                               orbital: !fine, seed: style.seed &+ 9001 &+ UInt32(i) &* 77)
        }
        // Weak gravity keeps craters bowl-shaped up to larger sizes.
        complexRadius = min(8 * 1.62 / body.surfaceGravity, r * 0.12)
        shapes = landforms.map { l in
            let d = l.direction, a = l.axis
            return Shape(direction: d, axis: a, side: d.cross(a), reach: l.radius / r, ratio: max(l.width / l.radius, 1e-3), form: l)
        }
        var low = -style.relief * 1.2, high = style.relief * 1.2
        if let map { low = Double(map.samples.min()!) - 32768 - 300; high = Double(map.samples.max()!) - 32768 + 300 }
        if style.craters > 0 { low -= min(6000, r * 12) }
        var deep = 0.0
        for l in landforms where l.shape != .spot { 
            let hollow = [.crater, .canyon, .basin, .patera, .cliff].contains(l.shape)
            deep = min(deep, hollow ? -l.height * 1.1 : l.height * 1.3); high = max(high, high * 0.4 + l.height * 1.3)
        }
        low += min(deep, 0)
        if let sea = style.sea { low = sea }
        range = (low / 1000)...(high / 1000)
    }

    public struct Sample: Sendable { public var metres: Double; public var isSea: Bool }

    /// Ground height in km over the mean radius.
    public func height(_ direction: Vec3) -> Double { sample(direction).metres / 1000 }

    public func sample(_ d: Vec3, texel: Double? = nil) -> Sample {
        let texel = texel ?? finestTexel, r = body.radius
        var h = 0.0, rugged = 0.5
        if let m = relief {
            let x = (atan2(d.y, d.x) / (2 * .pi) + 0.5) * Double(m.width), y = acos(min(max(d.z, -1), 1)) / .pi * Double(m.height), s = m.sample(x, y)
            h = s.height
            let step = .pi * r / Double(m.height), across = max(sqrt(max(1 - d.z * d.z, 0)), 0.05), slope = sqrt(s.slope.x * s.slope.x / (across * across) + s.slope.y * s.slope.y) / step
            rugged = min(slope / 28, 1.6)
        }
        // Calm plains and wild highlands, chosen by two broad octaves.
        var region = 0.0
        for (k, o) in octaves.enumerated() {
            let fade = 1 - TerrainNoise.smooth(0.25, 0.5, o.frequency * texel)
            if fade <= 0 { break }
            if o.height == 0, k > 6 { continue }
            let p = d * o.frequency, c = p.rounded(.down)
            var n = TerrainNoise.gradient(SIMD3<Int32>(Int32(c.x), Int32(c.y), Int32(c.z)), p - c, o.seed)
            if k == 3 { region += n } else if k == 6 { region += 0.6 * n }
            let share = k < 7 ? 1 : style.calm + (style.wild - style.calm) * TerrainNoise.smooth(-0.22, 0.36, region + rugged - 0.5)
            if style.ridge > 0 { n += (0.42 - 2 * abs(n) - n) * style.ridge }
            h += n * o.height * share * fade
        }
        for c in craters {
            let fade = 1 - TerrainNoise.smooth(0.12, 0.45, c.frequency * texel)
            if fade <= 0 { break }
            h += craterLayer(d * c.frequency + c.offset, c) * fade * c.weight
        }
        var sea = false
        for s in shapes {
            let e = d - s.direction
            if e.lengthSquared < 4 * s.reach * s.reach { apply(s, e, &h, &sea) }
        }
        if let level = style.sea, h < level { h = level; sea = true }
        return Sample(metres: h, isSea: sea)
    }

    /// Height of one layer of impact craters in metres.
    private func craterLayer(_ p: Vec3, _ layer: CraterLayer) -> Double {
        let cell = (p - 0.5).rounded(.down), scale = body.radius / layer.frequency
        var sum = 0.0
        for k in 0..<8 {
            let id = cell + Vec3(Double(k & 1), Double((k >> 1) & 1), Double(k >> 2))
            let h = layer.orbital ? TerrainNoise.orbitHash(id.float) : TerrainNoise.random(TerrainNoise.hash(SIMD3<Int32>(Int32(id.x), Int32(id.y), Int32(id.z)), layer.seed))
            if h.z > layer.density { continue }
            let d = p - (id + 0.5 + (h - 0.5) * 0.55), size = 0.13 + 0.31 * h.x * h.x, x = d.length / size
            if x > 1.6 { continue }
            sum += HeightField.bowl(x) * size * scale * 1000 * (0.35 + 0.65 * h.y) * shallow(size * scale)
        }
        return sum
    }
    private func shallow(_ radius: Double) -> Double { radius < complexRadius ? 1 : pow(complexRadius / radius, 0.7) }
    /// Cross-section of a small crater, in crater radii.
    @inline(__always) static func bowl(_ x: Double) -> Double {
        let b = max(1 - x * x, 0), e = x - 1
        return (-0.30 * b * (1 - 0.35 * b) + 0.075 * exp(-e * e * 14)) * (1 - TerrainNoise.smooth(1.3, 1.6, x))
    }

    private func apply(_ s: Shape, _ e: Vec3, _ h: inout Double, _ sea: inout Bool) {
        let w = e / s.reach, x = w.length, q = SIMD2(w.dot(s.axis), w.dot(s.side)), H = s.form.height, p = s.form.extra, seed = s.form.seed
        func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double { TerrainNoise.smooth(a, b, x) }
        switch s.form.shape {
        case .crater:
            let y = x * (1 + 0.08 * TerrainNoise.fbm(w * 3, seed, octaves: 3)), rim = y < 1 ? smooth(0.72, 1, y) : exp(-(y - 1) * 5)
            h += -H * (1 - smooth(0.52, 1, y)) + 0.24 * H * rim * (1 - smooth(1.6, 2, x)) + p * H * max(0, 1 - x / 0.2) * (0.8 + 0.5 * TerrainNoise.gradient(w * 14, seed &+ 9))
        case .volcano:
            let y = x * (1 + 0.10 * TerrainNoise.fbm(w * 3, seed, octaves: 3)), slope = max(0, 1 - y)
            h += H * (slope * (0.75 + 0.25 * slope) + p * (1 - smooth(0.90, 1.0, y))) - 0.12 * H * (1 - smooth(0.10, 0.13, x))
        case .canyon:
            let v = q.y / s.ratio + 0.9 * TerrainNoise.fbm(w * 5, seed, octaves: 4), end = 1 - smooth(0.75, 1, abs(q.x)), t = 1 - smooth(0.30, 1, abs(v))
            // The walls fall in steps, one for each hard layer of rock.
            let steps = t * 6, level = steps.rounded(.down), stepped = (level + smooth(0.45, 1, steps - level)) / 6, rim = abs(v) - 1.4
            h += end * (-H * (0.35 * t + 0.65 * stepped) + p * H * exp(-rim * rim * 4))
        case .basin:
            h += -H * (1 - smooth(0.15, 1.0, x)) + 0.14 * H * cos(2 * .pi * x * p) * (1 - smooth(0.75, 1.35, x)) * smooth(0.12, 0.3, x)
        case .ridge:
            let v = q.y / s.ratio + 0.25 * TerrainNoise.fbm(w * 14, seed, octaves: 3)
            h += H * exp(-v * v * 2) * (1 - smooth(0.8, 1, abs(q.x))) * (0.85 + 0.5 * TerrainNoise.fbm(w * 22, seed &+ 5, octaves: 3))
        case .massif:
            let y = x * (1 + 0.30 * TerrainNoise.fbm(w * 3, seed, octaves: 4)), slope = max(0, 1 - y), n = TerrainNoise.gradient(w * 4, seed &+ 7), m = TerrainNoise.gradient(w * 9, seed &+ 8)
            h += H * slope * (1 - slope * 0.15) * (1 + (0.30 - 1.1 * abs(n) - 0.6 * abs(m)) * smooth(0, 0.25, x))
        case .plain, .cells:
            let mask = 1 - smooth(0.80, 1.02, x + 0.20 * TerrainNoise.fbm(w * 3, seed, octaves: 4))
            var level = H + 0.05 * (h - H)
            // Slowly churning ice: domed cells with troughs between them.
            if s.form.shape == .cells { level += 90 * (smooth(0, 0.22, HeightField.cells(w * p, seed).edge) - 0.7) }
            h += (level - h) * mask
        case .cliff:
            let window = 1 - smooth(0.55, 1, abs(q.x)), v = q.y / s.ratio + 0.35 * TerrainNoise.fbm(w * 5, seed, octaves: 4), up = smooth(-0.12, 0.12, v)
            h += H * window * (up * (1 - smooth(0.4, 2.6, v)) - p * smooth(-2.2, -0.12, v) * (1 - up))
        case .sea:
            let shore = 1 - x - 0.75 * TerrainNoise.fbm(w * 3.2, seed, octaves: 6) * smooth(0.25, 0.7, x)
            if shore > 0 { h = H; sea = true } else { h = H + (max(h, H + 2) - H) * smooth(0, 0.22, -shore) }
        case .chaos:
            let mask = 1 - smooth(0.7, 1, x + 0.35 * TerrainNoise.fbm(w * 3, seed, octaves: 3)), c = HeightField.cells(w * p, seed), top = smooth(0.02, 0.10, c.edge)
            h += mask * H * ((c.value - 0.35) * top - 0.45 * (1 - top))
        case .patera:
            h += -H * (1 - smooth(0.93, 1, x * (1 + 0.14 * TerrainNoise.fbm(w * 3, seed, octaves: 3))))
        case .spot: break
        }
    }

    /// Distance to the nearest edge between random cells, and a value for the cell.
    static func cells(_ p: Vec3, _ seed: UInt32) -> (edge: Double, value: Double) {
        let base = p.rounded(.down)
        var first = 9.0, second = 9.0, value = 0.0
        for k in 0..<27 {
            let id = base + Vec3(Double(k % 3) - 1, Double(k / 3 % 3) - 1, Double(k / 9) - 1)
            let r = TerrainNoise.random(TerrainNoise.hash(SIMD3<Int32>(Int32(id.x), Int32(id.y), Int32(id.z)), seed)), d = (id + 0.2 + 0.6 * r - p).length
            if d < first { second = first; first = d; value = r.x } else if d < second { second = d }
        }
        return (second - first, value)
    }

    // MARK: Every body with ground

    public static func of(_ id: BodyID) -> HeightField? { table[id] }
    private static let table: [BodyID: HeightField] = Dictionary(uniqueKeysWithValues: Landform.styles.map { ($0.key, HeightField(body: Catalog.body($0.key), style: $0.value, landforms: Landform.on($0.key))) })
}
