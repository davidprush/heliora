import Foundation
import simd

/// How the air of one body scatters and absorbs light. Everything is per km at height zero, for red, green and blue.
/// The sky, the haze over distant ground and the light on the ship all follow from these numbers.
public struct SkyOptics: Sendable {
    public var rayleigh: Vec3, rayleighHeight: Double
    public var dust: Vec3, dustAbsorption: Vec3, dustHeight: Double
    /// Forward throw of light by dust, 0 to 1. A bluer value than red gives Mars its blue sunset.
    public var asymmetry: Vec3
    /// Absorption in a layer such as the ozone, its middle height and half width in km.
    public var layer = Vec3.zero, layerHeight = 25.0, layerWidth = 15.0
    /// Height in km where the air is taken to end.
    public var top: Double
    public var albedo = 0.3
    public var clouds: CloudDeck?

    public static func of(_ id: BodyID) -> SkyOptics? { table[id] }

    public func extinction(at h: Double) -> Vec3 {
        let r = exp(-max(h, 0) / rayleighHeight), d = exp(-max(h, 0) / dustHeight), o = max(0, 1 - abs(h - layerHeight) / layerWidth)
        return rayleigh * r + (dust + dustAbsorption) * d + layer * o
    }

    /// Share of light that gets from a height to space along a slope, by midpoint steps. Zero when the ground is in the way.
    public func transmittance(height h: Double, cosine mu: Double, radius: Double) -> Vec3 {
        let r = radius + max(h, 0), far = radius + top, b = r * mu
        guard r < far else { return Vec3(1, 1, 1) }
        if mu < 0, r * r * (1 - mu * mu) < radius * radius { return .zero }
        let length = -b + sqrt(max(b * b - r * r + far * far, 0)), n = 48
        var depth = Vec3.zero
        for i in 0..<n {
            // Steps grow with distance, because the air is densest at the start.
            let a = Double(i) / Double(n), c = Double(i + 1) / Double(n), t0 = length * a * a, t1 = length * c * c, t = (t0 + t1) / 2
            depth += extinction(at: sqrt(r * r + t * t + 2 * r * mu * t) - radius) * (t1 - t0)
        }
        return Vec3(exp(-depth.x), exp(-depth.y), exp(-depth.z))
    }

    /// Light from the Sun and from the whole sky at a height, as shares of full sunlight on a facing surface.
    public func light(height h: Double, cosine mu: Double, radius: Double) -> (sun: Vec3, sky: Vec3) {
        let sun = transmittance(height: h, cosine: mu, radius: radius), e = exp(-max(h, 0) / rayleighHeight), d = exp(-max(h, 0) / dustHeight)
        let ray = rayleigh * rayleighHeight * e, mie = dust * dustHeight * d, lost = dustAbsorption * dustHeight * d + layer * (h < layerHeight ? layerWidth : 0)
        // Two-stream answer for the light that comes down after any number of scatterings, with a tail for twilight.
        let slope = max(mu, 0) + 0.075 * exp(-pow(max(abs(mu) - (mu < 0 ? 0 : 0.02), 0) / (mu < 0 ? 0.09 : 0.2), 2)), scattered = ray * 0.5 + mie * (Vec3(1, 1, 1) - asymmetry) * 0.5
        func channel(_ i: Int) -> Double {
            let s = scattered[i], a = lost[i], long = max(slope, 0.12), beam = exp(-(ray[i] + mie[i] + a) / long)
            return max(0, exp(-(3 * a * (a + s)).squareRoot() - a) / (1 + s / long * 0.75) - beam) * slope * 0.92
        }
        return (sun, Vec3(channel(0), channel(1), channel(2)))
    }

