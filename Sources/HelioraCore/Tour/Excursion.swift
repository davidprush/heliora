import Foundation
import simd

/// A walk or a drive over the ground with a free camera. It never touches the ship or its flight, so recordings stay as they are.
public struct Excursion: Hashable, Sendable {
    public enum Mode: String, CaseIterable, Sendable {
        case walk, rover
        public var title: String { self == .walk ? "On foot" : "Rover" }
        /// Metres and metres a second.
        var eye: Double { self == .walk ? 1.75 : 2.7 }
        var speed: Double { self == .walk ? 2.2 : 17 }
        var grip: Double { self == .walk ? 5 : 1.3 }
        var turn: Double { self == .walk ? 1.5 : 0.85 }
    }
    public let body: BodyID
    public private(set) var mode: Mode
    /// Unit vector to the feet in the world's own axes, and the way north turned by the heading.
    public private(set) var place: Vec3
    /// Radians: the heading from north over east, and the look up or down.
    public private(set) var heading: Double, look = -0.02
    /// Metres a second along the heading and to the right.
    public private(set) var velocity = SIMD2<Double>.zero
    /// Height of the feet over the ground in metres, and its change.
    public private(set) var hop = 0.0, rise = 0.0
    /// Ground under the eye in km, followed softly over bumps.
    private var ground: Double
    /// Metres covered.
    public private(set) var travelled = 0.0

    public init?(_ id: BodyID, at d: Vec3, heading: Double, mode: Mode = .walk) {
        guard let g = GroundModel.of(id), g.field != nil else { return nil }
        body = id; self.mode = mode; place = d.normalizedOrZero; self.heading = heading; ground = Excursion.level(g, d.normalizedOrZero)
    }
    public mutating func choose(_ m: Mode) { mode = m }
    public mutating func turn(_ x: Double, _ y: Double) { heading = remainder(heading + x, 2 * .pi); look = (look + y).clamped(-1.2, 1.2) }
    /// A jump. Low gravity carries it far.
    public mutating func jump() { if mode == .walk, hop <= 0 { rise = 2.7 } }

    /// The sea is walked on at its surface, and a wheelbase smooths the ground.
    private static func level(_ g: GroundModel, _ d: Vec3) -> Double {
        let s = 2.2 / 1000 / g.body.radius, side = d.anyPerpendicular, across = d.cross(side)
        return [d, d + side * s, d - side * s, d + across * s, d - across * s].map { g.height($0.normalizedOrZero) }.reduce(0, +) / 5
    }
    private var axes: (forward: Vec3, right: Vec3) {
        let n = (Vec3(0, 0, 1) - place * place.z).normalizedOrZero, north = n == .zero ? Vec3(1, 0, 0) : n, east = north.cross(place)
        return (north * cos(heading) + east * sin(heading), east * cos(heading) - north * sin(heading))
    }

    /// Moves on for a frame. Drive and turn go from -1 to 1.
    public mutating func step(_ dt: Double, drive: SIMD2<Double>, turn t: Double = 0, fast: Bool = false) {
        guard dt > 0, let g = GroundModel.of(body) else { return }
        let dt = min(dt, 0.1), planet = Catalog.body(body)
        heading = remainder(heading + t * mode.turn * dt, 2 * .pi)
        var want = drive; let l = simd_length(want); if l > 1 { want /= l }
        if mode == .rover { want.y = 0 }
        want *= mode.speed * (fast ? 2.4 : 1)
        // Feet and wheels only push while they touch the ground.
        if hop <= 0 { velocity += (want - velocity) * (1 - exp(-mode.grip * dt)) }
        let (f, r) = axes, move = (f * velocity.x + r * velocity.y) * (dt / 1000 / planet.radius)
        travelled += simd_length(velocity) * dt
        place = (place + move).normalizedOrZero
        if hop > 0 || rise > 0 { rise -= planet.surfaceGravity * dt; hop += rise * dt; if hop <= 0 { hop = 0; rise = 0 } }
        let level = Excursion.level(g, place)
        ground += (level - ground) * (1 - exp(-(mode == .walk ? 9 : 6) * dt))
        ground = max(ground, level - 0.0004)
    }

    /// The eye in km from the core of the world and its view, both in the world's own axes. The rover leans with the slope.
    public var eye: (position: Vec3, forward: Vec3, up: Vec3) {
        let f = axes.forward, up = place
        var top = up
        if mode == .rover, let g = GroundModel.of(body) { top = (up * 0.45 + g.normal(place, spacing: 6) * 0.55).normalizedOrZero }
        let forward = (f * cos(look) + up * sin(look)).normalizedOrZero, bob = mode == .walk && hop <= 0 ? 0.03 * sin(travelled * 4.2) * min(1, simd_length(velocity)) : 0
        return (place * (Catalog.body(body).radius + ground + (mode.eye + hop + bob) / 1000), forward, top)
    }
    /// Way to a place over the ground in metres.
    public func distance(to d: Vec3) -> Double { acos(place.dot(d.normalizedOrZero).clamped(-1, 1)) * Catalog.body(body).radius * 1000 }
    public var speed: Double { simd_length(velocity) }
    public var point: SurfacePoint { SurfacePoint(place) }
    /// Compass heading in degrees.
    public var compass: Double { let d = heading.degrees; return d < 0 ? d + 360 : d }
}
