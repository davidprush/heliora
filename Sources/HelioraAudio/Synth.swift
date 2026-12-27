import Foundation

/// Levels that the simulation sets and the audio thread reads. Each one glides, so changes never click.
public struct SoundLevels: Hashable, Sendable {
    /// 0 to 1.
    public var throttle: Float = 0
    public var thrusters: Float = 0
    /// Closeness of the nearest body, 0 to 1.
    public var proximity: Float = 0
    /// Radiator load, 0 to 1.
    public var heat: Float = 0
    /// Radiator motors, 0 to 1.
    public var servo: Float = 0
    /// Push of the air on the hull, 0 to 1, and the glow of entry, 0 to 1. Both are zero without air.
    public var wind: Float = 0
    public var entry: Float = 0
    /// Shudder close to the speed of sound, 0 to 1.
    public var buffet: Float = 0
    /// Surface rover drive speed normalized 0 to 1.
    public var roverSpeed: Float = 0
    public init(throttle: Float = 0, thrusters: Float = 0, proximity: Float = 0, heat: Float = 0, servo: Float = 0, wind: Float = 0, entry: Float = 0, buffet: Float = 0, roverSpeed: Float = 0) {
        self.throttle = throttle; self.thrusters = thrusters; self.proximity = proximity; self.heat = heat; self.servo = servo; self.wind = wind; self.entry = entry; self.buffet = buffet; self.roverSpeed = roverSpeed
    }
}

/// Every sound in Heliora is computed here from oscillators and noise. There are no recordings.
public protocol Voice: AnyObject {
    /// Writes mono samples.
    func render(into out: UnsafeMutableBufferPointer<Float>, sampleRate: Float, levels: SoundLevels)
}

struct NoiseSource {
    private var state: UInt32
    init(seed: UInt32) { state = seed | 1 }
    mutating func next() -> Float {
        state ^= state << 13; state ^= state >> 17; state ^= state << 5
        return Float(Int32(bitPattern: state)) / Float(Int32.max)
    }
}

/// State-variable filter, stable up to a quarter of the sample rate.
struct Filter {
    private var low: Float = 0, band: Float = 0
    mutating func step(_ x: Float, cutoff: Float, rate: Float, resonance q: Float = 0.8) -> (low: Float, band: Float) {
        let f = 2 * sin(Float.pi * min(cutoff, rate * 0.16) / rate)
        low += f * band
        band += f * (x - low - q * band)
        return (low, band)
    }
}

/// D-He³ torch: sub-bass rumble, plasma roar and the hum of the magnetic nozzle.
public final class TorchVoice: Voice {
    private var noise = NoiseSource(seed: 91), rumble = Filter(), roar = Filter(), level: Float = 0
    private var phases = [Float](repeating: 0, count: 5), flutter: Float = 0
    public init() {}
    public func render(into out: UnsafeMutableBufferPointer<Float>, sampleRate: Float, levels: SoundLevels) {
        let glide = 1 - exp(-1 / (0.16 * sampleRate)), target = min(1, max(0, levels.throttle))
        for i in out.indices {
            level += (target - level) * glide
            guard level > 1e-5 else { out[i] = 0; continue }
            let n = noise.next(), base = 36 + 26 * level
            let low = rumble.step(n, cutoff: 60 + 70 * level, rate: sampleRate, resonance: 0.5).low
            let mid = roar.step(n, cutoff: 260 + 900 * level, rate: sampleRate, resonance: 1.1).band
            var hum: Float = 0
            for (k, ratio) in [Float(1), 2.005, 3.01, 5.02, 8.03].enumerated() {
                phases[k] += base * ratio / sampleRate
                if phases[k] >= 1 { phases[k] -= 1 }
                hum += sin(2 * .pi * phases[k]) * [0.55, 0.30, 0.16, 0.07, 0.04][k]
            }
            flutter += 5.3 / sampleRate
            if flutter >= 1 { flutter -= 1 }
            let shake = 1 + 0.10 * sin(2 * .pi * flutter)
            out[i] = tanh((low * 2.6 + mid * 0.30 * level + hum * 0.42) * shake) * (0.25 + 0.75 * level) * min(1, level * 12) * 0.7
        }
    }
}

