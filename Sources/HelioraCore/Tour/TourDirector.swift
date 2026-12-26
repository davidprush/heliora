import Foundation
import simd

/// The camera, the ship beside it and the clock at one moment of a tour.
public struct TourFrame: Sendable {
    public var time: SimulationTime
    /// The body that the camera is at, and its place relative to that body in km.
    public var anchor: BodyID, offset: Vec3
    /// Turns +x to the view and +z to the top of the picture.
    public var attitude: simd_quatd
    public var fieldOfView: Double
    /// The ship in camera axes: ahead, to the left and up, in km, and its own turn.
    public var ship: Vec3, shipAttitude: simd_quatd, throttle: Double

    public init(time: SimulationTime, anchor: BodyID, offset: Vec3, attitude: simd_quatd, fieldOfView: Double, ship: Vec3 = TourFrame.hidden, shipAttitude: simd_quatd = TourFrame.beside, throttle: Double = 0) {
        self.time = time; self.anchor = anchor; self.offset = offset; self.attitude = attitude; self.fieldOfView = fieldOfView; self.ship = ship; self.shipAttitude = shipAttitude; self.throttle = throttle
    }
    /// Places for the ship: out of sight behind the camera, and ahead of it to one side.
    public static let hidden = Vec3(-0.09, 0.10, -0.07), visible = Vec3(0.225, 0.084, -0.024)
    /// Nose ahead and to the right.
    public static let beside = simd_quatd.looking(along: Vec3(0.76, -0.60, 0.13), up: Vec3(-0.30, 0.05, 0.95))

    public var forward: Vec3 { attitude.act(Vec3(1, 0, 0)) }
    public var up: Vec3 { attitude.act(Vec3(0, 0, 1)) }
    public var isShipVisible: Bool { ship.x > 0.01 }
    public func position(in sky: EphemerisSnapshot) -> Vec3 { sky[anchor].position + offset }
}

/// Runs a tour: where it is, how it moves on, and what the crew can press. A plain value, so the same steps always give the same pictures.
public struct TourDirector: Sendable {
    public let tour: ShowcaseTour
    public private(set) var leg = 0
    /// Seconds since the leg began, with the flight to it.
    public private(set) var clock = 0.0
    public var isPaused = false
    public var loops = true
    /// Set when a tour without a loop has reached its end.
    public private(set) var isFinished = false
    /// Where the flight to this leg began.
    public private(set) var origin: TourFrame
    /// Pace of the clock where the flight began, in simulated seconds a second, and how bright the orbit lines were.
    private var originRate = 1.0, originGlow = 0.0

    /// Starts at the first stop, or glides there from the crew's own camera.
    public init(tour: ShowcaseTour = .standard, from start: TourFrame? = nil) {
        self.tour = tour
        origin = start ?? TourDirector.closing(tour.legs[tour.legs.count - 1])
        if start == nil { clock = tour.legs[0].transit; keep(tour.legs[tour.legs.count - 1]) }
    }

    public var stop: Int { tour.stopOfLeg[leg] }
    public var current: TourLeg { tour.legs[leg] }
    public var isTravelling: Bool { clock < current.transit }
    public var elapsed: Double { tour.starts[leg] + clock }
    public var remaining: Double { max(0, tour.duration - elapsed) }
    public var progress: Double { (elapsed / tour.duration).clamped(0, 1) }

    /// Strength of the planets' orbit lines, 0 to 1. They fade in and out during a flight.
    public var orbitGlow: Double { Ease.mix(originGlow, current.showsOrbits ? 1 : 0, Ease.quintic(clock / current.transit)) }
    private mutating func keep(_ l: TourLeg) { originRate = l.rate; originGlow = l.showsOrbits ? 1 : 0 }

    // MARK: Controls

    /// Moves the tour on by real seconds.
    public mutating func advance(by dt: Double) {
        guard !isPaused, !isFinished, dt > 0, dt.isFinite else { return }
        clock += dt
        while clock >= current.seconds {
            if leg == tour.legs.count - 1, !loops { clock = current.seconds; isFinished = true; return }
            let rest = clock - current.seconds
            origin = TourDirector.closing(current); keep(current)
            leg = (leg + 1) % tour.legs.count
            clock = rest
        }
    }
    public mutating func next() { go(to: (stop + 1) % tour.stops.count) }
    public mutating func previous() { go(to: (stop + tour.stops.count - 1) % tour.stops.count) }
    /// Glides from the present view to a stop. Pausing carries over.
    public mutating func go(to stop: Int) {
        guard tour.stops.indices.contains(stop) else { return }
        let pace = isTravelling ? Ease.mix(originRate, current.rate, Ease.quintic(clock / current.transit, from: 0.40, to: 0.60)) : current.rate, glow = orbitGlow
        origin = frame(); originRate = pace; originGlow = glow
        leg = tour.firstLeg(ofStop: stop); clock = 0; isFinished = false
    }
    /// Cuts to a leg with no flight, for still pictures. Share runs from 0 to 1 over the stay.
    public mutating func cut(toLeg i: Int, share: Double) {
        guard tour.legs.indices.contains(i) else { return }
        let before = tour.legs[(i + tour.legs.count - 1) % tour.legs.count]
        origin = TourDirector.closing(before); keep(before)
        leg = i; clock = current.transit + current.dwell * share.clamped(0, 1); isFinished = false
    }
    public mutating func cut(toStop i: Int, leg n: Int = 0, share: Double) { cut(toLeg: tour.firstLeg(ofStop: i) + n, share: share) }

    // MARK: Pictures

