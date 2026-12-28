import Foundation
import simd

/// A single 3D keyframe captured along a flight path for scrubbable Cinema Mode replay.
public struct FlightReplayKeyframe: Equatable, Sendable {
    public var timestamp: Double
    /// Position relative to the reference body center, in km.
    public var localPosition: Vec3
    public var forward: Vec3
    public var up: Vec3
    public var altitudeKm: Double
    public var speedKmS: Double
    public var plasmaIntensity: Double
    public var throttle: Double
    public var phaseLabel: String

    public init(
        timestamp: Double,
        localPosition: Vec3,
        forward: Vec3,
        up: Vec3,
        altitudeKm: Double,
        speedKmS: Double,
        plasmaIntensity: Double,
        throttle: Double,
        phaseLabel: String
    ) {
        self.timestamp = timestamp
        self.localPosition = localPosition
        self.forward = forward
        self.up = up
        self.altitudeKm = altitudeKm
        self.speedKmS = speedKmS
        self.plasmaIntensity = plasmaIntensity
        self.throttle = throttle
        self.phaseLabel = phaseLabel
    }
}

/// Interpolated replay sample at an arbitrary normalized scrub position (0...1).
public struct FlightReplaySample: Equatable, Sendable {
    public var scrubProgress: Double
    public var timestamp: Double
    public var localPosition: Vec3
    public var forward: Vec3
    public var up: Vec3
    public var altitudeKm: Double
    public var speedKmS: Double
    public var plasmaIntensity: Double
    public var throttle: Double
    public var phaseLabel: String
}

/// Scrubbable 3D flight-path replay recorder integrated with Cinema Mode (2.39:1 letterbox).
public struct FlightReplayRecorder: Sendable {
    public var isActive: Bool = false
    public var isPlaying: Bool = false
    /// Scrub position 0...1 along the recorded trajectory.
    public var scrubProgress: Double = 0.0
    public var playbackSpeed: Double = 1.0
    public var title: String = "Flight Path Replay"
    public var referenceBody: BodyID = .mars
    public private(set) var keyframes: [FlightReplayKeyframe] = []

    public static let speedOptions: [Double] = [0.5, 1.0, 4.0]

    public var durationSeconds: Double {
        guard let first = keyframes.first, let last = keyframes.last else { return 0 }
        return max(0, last.timestamp - first.timestamp)
    }

    public init() {}

    public mutating func clear() {
        keyframes.removeAll()
        scrubProgress = 0.0
        isPlaying = false
    }

    public mutating func record(_ keyframe: FlightReplayKeyframe) {
        keyframes.append(keyframe)
    }

    public mutating func scrub(to progress: Double) {
        scrubProgress = min(1.0, max(0.0, progress))
    }

    public mutating func togglePlay() {
        guard !keyframes.isEmpty else { return }
        if scrubProgress >= 0.999 { scrubProgress = 0.0 }
        isPlaying.toggle()
    }

    public mutating func cyclePlaybackSpeed() {
        if let idx = Self.speedOptions.firstIndex(of: playbackSpeed) {
            playbackSpeed = Self.speedOptions[(idx + 1) % Self.speedOptions.count]
        } else {
            playbackSpeed = 1.0
        }
    }

    public mutating func advancePlayback(dt: Double) {
        guard isActive, isPlaying, dt > 0, durationSeconds > 0 else { return }
        let deltaProgress = (dt * playbackSpeed) / durationSeconds
        let next = scrubProgress + deltaProgress
        if next >= 1.0 {
            scrubProgress = 1.0
            isPlaying = false
        } else {
            scrubProgress = next
        }
    }