/// Cold-gas thrusters: a short hiss with a sharp front.
public final class ThrusterVoice: Voice {
    private var noise = NoiseSource(seed: 7), filter = Filter(), level: Float = 0, snap: Float = 0
    public init() {}
    public func render(into out: UnsafeMutableBufferPointer<Float>, sampleRate: Float, levels: SoundLevels) {
        let target = min(1, max(0, levels.thrusters))
        let up = 1 - exp(-1 / (0.006 * sampleRate)), down = 1 - exp(-1 / (0.075 * sampleRate)), fall = exp(-1 / (0.03 * sampleRate))
        if target > level + 0.3 { snap = 1 }
        for i in out.indices {
            level += (target - level) * (target > level ? up : down)
            snap *= fall
            let f = filter.step(noise.next(), cutoff: 1500 + 1700 * level + 1600 * snap, rate: sampleRate, resonance: 0.7)
            out[i] = level < 1e-5 ? 0 : (f.band * 0.42 + f.low * 0.10) * level * (1 + 0.8 * snap) * 0.5
        }
    }
}

/// Cabin air, a slow evolving pad, and a low tone that rises near a planet.
public final class CabinVoice: Voice {
    private var noise = NoiseSource(seed: 23), air = Filter(), clock: Double = 0, near: Float = 0, hot: Float = 0
    private var phases = [Double](repeating: 0, count: 7)
    public init() {}
    public func render(into out: UnsafeMutableBufferPointer<Float>, sampleRate: Float, levels: SoundLevels) {
        let glide = 1 - exp(-1 / (1.2 * sampleRate)), rate = Double(sampleRate)
        // An open fifth with a ninth: D, A, D, E, A.
        let notes: [Double] = [73.42, 110.0, 146.83, 164.81, 220.0]
        for i in out.indices {
            near += (min(1, max(0, levels.proximity)) - near) * glide
            hot += (min(1, max(0, levels.heat)) - hot) * glide
            clock += 1 / rate
            var pad: Float = 0
            for k in 0..<5 {
                phases[k] += notes[k] * (1 + 0.0012 * sin(clock * (0.11 + 0.05 * Double(k)))) / rate
                phases[k] -= phases[k].rounded(.down)
                let swell = Float(0.5 + 0.5 * sin(clock * (0.07 + 0.031 * Double(k)) + Double(k) * 1.9))
                pad += Float(sin(2 * .pi * phases[k])) * swell * [0.30, 0.22, 0.16, 0.10, 0.07][k]
            }
            phases[5] += (48 + 22 * Double(near)) / rate; phases[5] -= phases[5].rounded(.down)
            phases[6] += (96.6 + 44 * Double(near)) / rate; phases[6] -= phases[6].rounded(.down)
            let gravity = Float(sin(2 * .pi * phases[5]) + 0.4 * sin(2 * .pi * phases[6])) * near * near * 0.20
            let vent = air.step(noise.next(), cutoff: 420 + 500 * hot, rate: sampleRate, resonance: 1).low * (0.05 + 0.06 * hot)
            out[i] = (pad * 0.20 + gravity + vent) * 0.8
        }
    }
}

