import Foundation
import simd

public enum SensorSource: String, Codable, CaseIterable, Sendable {
    case infrared, radar, lidar, transponder
    public var title: String { self == .infrared ? "Infrared" : self == .transponder ? "Transponder" : rawValue.capitalized }
}

public enum TrackStatus: String, Codable, Sendable {
    /// Seen but not yet firm, firm, held by radar or lidar, and carried forward without being seen.
    case tentative, tracking, locked, coasting
    public var title: String { rawValue.capitalized }
}

/// Finds contacts, keeps tracks and works out how visible the ship itself is.
public struct SensorSuite: Codable, Hashable, Sendable {
    public var radarOn = false
    public var lidarOn = false
    public private(set) var tracks: [SensorTrack] = []
    /// Sensor scans so far. It seeds the measurement noise, so the same flight always measures the same errors.
    public private(set) var scans: UInt64 = 0
    /// Zero means that a scan is due at once.
    private var nextScan = SimulationTime(seconds: 0)
    public init() {}

    /// Weakest infrared flux that can be seen, in watts per square metre.
    public static let infraredFloor = 1.0e-12
    public static let radarReach = 14_000.0, lidarReach = 9000.0
    public static let transponderReach = 12 * Astro.au
    public static let radarHeat = 7.0e6, lidarHeat = 3.0e6
    public static let scanInterval = 1.0
    /// The Sun blinds the infrared sensor inside the first angle and weakens it out to the second, in radians.
    public static let glareInner = 0.05, glareOuter = 0.16
    public static let speedOfLight = 299_792.458

    public var heat: Double { (radarOn ? SensorSuite.radarHeat : 0) + (lidarOn ? SensorSuite.lidarHeat : 0) }
    public var isActive: Bool { radarOn || lidarOn }

    // MARK: Ranges

    /// Kilometres at which a source of this many watts can be seen in infrared.
    public static func infraredRange(watts: Double, sensitivity: Double = 1) -> Double { sqrt(max(0, watts) * max(0, sensitivity) / (4 * .pi * infraredFloor)) / 1000 }
    /// Radar follows the fourth-root law. The reach is quoted for 100 square metres.
    public static func radarRange(crossSection: Double, sensitivity: Double = 1) -> Double { radarReach * pow(max(0, crossSection * sensitivity) / 100, 0.25) }
    public static func lidarRange(crossSection: Double, sensitivity: Double = 1) -> Double { lidarReach * pow(max(0, crossSection * sensitivity) / 100, 0.25) }
    /// Kilometres at which an equal sensor would see this ship. Active radar can be heard much farther away than it can see.
    public func exposure(signature: Double) -> Double { max(SensorSuite.infraredRange(watts: signature), radarOn ? 900_000 : 0, lidarOn ? 260_000 : 0) }

    /// The body that blocks the line between two heliocentric points, if any.
    public static func occluder(from a: Vec3, to b: Vec3, bodies: EphemerisSnapshot) -> BodyID? {
        let d = b - a, l2 = d.lengthSquared
        guard l2 > 0 else { return nil }
        for (i, body) in Catalog.bodies.enumerated() {
            let c = bodies.states[i].position, t = ((c - a).dot(d) / l2).clamped(0, 1)
            if (a + d * t - c).lengthSquared < body.radius * body.radius { return body.id }
        }
        return nil
    }
    /// How well infrared works in a direction: 0 when it looks into the Sun, 1 well away from it.
    public static func glare(observer: Vec3, target: Vec3) -> Double {
        let sun = (-observer).normalizedOrZero, d = (target - observer).normalizedOrZero
        let angle = atan2(sun.cross(d).length, sun.dot(d))
        return ((angle - glareInner) / (glareOuter - glareInner)).clamped(0, 1)
    }

    // MARK: Tracking

