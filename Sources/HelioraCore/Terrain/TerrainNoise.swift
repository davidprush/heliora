import simd

/// The random fields behind the terrain. Terrain.metal holds the same functions, so the ground you see is the ground you touch.
enum TerrainNoise {
    @inline(__always) static func hash(_ c: SIMD3<Int32>, _ seed: UInt32) -> UInt32 {
        var h = UInt32(bitPattern: c.x) &* 0x8da6_b343 ^ UInt32(bitPattern: c.y) &* 0xd816_3841 ^ UInt32(bitPattern: c.z) &* 0xcb1a_b31f ^ seed
        h ^= h >> 13; h = h &* 0x5bd1_e995; h ^= h >> 15; h = h &* 0x2c1b_3c6d; h ^= h >> 14
        return h
    }
    @inline(__always) static func random(_ h: UInt32) -> Vec3 { Vec3(Double(h & 1023), Double((h >> 10) & 1023), Double((h >> 20) & 1023)) / 1023 }

    /// Gradient noise from about -0.7 to 0.7. The cell and the place in it are kept apart, so detail stays exact far from the origin.
    @inline(__always) static func gradient(_ cell: SIMD3<Int32>, _ f: Vec3, _ seed: UInt32) -> Double {
        let s = f * f * f * (f * (f * 6 - 15) + 10)
        var v = 0.0
        for k in 0..<8 {
            let o = SIMD3<Int32>(Int32(k & 1), Int32((k >> 1) & 1), Int32(k >> 2)), g = random(hash(cell &+ o, seed)) * 2 - 1
            let d = f - Vec3(Double(o.x), Double(o.y), Double(o.z))
            v += (o.x == 1 ? s.x : 1 - s.x) * (o.y == 1 ? s.y : 1 - s.y) * (o.z == 1 ? s.z : 1 - s.z) * (g * d).sum()
        }
        return v
    }
    @inline(__always) static func gradient(_ p: Vec3, _ seed: UInt32) -> Double {
        let c = p.rounded(.down)
        return gradient(SIMD3<Int32>(Int32(c.x), Int32(c.y), Int32(c.z)), p - c, seed)
    }
    static func fbm(_ p: Vec3, _ seed: UInt32, octaves: Int) -> Double {
        var sum = 0.0, a = 1.0, f = 1.0
        for i in 0..<octaves { sum += a * gradient(p * f, seed &+ UInt32(i)); a *= 0.5; f *= 2 }
        return sum
    }

    /// The crater grid of the orbital view, in the same single precision as the shader, so craters stay where they were seen from orbit.
    @inline(__always) static func orbitHash(_ id: SIMD3<Float>) -> Vec3 {
        func fract(_ v: SIMD3<Float>) -> SIMD3<Float> { v - v.rounded(.down) }
        var p = fract(id * SIMD3<Float>(0.1031, 0.1030, 0.0973))
        let a = p.x * (p.y + 33.33), b = p.y * (p.x + 33.33), c = p.z * (p.z + 33.33), s = (a + b) + c
        p = SIMD3(p.x + s, p.y + s, p.z + s)
        let r = fract(SIMD3((p.x + p.y) * p.z, (p.x + p.x) * p.y, (p.y + p.x) * p.x))
        return Vec3(Double(r.x), Double(r.y), Double(r.z))
    }

    @inline(__always) static func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double { let t = min(max((x - a) / (b - a), 0), 1); return t * t * (3 - 2 * t) }
}