public enum Chime: String, CaseIterable, Sendable {
    case targetLock, nodePlanned, burnStart, burnComplete, sphereChange, arrival, warning, click
    case heatWarning, heatCritical, heatShutdown, heatRestored, hullAlert, sealed, repaired, contact, contactLock, contactLost, targetDown, refused, page, dockingLatch, spectralScan
    /// Notes as frequency, start time and length.
    var notes: [(pitch: Float, start: Float, length: Float)] {
        switch self {
        case .targetLock: [(880, 0, 0.18), (1318.5, 0.07, 0.30)]
        case .nodePlanned: [(659.3, 0, 0.20), (987.8, 0.09, 0.34)]
        case .burnStart: [(440, 0, 0.16), (440, 0.18, 0.16), (880, 0.36, 0.42)]
        case .burnComplete: [(987.8, 0, 0.22), (783.99, 0.12, 0.22), (1174.7, 0.24, 0.55)]
        case .sphereChange: [(293.7, 0, 0.7), (440, 0.10, 0.8), (659.3, 0.20, 0.9)]
        case .arrival: [(587.3, 0, 0.5), (739.99, 0.12, 0.5), (880, 0.24, 0.6), (1174.7, 0.36, 1.1)]
        case .warning: [(622.3, 0, 0.16), (466.2, 0.18, 0.16), (622.3, 0.36, 0.16), (466.2, 0.54, 0.22)]
        case .click: [(1760, 0, 0.05)]
        // Heat: rising pairs that tighten as it gets worse, then a long fall when the drive drops out.
        case .heatWarning: [(523.3, 0, 0.22), (554.4, 0.20, 0.34)]
        case .heatCritical: [(698.5, 0, 0.13), (740, 0.12, 0.13), (698.5, 0.30, 0.13), (740, 0.42, 0.13), (830.6, 0.60, 0.30)]
        case .heatShutdown: [(622.3, 0, 0.30), (466.2, 0.22, 0.34), (311.1, 0.46, 0.44), (207.7, 0.74, 0.90)]
        case .heatRestored: [(392, 0, 0.26), (587.3, 0.14, 0.50)]
        // Damage: a hollow tritone. Sealing and repair answer it with a fifth and a full chord.
        case .hullAlert: [(311.1, 0, 0.22), (440, 0, 0.22), (311.1, 0.26, 0.22), (440, 0.26, 0.22), (311.1, 0.52, 0.42)]
        case .sealed: [(246.9, 0, 0.16), (370, 0.10, 0.28)]
        case .repaired: [(523.3, 0, 0.26), (659.3, 0.10, 0.30), (784, 0.20, 0.55)]
        // Sensors: one soft ping, a fast double for a lock, a falling sigh for a loss.
        case .contact: [(1046.5, 0, 0.42)]
        case .contactLock: [(1318.5, 0, 0.09), (1318.5, 0.11, 0.09), (1760, 0.22, 0.36)]
        case .contactLost: [(880, 0, 0.20), (659.3, 0.16, 0.42)]
        case .targetDown: [(440, 0, 0.24), (554.4, 0.12, 0.26), (659.3, 0.24, 0.30), (880, 0.36, 0.80)]
        // A screen that turns its page: two short, quiet steps up.
        case .page: [(1174.7, 0, 0.05), (1568, 0.045, 0.09)]
        case .refused: [(207.7, 0, 0.10), (196, 0.12, 0.18)]
        case .dockingLatch: [(185.0, 0, 0.12), (370.0, 0.08, 0.18), (554.4, 0.18, 0.36)]
        case .spectralScan: [(784.0, 0, 0.10), (1046.5, 0.08, 0.12), (1318.5, 0.16, 0.16), (1568.0, 0.24, 0.28)]
        }
    }
    public var duration: Float { notes.map { $0.start + $0.length }.max()! }
}

/// Electric motors that swing the radiators: a whine that winds up, gear teeth and a soft clunk at each end.
public final class ServoVoice: Voice {
    private var noise = NoiseSource(seed: 311), body = Filter(), level: Float = 0, phase: Float = 0, teeth: Float = 0, thud: Float = 0, wasMoving = false
    public init() {}
    public func render(into out: UnsafeMutableBufferPointer<Float>, sampleRate: Float, levels: SoundLevels) {
        let target = min(1, max(0, levels.servo)), glide = 1 - exp(-1 / (0.22 * sampleRate)), fade = exp(-1 / (0.07 * sampleRate))
        if (target > 0.5) != wasMoving { wasMoving.toggle(); thud = 1 }
        for i in out.indices {
            level += (target - level) * glide
            thud *= fade
            guard level > 1e-5 || thud > 1e-5 else { out[i] = 0; continue }
            phase += (90 + 130 * level) / sampleRate; if phase >= 1 { phase -= 1 }
            teeth += (17 + 9 * level) / sampleRate; if teeth >= 1 { teeth -= 1 }
            let a = 2 * Float.pi * phase, grit = body.step(noise.next(), cutoff: 520 + 700 * level, rate: sampleRate, resonance: 0.7).band
            let whine = 0.30 * sin(a) + 0.20 * sin(a * 2.01) + 0.12 * sin(a * 5.03) + 0.05 * sin(a * 9.1)
            out[i] = tanh((whine * (0.75 + 0.25 * sin(2 * .pi * teeth)) + grit * 0.35) * level * 0.42 + grit * thud * 0.9 + sin(a * 0.35) * thud * 0.35)
        }
    }
}