    /// Carries tracks to the present and measures again when a scan is due. Returns what changed.
    public mutating func step(to time: SimulationTime, since last: SimulationTime, observer: StateVector, contacts: [Contact], bodies: EphemerisSnapshot, sensitivity: Double, delayed: Bool) -> [SimulationEvent] {
        for i in tracks.indices { tracks[i] = SensorSuite.coast(tracks[i], to: time) }
        guard nextScan.seconds == 0 || time >= nextScan else { return [] }
        nextScan = time + SensorSuite.scanInterval
        scans += 1
        var events: [SimulationEvent] = [], seen = Set<UUID>()
        for (index, contact) in contacts.enumerated() {
            var truth = contact.state(at: time)
            var range = (truth.position - observer.position).length
            let delay = range / SensorSuite.speedOfLight
            if delayed {
                // The light left earlier. The ship's own motion is taken out, as any navigator would.
                truth = contact.state(at: time + -delay)
                truth.position += observer.velocity * delay
                range = (truth.position - observer.position).length
            }
            guard let source = SensorSuite.best(contact, range: range, observer: observer.position, target: truth.position, radar: radarOn, lidar: lidarOn, sensitivity: sensitivity),
                  SensorSuite.occluder(from: observer.position, to: truth.position, bodies: bodies) == nil else { continue }
            seen.insert(contact.id)
            var noise = SeededRandom(seed: scans &* 0x9E37_79B9 &+ UInt64(index) &* 0x1_0000_01B3 &+ 77)
            // With light delay on, the contact has moved on since the light left it.
            let drift = delayed ? (truth.velocity - observer.velocity).length * delay : 0
            if let i = tracks.firstIndex(where: { $0.id == contact.id }) {
                let before = tracks[i].status
                tracks[i].fuse(truth, contact: contact, source: source, observer: observer, noise: &noise, drift: drift, delay: delay, at: time)
                if tracks[i].status == .locked, before != .locked { events.append(.trackLocked(contact.id)) }
            } else {
                tracks.append(SensorTrack(truth, contact: contact, source: source, observer: observer, noise: &noise, drift: drift, delay: delay, at: time))
                events.append(.trackAcquired(contact.id))
            }
        }
        let patience = max(90, 3 * (time - last))
        for i in tracks.indices where !seen.contains(tracks[i].id) { tracks[i].miss() }
        for t in tracks where !seen.contains(t.id) && time - t.lastSeen > patience { events.append(.trackLost(t.id)) }
        tracks.removeAll { !seen.contains($0.id) && time - $0.lastSeen > patience }
        return events
    }

    /// The most exact sensor that can see a contact now.
    static func best(_ c: Contact, range: Double, observer: Vec3, target: Vec3, radar: Bool, lidar: Bool, sensitivity: Double) -> SensorSource? {
        guard sensitivity > 0 else { return nil }
        if lidar, range < lidarRange(crossSection: c.crossSection, sensitivity: sensitivity) { return .lidar }
        if radar, range < radarRange(crossSection: c.crossSection, sensitivity: sensitivity) { return .radar }
        if c.hasTransponder, !c.isDisabled, range < transponderReach * sqrt(sensitivity) { return .transponder }
        return range < infraredRange(watts: c.thermalSignature, sensitivity: sensitivity * glare(observer: observer, target: target)) ? .infrared : nil
    }

    /// Moves a track along the conic its estimate describes, and widens its error.
    static func coast(_ t: SensorTrack, to time: SimulationTime) -> SensorTrack {
        let dt = time - t.observed
        guard dt > 0 else { return t }
        var next = t
        let start = Ephemeris.state(of: t.reference, at: t.observed), end = Ephemeris.state(of: t.reference, at: time)
        next.state = end + Kepler.propagate(t.state - start, mu: Catalog.body(t.reference).mu, seconds: dt)
        next.rangeError += t.speedError * dt + 1e-6 * dt * dt / 2
        next.crossError += t.speedError * dt + 1e-6 * dt * dt / 2
        next.uncertainty = (next.rangeError * next.rangeError + next.crossError * next.crossError).squareRoot()
        next.observed = time
        return next
    }

    mutating func forget(_ id: UUID) { tracks.removeAll { $0.id == id } }
    mutating func clear() { tracks = []; nextScan = SimulationTime(seconds: 0) }
}

