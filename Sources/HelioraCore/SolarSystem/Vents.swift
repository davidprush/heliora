import Foundation
import simd

/// An opening in a moon that throws ash, gas or ice into space.
public struct Vent: Hashable, Sendable {
    public var name: String, latitude: Double, longitude: Double
    /// Speed at the mouth in km/s, and the share of all grains that leave here.
    public var speed: Double, share: Double
    /// Hot vents glow in the dark.
    public var glow: Double

    /// Unit vector in the moon's own axes.
    public var direction: Vec3 { let a = latitude.radians, o = longitude.radians; return Vec3(cos(a) * cos(o), cos(a) * sin(o), sin(a)) }
    /// How high grains rise in km, or nil when they get away for good.
    public func reach(on id: BodyID) -> Double? {
        let b = Catalog.body(id), k = speed * speed * b.radius / (2 * b.mu)
        return k < 1 ? b.radius * k / (1 - k) : nil
    }

    /// Places and heights after Galileo and New Horizons for Io, longitudes turned to run east, and after Cassini for Enceladus.
    public static func of(_ id: BodyID) -> [Vent] {
        switch id {
        case .io: [
            Vent(name: "Pele", latitude: -18.7, longitude: 104.7, speed: 1.00, share: 0.30, glow: 1.0),
            Vent(name: "Tvashtar", latitude: 62, longitude: 238, speed: 1.05, share: 0.26, glow: 0.9),
            Vent(name: "Loki", latitude: 18.2, longitude: 57.4, speed: 0.80, share: 0.16, glow: 1.0),
            Vent(name: "Prometheus", latitude: -1.5, longitude: 206.1, speed: 0.52, share: 0.12, glow: 0.7),
            Vent(name: "Marduk", latitude: -27.1, longitude: 152.4, speed: 0.55, share: 0.08, glow: 0.6),
            Vent(name: "Masubi", latitude: -49.6, longitude: 303.8, speed: 0.50, share: 0.08, glow: 0.5)]
        case .enceladus: [
            Vent(name: "Damascus Sulcus", latitude: -80, longitude: 285, speed: 0.30, share: 0.28, glow: 0),
            Vent(name: "Baghdad Sulcus", latitude: -87, longitude: 330, speed: 0.33, share: 0.30, glow: 0),
            Vent(name: "Cairo Sulcus", latitude: -81, longitude: 140, speed: 0.26, share: 0.24, glow: 0),
            Vent(name: "Alexandria Sulcus", latitude: -76, longitude: 110, speed: 0.22, share: 0.18, glow: 0)]
        case .triton: [
            Vent(name: "Hili", latitude: -57.0, longitude: 35.0, speed: 0.22, share: 0.30, glow: 0),
            Vent(name: "Mahilani", latitude: -50.5, longitude: 359.5, speed: 0.20, share: 0.26, glow: 0),
            Vent(name: "Kibu", latitude: -62.0, longitude: 112.0, speed: 0.18, share: 0.24, glow: 0),
            Vent(name: "Vodyanoy", latitude: -48.0, longitude: 210.0, speed: 0.17, share: 0.20, glow: 0)]
        default: []
        }
    }
    /// The moon's grains fly this many times faster than in life, because a real grain of Pele is up for ten minutes.
    public static let lapse = 60.0
}
