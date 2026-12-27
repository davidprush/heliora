import Foundation
import simd

/// Groups of free particles that are flown step by step. This is plain array physics; there is no model of any kind.
public enum ParticleKind: String, CaseIterable, Sendable {
    /// Boulders and shards of Saturn's rings around the camera, in metres.
    case ice
    /// Glowing grains torn off a ship that falls through air, in metres.
    case sparks
    /// Dust that a comet sheds, in thousands of km from its core.
    case dust
    /// Rocks of the asteroid belt on their own orbits, in astronomical units.
    case belt

    /// Whole memory pages for every array, so Metal can draw from the memory that MLX wrote.
    public var count: Int { switch self { case .ice: 12_288; case .sparks: 10_240; case .dust: 16_384; case .belt: 12_288 } }
    public var title: String { switch self { case .ice: "Ring ice"; case .sparks: "Entry sparks"; case .dust: "Comet dust"; case .belt: "Asteroid belt" } }
}

/// Everything about one step that is the same for all particles of a kind. Both solvers read it as sixteen numbers.
public struct ParticleLaw: Hashable, Sendable {
    /// Seconds of particle time, and the number of the step, which seeds the chance in it.
    public var dt: Float, step: UInt32
    /// Ice: how far the camera moved in the ring's axes, in metres. Sparks: direction of the air past the ship, in ship axes. Dust: direction away from the Sun.
    public var way = SIMD3<Float>.zero
    /// Ice: orbital rate in turns of a radian a second. Sparks: speed that the air gives. Dust: push of sunlight.
    public var rate: Float = 0
    /// Ice: half sizes of the box around the camera. Dust: how the orbit bends the tail.
    public var box = SIMD3<Float>(repeating: 1)
    /// Ice: height of the camera over the ring plane. Sparks and dust: share of particles that are let go.
    public var level: Float = 0
    /// Ice: how fast lumps mill about, in m/s.
    public var stir: Float = 0

    public init(dt: Float, step: UInt32) { self.dt = dt; self.step = step }
    public var numbers: [Float] { [dt, Float(step & 0xFF_FFFF), rate, level, way.x, way.y, way.z, stir, box.x, box.y, box.z, 0, 0, 0, 0, 0] }

    /// Ice in a box that moves with the camera. Ring time runs faster than real time, because real lumps drift only millimetres a second.
    public static let ringLapse = 60.0
    public static func ice(dt: Double, step: UInt32, orbitalRate: Double, moved: SIMD3<Float>, height: Double, box: SIMD3<Float>) -> ParticleLaw {
        var l = ParticleLaw(dt: Float(dt), step: step)
        l.way = moved; l.rate = Float(orbitalRate * ringLapse); l.level = Float(height); l.box = box; l.stir = 0.10
        return l
    }
}

/// Places, speeds and the fixed chance numbers of one kind.
public struct ParticleState: Sendable {
    public var kind: ParticleKind
    /// w: age from 0 to 1. Particles of age 1 are waiting. Ice keeps its turn there, and rocks of the belt their mean anomaly.
    public var places: [SIMD4<Float>], speeds: [SIMD4<Float>]
    public let seeds: [SIMD4<Float>]
    /// Where each spark leaves the hull, in ship metres.
    public fileprivate(set) var origins: [SIMD4<Float>]

    public init(_ kind: ParticleKind, box: SIMD3<Float> = SIMD3(260, 260, 7), orbitalRate: Double = 0, origins hull: [SIMD3<Float>] = []) {
        self.kind = kind
        var random = SeededRandom(seed: 0x4865_6C69 &+ UInt64(kind.count))
        func u() -> Float { Float(random.unit()) }
        seeds = (0..<kind.count).map { _ in SIMD4(u(), u(), u(), u()) }
        speeds = [SIMD4<Float>](repeating: .zero, count: kind.count)
        switch kind {
        case .ice:
            places = seeds.map { _ in SIMD4((u() * 2 - 1) * box.x, (u() * 2 - 1) * box.y, (u() + u() - 1) * box.z, 0) }
            let shear = Float(1.5 * orbitalRate * ParticleLaw.ringLapse)
            speeds = places.map { SIMD4(0, -shear * $0.x, 0, 0) }
            origins = [SIMD4<Float>](repeating: .zero, count: kind.count)
        case .sparks:
            places = seeds.map { SIMD4(0, 0, 0, 1 + $0.x) }
            origins = seeds.indices.map { hull.isEmpty ? .zero : SIMD4(hull[Int(UInt64($0) &* 2_654_435_761 % UInt64(hull.count))], 0) }
        case .dust, .belt:
            places = seeds.map { SIMD4(0, 0, 0, 1 + $0.x) }
            origins = [SIMD4<Float>](repeating: .zero, count: kind.count)
        }
    }
}