    /// Interpolates position, attitude, and telemetry at normalized progress u in 0...1.
    public func sample(at progress: Double? = nil) -> FlightReplaySample? {
        guard !keyframes.isEmpty else { return nil }
        let u = min(1.0, max(0.0, progress ?? scrubProgress))
        if keyframes.count == 1 {
            let k = keyframes[0]
            return FlightReplaySample(
                scrubProgress: u, timestamp: k.timestamp, localPosition: k.localPosition,
                forward: k.forward, up: k.up, altitudeKm: k.altitudeKm, speedKmS: k.speedKmS,
                plasmaIntensity: k.plasmaIntensity, throttle: k.throttle, phaseLabel: k.phaseLabel
            )
        }
        let scaled = u * Double(keyframes.count - 1)
        let i0 = min(Int(floor(scaled)), keyframes.count - 2)
        let i1 = i0 + 1
        let f = scaled - Double(i0)
        let a = keyframes[i0]
        let b = keyframes[i1]

        let pos = a.localPosition * (1.0 - f) + b.localPosition * f
        let fwd = (a.forward * (1.0 - f) + b.forward * f).normalizedOrZero
        let up = (a.up * (1.0 - f) + b.up * f).normalizedOrZero

        return FlightReplaySample(
            scrubProgress: u,
            timestamp: a.timestamp + (b.timestamp - a.timestamp) * f,
            localPosition: pos,
            forward: fwd.length > 0.1 ? fwd : a.forward,
            up: up.length > 0.1 ? up : a.up,
            altitudeKm: a.altitudeKm + (b.altitudeKm - a.altitudeKm) * f,
            speedKmS: a.speedKmS + (b.speedKmS - a.speedKmS) * f,
            plasmaIntensity: a.plasmaIntensity + (b.plasmaIntensity - a.plasmaIntensity) * f,
            throttle: a.throttle + (b.throttle - a.throttle) * f,
            phaseLabel: f < 0.5 ? a.phaseLabel : b.phaseLabel
        )
    }

    /// Generates a deterministic 48-keyframe curved 3D orbit-to-surface trajectory around the world's sunlit hemisphere.
    public mutating func seedOrbitToSurfaceDemo(world: DescentWorld, sunDirection: Vec3, initialScrub: Double = 0.56) {
        let body = Catalog.body(world.bodyID)
        let sun = sunDirection.normalizedOrZero
        let refUp = abs(sun.z) < 0.9 ? Vec3(0, 0, 1) : Vec3(1, 0, 0)
        let east = refUp.cross(sun).normalizedOrZero
        let north = sun.cross(east).normalizedOrZero

        var engine = OrbitToSurfaceEngine()
        var frames: [FlightReplayKeyframe] = []
        let count = 48
        let totalTime = 480.0

        for i in 0..<count {
            let u = Double(i) / Double(count - 1)
            engine.stage(world: world, phase: .orbit, progress: u)
            // Recompute natural phase via advance(0) equivalent by staging using natural progression:
            let phase: OrbitToSurfacePhase
            if u >= 0.995 { phase = .touchdown }
            else if u >= 0.74 { phase = .poweredDescent }
            else if world.hasAtmosphere && u >= 0.54 { phase = .aerobraking }
            else if world.hasAtmosphere && u >= 0.28 { phase = .atmosphericEntry }
            else if u >= 0.10 { phase = .deorbitBurn }
            else { phase = .orbit }
            engine.stage(world: world, phase: phase, progress: u)
            let t = engine.telemetry

            // Sweep a graceful 52° arc across the sunlit limb down to the surface outpost.
            let angle = (-0.52 + u * 0.92)
            let lat = 0.18 - u * 0.12
            let radial = (sun * cos(angle) + east * sin(angle)) * cos(lat) + north * sin(lat)
            let radiusKm = body.radius + max(2.5, t.altitudeKm * 2.2)
            let pos = radial.normalizedOrZero * radiusKm

            let tangent = (-sun * sin(angle) + east * cos(angle)).normalizedOrZero
            let speedKmS = hypot(t.horizontalVelocityMs, t.verticalVelocityMs) / 1000.0

            frames.append(FlightReplayKeyframe(
                timestamp: u * totalTime,
                localPosition: pos,
                forward: tangent,
                up: radial.normalizedOrZero,
                altitudeKm: t.altitudeKm,
                speedKmS: speedKmS,
                plasmaIntensity: t.plasmaSheathIntensity,
                throttle: t.retroThrottle,
                phaseLabel: t.phase.title
            ))
        }

        self.referenceBody = world.bodyID
        self.title = "\(world.title) Orbit-to-Surface Replay"
        self.keyframes = frames
        self.scrubProgress = min(1.0, max(0.0, initialScrub))
        self.isActive = true
        self.isPlaying = false
    }
}
