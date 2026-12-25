import HelioraCore
import simd

/// Look of each body: which surface program it uses, its colours and its layered atmosphere.
public struct BodyAppearance: Sendable {
    /// Surface programs in surfaceFragment.
    enum Kind: Float { case sol = 0, earth, rocky, mars, jupiter, saturn, iceGiant, europa, enceladus, patchwork, io, moon, pluto, haze, iapetus }

    struct Air: Sendable {
        var color: SIMD3<Float>, brightness: Float
        var haze: SIMD3<Float>, hazeStrength: Float
        /// Scale height and halo width in radii, density, and how much of the halo survives on the night side.
        var height: Float, halo: Float, density: Float, night: Float
    }

    var kind: Kind
    var a: SIMD4<Float>, b: SIMD4<Float>, c: SIMD4<Float>
    var relief: Float = 1
    var seed: Float = 0
    var air: Air?
    /// Colour of the body as a distant point, and of its orbit line.
    public var tint: SIMD3<Float>

    static func rock(_ a: SIMD3<Float>, _ b: SIMD3<Float>, rays: Float, craters: Float, bias: Float = 0, relief: Float = 1, seed: Float, tint: SIMD3<Float>, kind: Kind = .rocky, air: Air? = nil) -> BodyAppearance {
        BodyAppearance(kind: kind, a: SIMD4(a, 0), b: SIMD4(b, craters), c: SIMD4(SIMD3(repeating: rays), bias), relief: relief, seed: seed, air: air, tint: tint)
    }

    public static func of(_ id: BodyID) -> BodyAppearance { table[id]! }