extension ParticleState {
    /// The belt on a date. Speeds and origins hold the axes of each orbit; their last numbers are eccentricity and daily motion.
    public static func belt(at time: SimulationTime) -> ParticleState {
        var s = ParticleState(.belt)
        let b = AsteroidBelt(count: s.kind.count, seed: 2550).batch, m = b.anomalies(at: time.seconds)
        s.places = m.map { SIMD4(0, 0, 0, $0) }
        s.speeds = b.axisP.indices.map { SIMD4(b.axisP[$0], b.eccentricity[$0]) }
        s.origins = b.axisQ.indices.map { SIMD4(b.axisQ[$0], Float(b.meanMotion[$0] * Astro.day)) }
        return s
    }
}

/// The arrays of a finished step. Whoever holds the frame keeps the memory behind it alive.
public final class ParticleFrame: @unchecked Sendable {
    public let kind: ParticleKind, count: Int
    public let places: UnsafeRawPointer, speeds: UnsafeRawPointer
    /// Metal buffers over the same memory when the step ran on the graphics chip.
    public let sharedPlaces: AnyObject?, sharedSpeeds: AnyObject?
    private let owner: Any
    public init(kind: ParticleKind, count: Int, places: UnsafeRawPointer, speeds: UnsafeRawPointer, sharedPlaces: AnyObject? = nil, sharedSpeeds: AnyObject? = nil, owner: Any) {
        self.kind = kind; self.count = count; self.places = places; self.speeds = speeds; self.sharedPlaces = sharedPlaces; self.sharedSpeeds = sharedSpeeds; self.owner = owner
    }
    public var isShared: Bool { sharedPlaces != nil }
    public func place(_ i: Int) -> SIMD4<Float> { places.load(fromByteOffset: i * 16, as: SIMD4<Float>.self) }
    public func speed(_ i: Int) -> SIMD4<Float> { speeds.load(fromByteOffset: i * 16, as: SIMD4<Float>.self) }
}

/// Flies particles. The Swift solver and the MLX solver follow the same rules in single precision.
public protocol ParticleEngine: AnyObject, Sendable {
    var name: String { get }
    var usesGPU: Bool { get }
    /// Starts a kind afresh.
    func reset(_ state: ParticleState) throws
    /// Runs one step to its end and returns its arrays.
    func step(_ kind: ParticleKind, _ law: ParticleLaw) throws -> ParticleFrame
}

public enum ParticleFailure: Error { case notStarted }

/// Plain Swift solver, spread over four cores.
public final class CPUParticleEngine: ParticleEngine, @unchecked Sendable {
    private final class Store {
        let places, speeds: UnsafeMutablePointer<SIMD4<Float>>
        init(_ n: Int) { places = .allocate(capacity: n); speeds = .allocate(capacity: n) }
        deinit { places.deallocate(); speeds.deallocate() }
    }
    public let name = "Swift CPU", usesGPU = false
    private let lock = NSLock()
    private var states: [ParticleKind: (state: ParticleState, store: Store)] = [:]
    public init() {}

    public func reset(_ state: ParticleState) {
        lock.lock(); defer { lock.unlock() }
        let s = Store(state.kind.count)
        for i in 0..<state.kind.count { (s.places + i).initialize(to: state.places[i]); (s.speeds + i).initialize(to: state.speeds[i]) }
        states[state.kind] = (state, s)
    }

    public func step(_ kind: ParticleKind, _ law: ParticleLaw) throws -> ParticleFrame {
        lock.lock(); defer { lock.unlock() }
        guard let now = states[kind] else { throw ParticleFailure.notStarted }
        let n = kind.count, out = Store(n), parts = 4, seeds = now.state.seeds, origins = now.state.origins
        nonisolated(unsafe) let from = now.store, to = out
        DispatchQueue.concurrentPerform(iterations: parts) { part in
            seeds.withUnsafeBufferPointer { seeds in origins.withUnsafeBufferPointer { origins in
                for i in n * part / parts..<n * (part + 1) / parts {
                    var p = from.places[i], v = from.speeds[i]
                    switch kind {
                    case .ice: ParticleRules.ice(&p, &v, seeds[i], UInt32(i), law)
                    case .sparks: ParticleRules.sparks(&p, &v, seeds[i], origins[i], UInt32(i), law)
                    case .dust: ParticleRules.dust(&p, &v, seeds[i], UInt32(i), law)
                    case .belt: ParticleRules.belt(&p, v, origins[i], law)
                    }
                    (to.places + i).initialize(to: p); (to.speeds + i).initialize(to: v)
                }
            } }
        }
        states[kind] = (now.state, out)
        return ParticleFrame(kind: kind, count: n, places: UnsafeRawPointer(out.places), speeds: UnsafeRawPointer(out.speeds), owner: out)
    }
}

/// The rules themselves. ParticleKernels in HelioraMLX holds the same ones for the graphics chip, so a change here needs one there.
enum ParticleRules {
    /// Three chance numbers from -1 to 1 for a particle and a step. Whole-number arithmetic gives the same ones on every chip.
    static func chance(_ i: UInt32, _ step: UInt32) -> SIMD3<Float> {
        func mix(_ x: UInt32) -> UInt32 { var h = x; h ^= h >> 16; h = h &* 0x7FEB_352D; h ^= h >> 15; h = h &* 0x846C_A68B; h ^= h >> 16; return h }
        let a = mix(i &* 0x9E37_79B1 &+ step &* 0x85EB_CA77), b = mix(a &+ 0x9E37_79B9), c = mix(b &+ 0x9E37_79B9)
        func f(_ u: UInt32) -> Float { Float(u >> 8) / 8_388_608 - 1 }
        return SIMD3(f(a), f(b), f(c))
    }