    private static func frame(_ leg: TourLeg, _ share: Double, at time: SimulationTime) -> TourFrame {
        let sky = EphemerisSnapshot(time: time), shot = leg.shot(share), v = shot.viewpoint(in: sky)
        return TourFrame(time: time, anchor: shot.anchor, offset: v.position - sky[shot.anchor].position, attitude: v.attitude, fieldOfView: v.fieldOfView, ship: leg.hasShip ? TourFrame.visible : TourFrame.hidden)
    }
    /// The last picture of a leg.
    static func closing(_ leg: TourLeg) -> TourFrame { frame(leg, 1, at: leg.arrival + leg.rate * leg.dwell) }

    /// The picture at this moment.
    public func frame() -> TourFrame {
        let l = current
        guard isTravelling else { return TourDirector.frame(l, (clock - l.transit) / l.dwell, at: l.arrival + l.rate * (clock - l.transit)) }
        let u = (clock / l.transit).clamped(0, 1), a = origin
        // Both ends keep their own pace. A gap between the dates closes far from either body, where nothing near can be seen to spin.
        let early = a.time + originRate * clock, late = l.arrival + l.rate * (clock - l.transit), time = early + (late - early) * Ease.quintic(u, from: 0.40, to: 0.60)
        let sky = EphemerisSnapshot(time: time)
        // Each end of the path is placed at its own date, measured from the body that both ends circle, so a gap between dates never swings the path.
        let family = Catalog.family(of: a.anchor).first?.id, host = family != nil && family == Catalog.family(of: l.from.anchor).first?.id ? family! : .sol
        let then = EphemerisSnapshot(time: early), soon = EphemerisSnapshot(time: late), b = TourDirector.frame(l, 0, at: late), goal = soon[b.anchor].position - soon[host].position
        let start = a.position(in: then) - then[host].position, end = b.position(in: soon) - soon[host].position, way = end - start, far = way.length, near = max(a.offset.length, 1), close = max(b.offset.length, 1)

        // Speed follows the distance to whichever body is nearer, so the ship leaves and arrives gently over many sizes of space.
        let w = Ease.quintic(u), q = exp(Ease.mix(log(near / (far + close)), log((far + near) / close), w)), gone = ((q * (far + close) - near) / (1 + q)).clamped(0, far), s = far > 0 ? gone / far : 0
        let dir = way.normalizedOrZero
        func aside(_ v: Vec3) -> Vec3 { let p = v - dir * v.dot(dir); return p.length > 0.05 * v.length ? p.normalizedOrZero : dir.anyPerpendicular }
        // Swings out around the bodies at both ends, and over the plane of the planets on long trips, clear of the Sun.
        let swing = aside(a.offset) * (2.2 * near * Ease.quintic(u, from: 0, to: 0.42) * (1 - s)) + aside(b.offset) * (2.2 * close * Ease.quintic(1 - u, from: 0, to: 0.42) * s)
        let over = Vec3(0, 0, 1) * (far > 0.05 * Astro.au ? 0.07 * far * 4 * s * (1 - s) : 0)
        // Measured from the nearer end, so no digits are lost.
        let place = (s < 0.5 ? start + way * s : end - way * (1 - s)) + swing + over

        // Every turn takes the same way round for the whole trip, measured against one fixed course, so no turn can flip half way.
        let course = TourDirector.near(.looking(along: way, up: Vec3(0, 0, 1)), a.attitude), ahead = TourDirector.near(simd_quatd(from: dir, to: (goal - place).normalizedOrZero) * course, course)
        let turned = TourDirector.sweep(a.attitude, ahead, Ease.quintic(u, from: 0, to: 0.46)), attitude = TourDirector.sweep(turned, TourDirector.near(b.attitude, course), Ease.quintic(u, from: 0.56, to: 1))
        let leave = Ease.quintic(u, from: 0, to: 0.40), arrive = Ease.quintic(u, from: 0.55, to: 1), home = s < 0.5 ? a.anchor : b.anchor
        // The ship stays in view when both ends show it.
        let middle = a.isShipVisible && b.isShipVisible ? TourFrame.visible : TourFrame.hidden
        let ship = a.ship + (middle - a.ship) * leave + (b.ship - middle) * arrive
        return TourFrame(time: time, anchor: home, offset: place + sky[host].position - sky[home].position, attitude: attitude, fieldOfView: Ease.mix(a.fieldOfView, b.fieldOfView, Ease.quintic(u)),
                         ship: ship, shipAttitude: TourDirector.turn(a.shipAttitude, b.shipAttitude, leave), throttle: ship.x > 0.01 ? 0.85 * Ease.quintic(u, from: 0, to: 0.2) * Ease.quintic(1 - u, from: 0, to: 0.2) : 0)
    }
    private static func turn(_ a: simd_quatd, _ b: simd_quatd, _ t: Double) -> simd_quatd { t <= 0 ? a : t >= 1 ? b : simd_slerp(a, b, t).normalized }
    /// The same turn, written with the sign that is nearer to another.
    private static func near(_ q: simd_quatd, _ other: simd_quatd) -> simd_quatd { simd_dot(q, other) < 0 ? simd_quatd(vector: -q.vector) : q }
    /// Turns from one to the other without choosing the shorter way, so the choice cannot change during a trip.
    private static func sweep(_ a: simd_quatd, _ b: simd_quatd, _ t: Double) -> simd_quatd {
        if t <= 0 { return a }; if t >= 1 { return b }
        let c = simd_dot(a, b).clamped(-1, 1)
        if c > 0.9999 { return simd_quatd(vector: a.vector + (b.vector - a.vector) * t).normalized }
        let w = acos(c), n = sin(w)
        guard n > 1e-6 else { return t < 0.5 ? a : b }
        return simd_quatd(vector: a.vector * (sin((1 - t) * w) / n) + b.vector * (sin(t * w) / n)).normalized
    }
}
