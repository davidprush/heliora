import Foundation
import simd

/// Runs the particle engine beside the picture. The live app never waits for it; measurements and stills do, so their times and pictures are complete.
public final class ParticleDesk: @unchecked Sendable {
    /// What a step cost and how many particles it moved.
    public struct Load: Sendable, Hashable { public var milliseconds = 0.0, particles = 0, steps = 0; public init() {} }

    private let lock = NSLock(), line = DispatchQueue(label: "heliora.particles", qos: .userInteractive)
    private var engineNow: any ParticleEngine
    private var frames: [ParticleKind: ParticleFrame] = [:], started: Set<ParticleKind> = [], busy: Set<ParticleKind> = [], loads: [ParticleKind: Double] = [:], recent: [ParticleKind: Date] = [:], count = 0
    /// Waits for each step.
    public var waits: Bool
    /// Steps run while the picture is drawn, as in the live app, and show one frame later. Unlike there, no step is ever left out. For measurements.
    public var runsAhead = false
    public var nonBlockingInit = false
    private var version = 0

    public init(engine: any ParticleEngine = CPUParticleEngine(), waits: Bool = true) { engineNow = engine; self.waits = waits }

    public var engine: any ParticleEngine {
        get { lock.lock(); defer { lock.unlock() }; return engineNow }
        set { lock.lock(); engineNow = newValue; frames = [:]; started = []; loads = [:]; version += 1; lock.unlock() }
    }
    /// The last finished step of a kind.
    public func frame(_ kind: ParticleKind) -> ParticleFrame? { lock.lock(); defer { lock.unlock() }; return frames[kind] }
    /// Kinds that moved in the last second.
    public var load: Load {
        lock.lock(); defer { lock.unlock() }
        let live = recent.filter { $0.value.timeIntervalSinceNow > -1 }.map(\.key)
        var l = Load(); l.milliseconds = live.reduce(0) { $0 + (loads[$1] ?? 0) }; l.particles = live.reduce(0) { $0 + $1.count }; l.steps = count
        return l
    }

    /// Starts a kind if needed and flies it on by the given steps. The state is only made for the first step.
    @discardableResult public func advance(_ kind: ParticleKind, _ laws: [ParticleLaw], start: @escaping @Sendable () -> ParticleState) -> ParticleFrame? {
        lock.lock()
        let engine = engineNow, isNew = started.insert(kind).inserted, mine = version
        let nonBlocking = !waits || (runsAhead && nonBlockingInit)
        if nonBlocking, busy.contains(kind), !isNew { let f = frames[kind]; lock.unlock(); return f }
        if nonBlocking { busy.insert(kind) }
        lock.unlock()
        let work = { [self] in
            let began = DispatchTime.now().uptimeNanoseconds
            var last: ParticleFrame?
            do {
                if isNew { try engine.reset(start()) }
                for l in laws { last = try engine.step(kind, l) }
            } catch { lock.lock(); if mine == version { started.remove(kind) }; lock.unlock() }
            let ms = Double(DispatchTime.now().uptimeNanoseconds - began) / 1e6 / Double(max(1, laws.count))
            lock.lock()
            if let last, mine == version { frames[kind] = last; count += laws.count; recent[kind] = Date(); if !isNew || waits { loads[kind] = (loads[kind] ?? ms) * 0.9 + ms * 0.1 } }
            if nonBlocking { busy.remove(kind) }
            lock.unlock()
        }
        if waits, runsAhead {
            if nonBlockingInit { let f = frame(kind); line.async(execute: work); return f }
            if !isNew { line.sync {}; let f = frame(kind); line.async(execute: work); return f }
        }
        if waits { line.sync(execute: work) } else { line.async(execute: work) }
        return frame(kind)
    }
    /// Forgets a kind, so that it starts afresh.
    public func clear(_ kind: ParticleKind) { lock.lock(); started.remove(kind); frames[kind] = nil; loads[kind] = nil; lock.unlock() }
}
