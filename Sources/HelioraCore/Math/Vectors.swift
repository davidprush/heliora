import Foundation
import simd

/// Kilometres, kilometres per second and seconds everywhere in the core. The frame is the J2000 ecliptic, +z north.
public typealias Vec3 = SIMD3<Double>

public extension SIMD3 where Scalar == Double {
    var length: Double { simd_length(self) }
    var lengthSquared: Double { simd_length_squared(self) }
    var normalizedOrZero: Vec3 {
        let l = simd_length(self)
        return l > 1e-300 ? self / l : .zero
    }
    func dot(_ o: Vec3) -> Double { simd_dot(self, o) }
    func cross(_ o: Vec3) -> Vec3 { simd_cross(self, o) }
    var float: SIMD3<Float> { SIMD3<Float>(self) }
    /// Any unit vector at right angles to this one.
    var anyPerpendicular: Vec3 {
        let axis: Vec3 = abs(z) < 0.9 * length ? Vec3(0, 0, 1) : Vec3(1, 0, 0)
        return cross(axis).normalizedOrZero
    }
}

public extension Double {
    var radians: Double { self * .pi / 180 }
    var degrees: Double { self * 180 / .pi }
    /// Wraps an angle into 0..<2π.
    var wrappedAngle: Double {
        let r = truncatingRemainder(dividingBy: 2 * .pi)
        return r < 0 ? r + 2 * .pi : r
    }
    func clamped(_ lo: Double, _ hi: Double) -> Double { Swift.min(Swift.max(self, lo), hi) }
}

public extension simd_quatd {
    static let identity = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1)

    /// Attitude whose +x axis points along forward and whose +z axis is as close to up as possible.
    static func looking(along forward: Vec3, up: Vec3) -> simd_quatd {
        let x = forward.normalizedOrZero
        var y = up.cross(x)
        if y.length < 1e-6 { y = x.anyPerpendicular }
        y = y.normalizedOrZero
        return simd_quatd(simd_double3x3(columns: (x, y, x.cross(y)))).normalized
    }
}

/// Small repeatable generator (SplitMix64) so every procedural field is the same on every Mac.
public struct SeededRandom: RandomNumberGenerator, Sendable {
    private var state: UInt64
    public init(seed: UInt64) { state = seed }
    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    public mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
    public mutating func range(_ lo: Double, _ hi: Double) -> Double { lo + (hi - lo) * unit() }
}
