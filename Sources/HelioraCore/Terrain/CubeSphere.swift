import simd

/// A sphere cut into six square faces, each split again and again into four. Tiles near the ground are a few dozen metres wide.
public struct CubeTile: Hashable, Sendable {
    public var face, level, x, y: Int
    public init(face: Int, level: Int, x: Int, y: Int) { self.face = face; self.level = level; self.x = x; self.y = y }
    /// One number instead of four. Tiles are looked up thousands of times in every frame.
    public func hash(into h: inout Hasher) { h.combine(UInt64(truncatingIfNeeded: face) << 61 ^ UInt64(truncatingIfNeeded: level) << 56 ^ UInt64(truncatingIfNeeded: x) << 28 ^ UInt64(truncatingIfNeeded: y)) }

    /// Outward, across and up axes of each face. Across × up points outward.
    public static let axes: [(out: Vec3, u: Vec3, v: Vec3)] = [
        (Vec3(1, 0, 0), Vec3(0, 1, 0), Vec3(0, 0, 1)), (Vec3(-1, 0, 0), Vec3(0, 0, 1), Vec3(0, 1, 0)),
        (Vec3(0, 1, 0), Vec3(0, 0, 1), Vec3(1, 0, 0)), (Vec3(0, -1, 0), Vec3(1, 0, 0), Vec3(0, 0, 1)),
        (Vec3(0, 0, 1), Vec3(1, 0, 0), Vec3(0, 1, 0)), (Vec3(0, 0, -1), Vec3(0, 1, 0), Vec3(1, 0, 0))
    ]
    public static let roots = (0..<6).map { CubeTile(face: $0, level: 0, x: 0, y: 0) }

    /// Half the width of the tile and its centre, as angles across the face in radians.
    public var half: Double { .pi / 4 / Double(1 << level) }
    public var angles: SIMD2<Double> { SIMD2(Double(2 * x + 1), Double(2 * y + 1)) * half - .pi / 4 }
    /// Tangents of the centre angles.
    public var tangents: SIMD2<Double> { let a = angles; return SIMD2(tan(a.x), tan(a.y)) }
    /// Width in units of the sphere's radius, about right everywhere on the face.
    public var size: Double { 2 * half }
    public var direction: Vec3 { direction(SIMD2(0, 0)) }
    /// A point of the tile. Both offsets run from -1 to 1.
    public func direction(_ offset: SIMD2<Double>) -> Vec3 {
        let a = angles + offset * half, f = CubeTile.axes[face]
        return simd_normalize(f.out + tan(a.x) * f.u + tan(a.y) * f.v)
    }
    public var children: [CubeTile] { (0..<4).map { CubeTile(face: face, level: level + 1, x: 2 * x + ($0 & 1), y: 2 * y + ($0 >> 1)) } }
    public var parent: CubeTile? { level > 0 ? CubeTile(face: face, level: level - 1, x: x >> 1, y: y >> 1) : nil }

    /// The tile of a level that holds a direction.
    public static func holding(_ d: Vec3, level: Int) -> CubeTile {
        var best = 0, most = -Double.infinity
        for (i, f) in axes.enumerated() { let c = d.dot(f.out); if c > most { most = c; best = i } }
        let f = axes[best], n = Double(1 << level)
        func index(_ v: Double) -> Int { min(max(Int((atan(v / most) / (.pi / 4) + 1) / 2 * n), 0), (1 << level) - 1) }
        return CubeTile(face: best, level: level, x: index(d.dot(f.u)), y: index(d.dot(f.v)))
    }
}