/// Air that streams past the hull: a broad rush with slow gusts and a whistle at the edges.
public final class WindVoice: Voice {
    private var noise = NoiseSource(seed: 1201), rush = Filter(), whistle = Filter(), level: Float = 0, clock: Float = 0, thump = Filter(), shudder: Float = 0, beat: Float = 0
    public init() {}
    public func render(into out: UnsafeMutableBufferPointer<Float>, sampleRate: Float, levels: SoundLevels) {
        let target = min(1, max(0, levels.wind)), glide = 1 - exp(-1 / (0.35 * sampleRate))
        for i in out.indices {
            level += (target - level) * glide; shudder += (min(1, max(0, levels.buffet)) - shudder) * glide
            guard level > 1e-5 else { out[i] = 0; continue }
            clock += 1 / sampleRate; if clock > 1000 { clock -= 1000 }
            let gust = 0.80 + 0.12 * sin(clock * 2.3) + 0.08 * sin(clock * 5.9 + 1.3), n = noise.next()
            let broad = rush.step(n, cutoff: (160 + 1500 * level) * gust, rate: sampleRate, resonance: 0.9), high = whistle.step(n, cutoff: 900 + 1900 * level * gust, rate: sampleRate, resonance: 0.18).band
            // Near the speed of sound the shock dances over the hull and beats on it.
            beat += 13.5 / sampleRate; if beat >= 1 { beat -= 1 }
            let drum = thump.step(n, cutoff: 70, rate: sampleRate, resonance: 0.5).low * (0.6 + 0.4 * sin(2 * .pi * beat)) * shudder * 2.6
            out[i] = tanh((broad.low * 1.5 + broad.band * 0.35 + high * 0.10 * level) * gust + drum) * level * 0.62
        }
    }
}

/// The roar of entry: a deep shudder under a crackle of hot gas.
public final class EntryVoice: Voice {
    private var noise = NoiseSource(seed: 4099), deep = Filter(), roar = Filter(), spark = Filter(), level: Float = 0, phase: Float = 0, crackle: Float = 0
    public init() {}
    public func render(into out: UnsafeMutableBufferPointer<Float>, sampleRate: Float, levels: SoundLevels) {
        let target = min(1, max(0, levels.entry)), glide = 1 - exp(-1 / (0.5 * sampleRate)), fall = exp(-1 / (0.012 * sampleRate))
        for i in out.indices {
            level += (target - level) * glide
            guard level > 1e-5 else { out[i] = 0; continue }
            let n = noise.next()
            phase += (23 + 11 * level) / sampleRate; if phase >= 1 { phase -= 1 }
            crackle *= fall; if n > 0.9992 - 0.0008 * level { crackle = 1 }
            let shake = 1 + 0.22 * sin(2 * .pi * phase), low = deep.step(n, cutoff: 95 + 60 * level, rate: sampleRate, resonance: 0.55).low, mid = roar.step(n, cutoff: 420 + 700 * level, rate: sampleRate, resonance: 1).band, hot = spark.step(n * crackle, cutoff: 3200, rate: sampleRate, resonance: 0.8).band
            out[i] = tanh((low * 2.9 + mid * 0.42) * shake + hot * 0.55) * level * 0.78
        }
    }
}

/// Short, heavy sounds that travel through the hull.
public enum HullEffect: String, CaseIterable, Sendable { case impact, laser, railgun, clamp, touchdown }