extension SensorTrack {
    /// One-sigma errors of a single look: range and cross-range in km, speed in km/s, and the best share that repeated looks reach.
    static func errors(_ s: SensorSource, range r: Double) -> (range: Double, cross: Double, speed: Double, floor: Double) {
        switch s {
        case .infrared: (r * 0.04, r * 4e-5, 0.05, 0.15)
        case .transponder: (0.4 + r * 1e-6, 0.4 + r * 2e-6, 0.004, 0.3)
        case .radar: (0.012 + r * 2e-7, 0.010 + r * 1.2e-5, 0.002, 0.35)
        case .lidar: (0.003 + r * 1e-7, 0.003 + r * 2e-6, 0.000_5, 0.4)
        }
    }
    private static func normal(_ r: inout SeededRandom) -> Double { (-2 * log(max(r.unit(), 1e-300))).squareRoot() * cos(2 * .pi * r.unit()) }

    private static func look(_ truth: StateVector, _ s: SensorSource, _ observer: StateVector, _ noise: inout SeededRandom) -> StateVector {
        let line = truth.position - observer.position, r = line.length, along = line.normalizedOrZero, side = along.anyPerpendicular, up = along.cross(side), e = errors(s, range: r)
        let deep = along * (normal(&noise) * e.range), wide = side * (normal(&noise) * e.cross), high = up * (normal(&noise) * e.cross)
        let slip = Vec3(normal(&noise), normal(&noise), normal(&noise)) * e.speed
        return StateVector(position: truth.position + deep + wide + high, velocity: truth.velocity + slip)
    }

    init(_ truth: StateVector, contact: Contact, source: SensorSource, observer: StateVector, noise: inout SeededRandom, drift: Double, delay: Double, at time: SimulationTime) {
        let e = SensorTrack.errors(source, range: (truth.position - observer.position).length)
        self.init(id: contact.id, state: SensorTrack.look(truth, source, observer, &noise), observed: time, uncertainty: (e.range * e.range + e.cross * e.cross).squareRoot() + drift)
        reference = contact.reference
        rangeError = e.range + drift; crossError = e.cross + drift; speedError = e.speed
        self.source = source; lastSeen = time; lightDelay = delay
        confidence = 0.15
        identify(contact)
    }

    /// Blends a new look into the estimate by the weight of its error.
    mutating func fuse(_ truth: StateVector, contact: Contact, source: SensorSource, observer: StateVector, noise: inout SeededRandom, drift: Double, delay: Double, at time: SimulationTime) {
        let z = SensorTrack.look(truth, source, observer, &noise), r = (truth.position - observer.position).length, e = SensorTrack.errors(source, range: r)
        let along = (state.position - observer.position).normalizedOrZero, miss = z.position - state.position
        func gain(_ mine: Double, _ look: Double) -> Double { mine * mine / max(mine * mine + look * look, 1e-30) }
        let kr = gain(rangeError, e.range), kc = gain(crossError, e.cross), kv = gain(speedError, e.speed), depth = miss.dot(along)
        let deep = along * (depth * kr), wide = (miss - along * depth) * kc
        state.position += deep + wide
        state.velocity += (z.velocity - state.velocity) * kv
        rangeError = max(rangeError * (1 - kr).squareRoot(), e.range * e.floor) + drift
        crossError = max(crossError * (1 - kc).squareRoot(), e.cross * e.floor) + drift
        speedError = max(speedError * (1 - kv).squareRoot(), e.speed * e.floor)
        uncertainty = (rangeError * rangeError + crossError * crossError).squareRoot()
        self.source = source; lastSeen = time; lightDelay = delay
        let rate: Double, most: Double
        switch source {
        case .infrared: rate = 0.10; most = 0.72
        case .transponder: rate = 0.50; most = 0.90
        case .radar: rate = 0.28; most = 0.97
        case .lidar: rate = 0.40; most = 0.99
        }
        confidence += (most - confidence) * rate
        status = confidence < 0.4 ? .tentative : (source == .radar || source == .lidar) && confidence > 0.85 ? .locked : .tracking
        identify(contact)
    }

    mutating func miss() { status = .coasting; confidence *= 0.97 }

    /// What the sensors can say about a contact depends on how well it is seen.
    private mutating func identify(_ c: Contact) {
        isDisabled = c.isDisabled && confidence > 0.4
        guard source == .transponder || confidence > 0.55 else { return }
        kind = c.kind; name = c.name; classification = c.allegiance
    }
}