    private static let table: [BodyID: SkyOptics] = [
        .earth: .init(rayleigh: Vec3(5.802, 13.558, 33.1) * 1e-3, rayleighHeight: 8, dust: Vec3(3.996, 3.996, 3.996) * 1e-3, dustAbsorption: Vec3(0.44, 0.44, 0.44) * 1e-3, dustHeight: 1.2, asymmetry: Vec3(0.8, 0.8, 0.8),
                      layer: Vec3(0.650, 1.881, 0.085) * 1e-3, top: 100, clouds: .init(kind: .scattered, base: 3.0, top: 6.2, density: 30, cover: 0.0, scale: 3.2, color: Vec3(1, 1, 1), high: 0.55)),
        .venus: .init(rayleigh: Vec3(1.2, 4.0, 11) * 1e-3, rayleighHeight: 15.9, dust: Vec3(26, 21, 11) * 1e-3, dustAbsorption: Vec3(0.3, 2.6, 8) * 1e-3, dustHeight: 21, asymmetry: Vec3(0.72, 0.72, 0.72), top: 150, albedo: 0.3,
                      clouds: .init(kind: .deck, base: 48, top: 62, density: 2.4, cover: 0.95, scale: 16, color: Vec3(1, 0.86, 0.56), high: 0)),
        .mars: .init(rayleigh: Vec3(0.09, 0.21, 0.52) * 1e-3, rayleighHeight: 11, dust: Vec3(21, 13.2, 11.4) * 1e-3, dustAbsorption: Vec3(0.15, 2.9, 3.4) * 1e-3, dustHeight: 11, asymmetry: Vec3(0.58, 0.60, 0.80), top: 90, albedo: 0.25,
                     clouds: .init(kind: .high, base: 20, top: 22, density: 0, cover: 0, scale: 16, color: Vec3(1, 0.98, 0.96), high: 0.035)),
        .titan: .init(rayleigh: Vec3(0.5, 1.2, 2.8) * 1e-3, rayleighHeight: 20, dust: Vec3(15, 4.9, 1.6) * 1e-3, dustAbsorption: Vec3(0.4, 6.0, 8) * 1e-3, dustHeight: 48, asymmetry: Vec3(0.52, 0.5, 0.5), top: 400, albedo: 0.2,
                      clouds: .init(kind: .scattered, base: 14, top: 26, density: 3, cover: -0.16, scale: 16, color: Vec3(1, 0.78, 0.46), high: 0)),
        .pluto: .init(rayleigh: Vec3(0.18, 0.36, 0.75) * 1e-3, rayleighHeight: 40, dust: Vec3(0.12, 0.14, 0.2) * 1e-3, dustAbsorption: .zero, dustHeight: 25, asymmetry: Vec3(0.6, 0.6, 0.6), top: 200, albedo: 0.6),
        .triton: .init(rayleigh: Vec3(0.10, 0.17, 0.32) * 1e-3, rayleighHeight: 15, dust: Vec3(0.10, 0.10, 0.12) * 1e-3, dustAbsorption: .zero, dustHeight: 10, asymmetry: Vec3(0.6, 0.6, 0.6), top: 90, albedo: 0.7),
        .jupiter: .init(rayleigh: Vec3(1.0, 2.3, 5.4) * 1e-3, rayleighHeight: 27, dust: Vec3(3.4, 2.9, 2.0) * 1e-3, dustAbsorption: Vec3(0.1, 0.35, 0.9) * 1e-3, dustHeight: 22, asymmetry: Vec3(0.7, 0.7, 0.7), top: 320, albedo: 0.5,
                        clouds: .init(kind: .deck, base: 0.5, top: 38, density: 1.1, cover: 0.50, scale: 64, color: Vec3(1, 0.86, 0.70), high: 0.25)),
        .saturn: .init(rayleigh: Vec3(0.55, 1.25, 3.0) * 1e-3, rayleighHeight: 60, dust: Vec3(3.0, 2.6, 1.7) * 1e-3, dustAbsorption: Vec3(0.05, 0.25, 0.8) * 1e-3, dustHeight: 45, asymmetry: Vec3(0.7, 0.7, 0.7), top: 700, albedo: 0.5,
                       clouds: .init(kind: .deck, base: 0.5, top: 66, density: 0.7, cover: 0.52, scale: 96, color: Vec3(1, 0.90, 0.68), high: 0.2)),
        .uranus: .init(rayleigh: Vec3(0.9, 2.1, 4.9) * 1e-3, rayleighHeight: 27.7, dust: Vec3(1.6, 2.6, 2.7) * 1e-3, dustAbsorption: Vec3(3.4, 0.35, 0.15) * 1e-3, dustHeight: 30, asymmetry: Vec3(0.6, 0.6, 0.6), top: 330, albedo: 0.5,
                       clouds: .init(kind: .deck, base: 0.5, top: 30, density: 0.9, cover: 0.42, scale: 64, color: Vec3(0.72, 0.96, 1), high: 0.2)),
        .neptune: .init(rayleigh: Vec3(1.0, 2.4, 5.8) * 1e-3, rayleighHeight: 20, dust: Vec3(0.7, 1.6, 2.6) * 1e-3, dustAbsorption: Vec3(3.6, 0.9, 0.1) * 1e-3, dustHeight: 24, asymmetry: Vec3(0.6, 0.6, 0.6), top: 260, albedo: 0.5,
                        clouds: .init(kind: .deck, base: 0.5, top: 26, density: 0.9, cover: 0.40, scale: 48, color: Vec3(0.62, 0.80, 1), high: 0.45))
    ]
}

/// A layer of clouds that is drawn as a volume.
public struct CloudDeck: Sendable {
    public enum Kind: Int, Sendable { case scattered = 1, deck = 2, high = 3 }
    public var kind: Kind
    /// Heights in km over the ground or the 1 bar level.
    public var base, top: Double
    /// Light lost for each km inside a cloud.
    public var density: Double
    public var cover: Double
    /// Size in km of the largest puffs.
    public var scale: Double
    public var color: Vec3
    /// Strength of thin high cloud.
    public var high: Double
}