    /// Hill's equations for a small box on a round orbit: x points away from the planet, y along the orbit and z out of the ring plane. Soft collisions pull each lump to the flow around it.
    static func ice(_ p: inout SIMD4<Float>, _ v: inout SIMD4<Float>, _ seed: SIMD4<Float>, _ i: UInt32, _ l: ParticleLaw) {
        let W = l.rate, dt = l.dt, shear = 1.5 * W
        p.x -= l.way.x; p.y -= l.way.y; p.z -= l.way.z; v.y += shear * l.way.x
        let up = p.z + l.level
        v.x += (2 * W * v.y + 3 * W * W * p.x) * dt; v.y -= 2 * W * v.x * dt; v.z -= 13 * W * W * up * dt
        let rub = min(1.6 * W * dt, 0.5), kick = l.stir * (2 * rub).squareRoot(), g = chance(i, l.step)
        v.x += -v.x * rub + g.x * kick; v.y += -(v.y + shear * p.x) * rub + g.y * kick; v.z += -v.z * rub + g.z * kick * 0.4
        p.x += v.x * dt; p.y += v.y * dt; p.z += v.z * dt
        // Whoever leaves the box comes back on the other side, in the flow that runs there.
        let wide = 2 * l.box.x, long = 2 * l.box.y
        let k = (p.x / wide + 0.5).rounded(.down); p.x -= k * wide; v.y += k * shear * wide
        p.y -= (p.y / long + 0.5).rounded(.down) * long
        p.w += dt * (0.12 + 0.5 * seed.x * seed.x)       // the turn of a tumbling lump
        if p.w > 6.283_185_5 { p.w -= 6.283_185_5 }
    }

    /// Grains leave the hull, are swept up by the air and burn out.
    static func sparks(_ p: inout SIMD4<Float>, _ v: inout SIMD4<Float>, _ seed: SIMD4<Float>, _ origin: SIMD4<Float>, _ i: UInt32, _ l: ParticleLaw) {
        let dt = l.dt, life = 0.28 + 0.95 * seed.x * seed.x
        p.w += dt / life
        let g = chance(i, l.step)
        if p.w >= 1 {
            // Only the side that meets the air sheds grains.
            guard seed.w < l.level else { p.w = 1.5; return }
            let late = (p.w - 1).truncatingRemainder(dividingBy: 1) * life
            v = SIMD4(l.way * (14 + 30 * seed.y) + g * 7, 0)
            p = SIMD4(SIMD3(origin.x, origin.y, origin.z) + l.way * (l.rate * 0.02 * late), late / life)
        }
        let pull = min((1.1 + 3.4 * seed.z) * dt, 1), rough = 26 * dt.squareRoot()
        v.x += (l.way.x * l.rate - v.x) * pull + g.x * rough; v.y += (l.way.y * l.rate - v.y) * pull + g.y * rough; v.z += (l.way.z * l.rate - v.z) * pull + g.z * rough
        p.x += v.x * dt; p.y += v.y * dt; p.z += v.z * dt
    }

    /// Dust drifts off the core and sunlight pushes it into a tail. Small grains feel the push most.
    static func dust(_ p: inout SIMD4<Float>, _ v: inout SIMD4<Float>, _ seed: SIMD4<Float>, _ i: UInt32, _ l: ParticleLaw) {
        let dt = l.dt, life = 5 + 9 * seed.x
        p.w += dt / life
        if p.w >= 1 {
            guard seed.w < l.level else { p.w = 1.5; return }
            let late = (p.w - 1).truncatingRemainder(dividingBy: 1), g = chance(i, l.step), s = max((g * g).sum(), 1e-3).squareRoot()
            v = SIMD4(g / s * (0.6 + 1.5 * seed.y) + l.way * 0.4, 0); p = SIMD4(0, 0, 0, late)
        }
        let push = l.rate * (0.15 + 1.35 * seed.z * seed.z)
        v.x += (l.way.x * push + l.box.x * push * p.w) * dt; v.y += (l.way.y * push + l.box.y * push * p.w) * dt; v.z += (l.way.z * push + l.box.z * push * p.w) * dt
        p.x += v.x * dt; p.y += v.y * dt; p.z += v.z * dt
    }

    /// Kepler's equation by Newton's method, once for every rock and step.
    static func belt(_ p: inout SIMD4<Float>, _ axisP: SIMD4<Float>, _ axisQ: SIMD4<Float>, _ l: ParticleLaw) {
        let turn = p.w + axisQ.w * l.dt, m = turn - (turn / 6.283_185_5).rounded() * 6.283_185_5, e = axisP.w
        var E = m + e * sin(m)
        for _ in 0..<5 { E -= (E - e * sin(E) - m) / (1 - e * cos(E)) }
        p = (cos(E) - e) * axisP + sin(E) * axisQ; p.w = m
    }
}