    private static let table: [BodyID: BodyAppearance] = [
        .sol: .init(kind: .sol, a: [1, 1, 1, 1], b: .zero, c: .zero, tint: [1.0, 0.76, 0.36]),
        .mercury: .rock([0.50, 0.45, 0.40], [0.25, 0.225, 0.205], rays: 0.42, craters: 0.74, relief: 1.05, seed: 1.3, tint: [0.76, 0.70, 0.64],
                        air: .init(color: [0.72, 0.78, 0.92], brightness: 0.42, haze: [1, 0.8, 0.5], hazeStrength: 0.1, height: 0.006, halo: 0.022, density: 0.5, night: 0.10)),
        .venus: .init(kind: .haze, a: [0.86, 0.60, 0.25, 0], b: [0.50, 0.27, 0.08, 0], c: [1.0, 0.86, 0.56, 0],
                      air: .init(color: [1.0, 0.66, 0.24], brightness: 1.05, haze: [1.0, 0.82, 0.48], hazeStrength: 1.3, height: 0.012, halo: 0.040, density: 5, night: 0.20), tint: [0.98, 0.78, 0.42]),
        .earth: .init(kind: .earth, a: .zero, b: .zero, c: .zero,
                      air: .init(color: [0.16, 0.40, 1.0], brightness: 1.35, haze: [0.75, 0.85, 1.0], hazeStrength: 0.12, height: 0.0085, halo: 0.036, density: 9, night: 0.42), tint: [0.36, 0.62, 1.0]),
        .mars: .init(kind: .mars, a: .zero, b: .zero, c: .zero, relief: 1,
                     air: .init(color: [1.0, 0.50, 0.28], brightness: 0.85, haze: [1.0, 0.66, 0.42], hazeStrength: 0.8, height: 0.010, halo: 0.032, density: 2.2, night: 0.16), tint: [0.95, 0.44, 0.24]),
        .jupiter: .init(kind: .jupiter, a: .zero, b: .zero, c: .zero,
                        air: .init(color: [1.0, 0.76, 0.46], brightness: 0.85, haze: [1.0, 0.86, 0.66], hazeStrength: 0.6, height: 0.007, halo: 0.030, density: 3, night: 0.16), tint: [0.90, 0.70, 0.50]),
        .saturn: .init(kind: .saturn, a: .zero, b: .zero, c: .zero,
                       air: .init(color: [1.0, 0.84, 0.54], brightness: 0.80, haze: [1.0, 0.9, 0.7], hazeStrength: 0.6, height: 0.008, halo: 0.030, density: 3, night: 0.16), tint: [0.94, 0.80, 0.54]),
        .uranus: .init(kind: .iceGiant, a: [0.30, 0.70, 0.80, 0], b: [0.46, 0.84, 0.89, 0], c: [0.84, 0.97, 0.96, 0],
                       air: .init(color: [0.36, 0.92, 1.0], brightness: 0.95, haze: [0.7, 1, 1], hazeStrength: 0.5, height: 0.009, halo: 0.034, density: 4, night: 0.20), tint: [0.48, 0.90, 0.94]),
        .neptune: .init(kind: .iceGiant, a: [0.025, 0.085, 0.46, 1], b: [0.09, 0.24, 0.80, 0], c: [0.35, 0.60, 1.0, 0],
                        air: .init(color: [0.20, 0.42, 1.0], brightness: 1.15, haze: [0.6, 0.8, 1], hazeStrength: 0.3, height: 0.009, halo: 0.034, density: 5, night: 0.24), tint: [0.30, 0.48, 1.0]),
        .pluto: .init(kind: .pluto, a: .zero, b: .zero, c: .zero, relief: 0.9,
                      air: .init(color: [0.36, 0.60, 1.0], brightness: 0.75, haze: [0.8, 0.9, 1], hazeStrength: 0.3, height: 0.016, halo: 0.034, density: 1.6, night: 0.24), tint: [0.82, 0.72, 0.62]),

        .moon: .rock([0.52, 0.51, 0.49], [0.36, 0.355, 0.35], rays: 0.36, craters: 0.72, seed: 3.1, tint: [0.80, 0.80, 0.80], kind: .moon),
        .phobos: .rock([0.24, 0.20, 0.17], [0.15, 0.125, 0.11], rays: 0.1, craters: 0.9, relief: 1.7, seed: 5.2, tint: [0.55, 0.48, 0.42]),
        .deimos: .rock([0.33, 0.27, 0.21], [0.23, 0.19, 0.155], rays: 0.1, craters: 0.45, relief: 0.9, seed: 7.9, tint: [0.60, 0.52, 0.44]),
        .io: .init(kind: .io, a: .zero, b: .zero, c: .zero, relief: 0.8, tint: [0.96, 0.84, 0.40]),
        .europa: .init(kind: .europa, a: [0.86, 0.82, 0.74, 0], b: [0.40, 0.17, 0.07, 0], c: [0.66, 0.46, 0.30, 0], relief: 0.5, seed: 2.2, tint: [0.90, 0.84, 0.74]),
        .ganymede: .init(kind: .patchwork, a: [0.60, 0.56, 0.50, 0], b: [0.27, 0.235, 0.20, 0], c: [0.76, 0.78, 0.80, 0], relief: 0.8, seed: 4.6, tint: [0.72, 0.66, 0.58]),
        .callisto: .rock([0.30, 0.26, 0.215], [0.17, 0.145, 0.12], rays: 1.0, craters: 0.92, relief: 1.0, seed: 6.4, tint: [0.56, 0.49, 0.42]),
        .mimas: .rock([0.74, 0.74, 0.73], [0.58, 0.58, 0.58], rays: 0.2, craters: 0.95, relief: 1.5, seed: 8.1, tint: [0.84, 0.84, 0.84]),
        .enceladus: .init(kind: .enceladus, a: [0.95, 0.97, 1.0, 0], b: [0.36, 0.66, 0.80, 0], c: .zero, relief: 0.7, seed: 1.9, tint: [0.94, 0.98, 1.0]),
        .tethys: .rock([0.84, 0.84, 0.82], [0.68, 0.68, 0.67], rays: 0.2, craters: 0.80, relief: 1.1, seed: 9.3, tint: [0.90, 0.90, 0.88]),
        .dione: .rock([0.74, 0.73, 0.70], [0.48, 0.47, 0.46], rays: 0.5, craters: 0.66, seed: 10.7, tint: [0.84, 0.82, 0.80]),
        .rhea: .rock([0.70, 0.67, 0.62], [0.52, 0.50, 0.47], rays: 0.4, craters: 0.85, relief: 1.1, seed: 12.1, tint: [0.80, 0.77, 0.72]),
        .titan: .init(kind: .haze, a: [0.80, 0.41, 0.09, 1], b: [0.58, 0.26, 0.05, 0], c: [0.92, 0.56, 0.18, 0],
                      air: .init(color: [1.0, 0.56, 0.18], brightness: 1.05, haze: [0.86, 0.62, 0.90], hazeStrength: 0.8, height: 0.024, halo: 0.052, density: 4, night: 0.26), tint: [0.96, 0.64, 0.26]),
        .iapetus: .rock([0.72, 0.69, 0.63], [0.52, 0.49, 0.44], rays: 0.2, craters: 0.80, seed: 13.9, tint: [0.66, 0.60, 0.52], kind: .iapetus),
        .miranda: .init(kind: .patchwork, a: [0.62, 0.63, 0.64, 0], b: [0.36, 0.37, 0.38, 0], c: [0.55, 0.56, 0.57, 0], relief: 1.7, seed: 14.4, tint: [0.74, 0.75, 0.77]),
        .ariel: .rock([0.66, 0.66, 0.65], [0.46, 0.46, 0.46], rays: 0.5, craters: 0.52, seed: 15.8, tint: [0.80, 0.80, 0.80]),
        .umbriel: .rock([0.27, 0.27, 0.285], [0.20, 0.20, 0.21], rays: 0.3, craters: 0.84, seed: 16.6, tint: [0.48, 0.48, 0.51]),
        .titania: .rock([0.55, 0.49, 0.45], [0.37, 0.33, 0.31], rays: 0.5, craters: 0.62, seed: 17.3, tint: [0.72, 0.65, 0.60]),
        .oberon: .rock([0.45, 0.39, 0.36], [0.30, 0.265, 0.25], rays: 0.7, craters: 0.82, seed: 18.2, tint: [0.62, 0.55, 0.51]),
        .triton: .init(kind: .patchwork, a: [0.84, 0.74, 0.68, 0], b: [0.62, 0.58, 0.54, 0], c: [0.95, 0.82, 0.76, 0], relief: 0.4, seed: 19.7, tint: [0.90, 0.80, 0.74]),
        .charon: .rock([0.50, 0.48, 0.46], [0.36, 0.345, 0.33], rays: 0.3, craters: 0.66, seed: 21.4, tint: [0.68, 0.66, 0.64]),
        .ceres: .rock([0.205, 0.195, 0.185], [0.125, 0.12, 0.118], rays: 1.5, craters: 0.86, relief: 1.0, seed: 23.1, tint: [0.58, 0.56, 0.54]),
        .vesta: .rock([0.62, 0.58, 0.52], [0.33, 0.30, 0.27], rays: 0.5, craters: 0.92, relief: 1.6, seed: 24.9, tint: [0.80, 0.75, 0.68]),
        .halley: .rock([0.075, 0.070, 0.066], [0.040, 0.038, 0.037], rays: 0.5, craters: 0.55, relief: 2.0, seed: 26.3, tint: [0.56, 0.72, 0.74]),
        .encke: .rock([0.080, 0.074, 0.068], [0.042, 0.040, 0.038], rays: 0.4, craters: 0.45, relief: 1.8, seed: 27.7, tint: [0.56, 0.74, 0.70]),
        .churyumov: .rock([0.085, 0.076, 0.067], [0.045, 0.041, 0.038], rays: 0.4, craters: 0.40, relief: 2.0, seed: 29.2, tint: [0.62, 0.70, 0.66])
    ]

    func instance(center: SIMD3<Float>, radius: Float, orientation: simd_quatd, sun: SIMD3<Float>, time: Float, ring: RingSystem?) -> SphereInstance {
        func axis(_ v: Vec3) -> SIMD3<Float> { orientation.act(v).float }
        var s = SphereInstance()
        s.center = SIMD4(center, radius)
        s.axisX = SIMD4(axis([1, 0, 0]), seed); s.axisY = SIMD4(axis([0, 1, 0]), kind.rawValue); s.axisZ = SIMD4(axis([0, 0, 1]), relief)
        s.sun = SIMD4(sun, time)
        s.colorA = a; s.colorB = b; s.colorC = c
        if let air {
            s.air = SIMD4(air.color, air.brightness); s.haze = SIMD4(air.haze, air.hazeStrength)
            s.airShape = SIMD4(air.height, air.halo, air.density, air.night)
        }
        if let ring { s.ring = SIMD4(Float(ring.inner), Float(ring.outer), Float(ring.opacity), ring.opacity < 0.5 ? 1 : 0) }
        return s
    }
}