/// Plays hull effects from filtered noise and falling tones.
public final class HullVoice: Voice {
    private struct Playing { var effect: HullEffect; var time: Float; var phase: Float; var filter: Filter }
    private var playing: [Playing] = [], noise = NoiseSource(seed: 577)
    private let lock = NSLock()
    private var queue: [HullEffect] = []
    public init() {}
    public func play(_ e: HullEffect) { lock.lock(); if queue.count < 8 { queue.append(e) }; lock.unlock() }
    /// Start and end pitch, how fast the pitch falls, tone and noise strength, noise cutoff, and decay in seconds.
    private static func shape(_ e: HullEffect) -> (from: Float, to: Float, fall: Float, tone: Float, noise: Float, cutoff: Float, decay: Float) {
        switch e {
        case .impact: (120, 34, 9, 0.55, 0.75, 900, 0.42)
        case .laser: (2400, 640, 5, 0.16, 0.10, 3200, 0.16)
        case .railgun: (210, 28, 7, 0.75, 0.55, 1700, 0.55)
        case .clamp: (170, 90, 14, 0.40, 0.35, 700, 0.12)
        // Legs take up the weight: a low thump and gravel.
        case .touchdown: (92, 30, 6, 0.62, 0.48, 520, 0.34)
        }
    }
    public func render(into out: UnsafeMutableBufferPointer<Float>, sampleRate: Float, levels: SoundLevels) {
        if lock.try() { playing += queue.map { Playing(effect: $0, time: 0, phase: 0, filter: Filter()) }; queue.removeAll(keepingCapacity: true); lock.unlock() }
        for i in out.indices { out[i] = 0 }
        for p in playing.indices {
            let s = HullVoice.shape(playing[p].effect)
            for i in out.indices {
                let t = playing[p].time + Float(i) / sampleRate, envelope = min(1, t / 0.002) * exp(-t / s.decay)
                playing[p].phase += (s.to + (s.from - s.to) * exp(-t * s.fall)) / sampleRate
                if playing[p].phase >= 1 { playing[p].phase -= 1 }
                let grit = playing[p].filter.step(noise.next(), cutoff: s.cutoff * (0.25 + 0.75 * exp(-t * s.fall * 0.7)), rate: sampleRate, resonance: 0.6).low
                out[i] = tanh(out[i] + (sin(2 * .pi * playing[p].phase) * s.tone + grit * s.noise) * envelope * 0.8)
            }
            playing[p].time += Float(out.count) / sampleRate
        }
        playing.removeAll { $0.time > HullVoice.shape($0.effect).decay * 7 }
    }
}

/// Plays queued chimes as soft bell tones.
public final class ChimeVoice: Voice {
    private var playing: [(chime: Chime, time: Float)] = []
    private let lock = NSLock()
    private var queue: [Chime] = []
    public init() {}
    public func play(_ c: Chime) { lock.lock(); if queue.count < 8 { queue.append(c) }; lock.unlock() }
    public func render(into out: UnsafeMutableBufferPointer<Float>, sampleRate: Float, levels: SoundLevels) {
        // The audio thread never waits: a busy lock only delays a chime by one buffer.
        if lock.try() { playing += queue.map { ($0, 0) }; queue.removeAll(keepingCapacity: true); lock.unlock() }
        for i in out.indices { out[i] = 0 }
        for p in playing.indices {
            let notes = playing[p].chime.notes
            for i in out.indices {
                let t = playing[p].time + Float(i) / sampleRate
                for n in notes where t >= n.start && t < n.start + n.length {
                    let u = t - n.start, envelope = min(1, u / 0.004) * exp(-u * 4.2 / n.length) * min(1, (n.length - u) / 0.01)
                    let a = 2 * Float.pi * n.pitch * u
                    out[i] += (sin(a) + 0.32 * sin(a * 2.76) * exp(-u * 14) + 0.18 * sin(a * 2)) * envelope * 0.20
                }
            }
            playing[p].time += Float(out.count) / sampleRate
        }
        playing.removeAll { $0.time > $0.chime.duration }
    }
}


/// Procedural geared electric wheel-motor hum for the 6-wheel articulated surface rover.
public final class RoverServoVoice: Voice {
    private var phase: Float = 0, gear: Float = 0, level: Float = 0
    public init() {}
    public func render(into out: UnsafeMutableBufferPointer<Float>, sampleRate: Float, levels: SoundLevels) {
        let target = min(1, max(0, levels.roverSpeed))
        let glide = 1 - exp(-1 / (0.14 * sampleRate))
        for i in out.indices {
            level += (target - level) * glide
            if level < 1e-4 { out[i] = 0; continue }
            let motorHz = 95 + 165 * level
            phase += motorHz / sampleRate; if phase >= 1 { phase -= 1 }
            gear += (motorHz * 3.5) / sampleRate; if gear >= 1 { gear -= 1 }
            let hum = sin(2 * .pi * phase) * 0.55 + sin(2 * .pi * gear) * 0.22
            out[i] = hum * level * 0.18
        }
    }
}
