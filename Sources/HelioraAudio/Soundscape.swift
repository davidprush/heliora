import AVFoundation
import CoreAudio
import Foundation
import HelioraCore
import simd

public enum SoundMode: String, CaseIterable, Codable, Sendable, Identifiable {
    /// Hull-borne sound with cinematic weight.
    case cinematic
    /// Only what the crew could hear inside: cabin air and instruments.
    case vacuum
    public var id: String { rawValue }
    public var title: String { self == .cinematic ? "Cinematic (hull conduction)" : "Realistic vacuum" }
}

public struct AudioSettings: Codable, Hashable, Sendable {
    /// Sound is off until the crew turns it on.
    public var isOn = false
    public var mode = SoundMode.cinematic
    public var master = 0.8
    public var effects = 0.9
    public var ambience = 0.6
    public init() {}
    private enum CodingKeys: String, CodingKey { case isOn, mode, master, effects, ambience }
    /// Settings from before 1.9.0 do not know the switch, so it stays off for them too.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        isOn = try c.decodeIfPresent(Bool.self, forKey: .isOn) ?? false; mode = try c.decode(SoundMode.self, forKey: .mode)
        master = try c.decode(Double.self, forKey: .master); effects = try c.decode(Double.self, forKey: .effects); ambience = try c.decode(Double.self, forKey: .ambience)
    }

    /// Final gain of each group.
    public func gain(_ group: SoundGroup) -> Float {
        let level: Double
        switch group {
        case .exterior: level = mode == .vacuum ? 0 : effects
        case .cabin: level = ambience
        case .instruments, .air: level = effects
        }
        guard isOn else { return 0 }
        return Float((master * level).clamped(0, 1))
    }
}

/// Air carries sound, so its group is heard in both modes. Its voices are silent where there is no air.
public enum SoundGroup: CaseIterable, Sendable { case exterior, cabin, instruments, air }

/// The spatial mix. When the Mac has no output device it stays silent and every call is safe.
public final class Soundscape {
    public private(set) var isRunning = false
    public private(set) var status = "Off"
    public var settings = AudioSettings() { didSet { applyGains() } }

    private let engine = AVAudioEngine(), space = AVAudioEnvironmentNode()
    private let chimes = ChimeVoice(), hull = HullVoice()
    private let levels = LevelStore()
    private var nodes: [(node: AVAudioSourceNode, group: SoundGroup)] = []
    private var observer: NSObjectProtocol?
    private var wanted = false

    public init() {}
    deinit { stop() }

    /// True when Core Audio has a default output with at least one channel.
    public static func hasOutputDevice() -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var device = AudioDeviceID(kAudioObjectUnknown), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr, device != kAudioObjectUnknown else { return false }
        address.mSelector = kAudioDevicePropertyStreams
        address.mScope = kAudioObjectPropertyScopeOutput
        var streams: UInt32 = 0
        return AudioObjectGetPropertyDataSize(device, &address, 0, nil, &streams) == noErr && streams > 0
    }

    /// Starts the engine and reports whether sound is really playing.
    @discardableResult
    public func start(outputAvailable: Bool = Soundscape.hasOutputDevice()) -> Bool {
        guard !isRunning else { return true }
        wanted = true
        guard outputAvailable else { status = "No audio output. Sound is off."; return false }
        let output = engine.outputNode.outputFormat(forBus: 0)
        guard output.sampleRate > 0, output.channelCount > 0, let mono = AVAudioFormat(standardFormatWithSampleRate: output.sampleRate, channels: 1) else { status = "No audio output. Sound is off."; return false }
        if nodes.isEmpty { connect(mono) }
        applyGains()
        do { try engine.start() } catch { status = "Sound could not start."; return false }
        isRunning = true
        status = "Playing at \(Int(output.sampleRate / 1000)) kHz"
        if observer == nil {
            // Headphones and displays come and go. The engine stops itself, so it is started again here.
            observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
                guard let self, self.wanted else { return }
                self.isRunning = false
                self.start()
            }
        }
        return true
    }

    public func stop() {
        wanted = false
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        if isRunning { engine.stop() }
        isRunning = false
        status = "Off"
    }

    private func connect(_ format: AVAudioFormat) {
        engine.attach(space)
        engine.connect(space, to: engine.mainMixerNode, format: nil)
        space.distanceAttenuationParameters.referenceDistance = 6
        space.distanceAttenuationParameters.maximumDistance = 400
        space.distanceAttenuationParameters.rolloffFactor = 0.6
        space.reverbParameters.enable = true
        space.reverbParameters.loadFactoryReverbPreset(.mediumRoom)
        space.reverbParameters.level = -14
        add(TorchVoice(), .exterior, format, reverb: 0.10)
        add(ThrusterVoice(), .exterior, format, reverb: 0.06)
        add(CabinVoice(), .cabin, format, reverb: 0.25)
        add(chimes, .instruments, format, reverb: 0.30)
        // Motors and blows reach the crew through the frame, so the vacuum setting silences them too.
        add(ServoVoice(), .exterior, format, reverb: 0.12)
        add(hull, .exterior, format, reverb: 0.22)
        add(WindVoice(), .air, format, reverb: 0.10)
        add(EntryVoice(), .air, format, reverb: 0.16)
        add(RoverServoVoice(), .exterior, format, reverb: 0.08)
        place(engine: AVAudio3DPoint(x: 0, y: -0.5, z: 7), thrusters: AVAudio3DPoint(x: 0, y: 0, z: -3))
        nodes[2].node.position = AVAudio3DPoint(x: 0, y: 1, z: -1)
        nodes[3].node.position = AVAudio3DPoint(x: 0.8, y: -0.3, z: -1.6)
        nodes[4].node.position = AVAudio3DPoint(x: 0, y: 0.6, z: 4)
        nodes[5].node.position = AVAudio3DPoint(x: -0.6, y: 0.2, z: 2.2)
        nodes[6].node.position = AVAudio3DPoint(x: 0, y: 0.8, z: -4)
        nodes[7].node.position = AVAudio3DPoint(x: 0, y: -1.2, z: -3)
        nodes[8].node.position = AVAudio3DPoint(x: 0, y: -1.4, z: 1.5)
    }

    private func add(_ voice: any Voice, _ group: SoundGroup, _ format: AVAudioFormat, reverb: Float) {
        let store = levels, rate = Float(format.sampleRate)
        let node = AVAudioSourceNode(format: format) { _, _, frames, list in
            let buffers = UnsafeMutableAudioBufferListPointer(list)
            guard let data = buffers.first?.mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            voice.render(into: UnsafeMutableBufferPointer(start: data, count: Int(frames)), sampleRate: rate, levels: store.current)
            return noErr
        }
        engine.attach(node)
        engine.connect(node, to: space, format: format)
        node.renderingAlgorithm = .HRTFHQ
        node.reverbBlend = reverb
        nodes.append((node, group))
    }

    private func applyGains() { for n in nodes { n.node.volume = settings.gain(n.group) } }
    private func place(engine e: AVAudio3DPoint, thrusters t: AVAudio3DPoint) { nodes[0].node.position = e; nodes[1].node.position = t }

    /// Updates levels and moves the sources around the listener. Directions are in camera axes: right, up, forward.
    public func update(_ new: SoundLevels, engineDirection: SIMD3<Double>, engineDistance: Double, thrusterDirection: SIMD3<Double>) {
        levels.set(new)
        guard isRunning else { return }
        func point(_ d: SIMD3<Double>, _ r: Double) -> AVAudio3DPoint { AVAudio3DPoint(x: Float(d.x * r), y: Float(d.y * r), z: Float(-d.z * r)) }
        place(engine: point(engineDirection, engineDistance.clamped(3, 60) / 5), thrusters: point(thrusterDirection, 3))
    }

    public func play(_ chime: Chime) { if isRunning { chimes.play(chime) } }
    public func play(_ effect: HullEffect) { if isRunning { hull.play(effect) } }

    /// The sound a simulation event makes in the hull itself.
    public static func effect(for event: SimulationEvent) -> HullEffect? {
        switch event {
        case .compartmentDamaged: .impact
        case .shotFired(let kind): kind == .railgun ? .railgun : .laser
        case .compartmentSealed, .gearMoving: .clamp
        case .touchdown: .touchdown
        case .hardContact, .gearDamaged, .stationContact: .impact
        case .softCapture: .touchdown
        default: nil
        }
    }

    /// How loud the air is, from its push in kilopascals and the heating of the nose in megawatts for each square metre.
    public static func air(pressure: Double, heating: Double) -> (wind: Float, entry: Float) {
        (Float(pow((pressure / 30).clamped(0, 1), 0.45)), Float(pow((heating / 1.2).clamped(0, 1), 0.6)))
    }

    /// Turns simulation events into cockpit cues.
    public static func chime(for event: SimulationEvent) -> Chime? {
        switch event {
        case .targetChanged: .targetLock
        case .nodePlanned: .nodePlanned
        case .nodeBurnStarted, .transferStarted: .burnStart
        case .nodeBurnComplete: .burnComplete
        case .enteredSphere: .sphereChange
        case .transferComplete: .arrival
        case .propellantDepleted, .radiatorOverheat, .safeOrbitRestored: .warning
        case .transferPhase: .nodePlanned
        case .transferAborted: .click
        case .thermalWarning: .heatWarning
        case .thermalCritical: .heatCritical
        case .heatShutdown: .heatShutdown
        case .heatRestored: .heatRestored
        case .compartmentDamaged, .sparesEmpty: .hullAlert
        case .compartmentSealed: .sealed
        case .compartmentRepaired: .repaired
        case .trackAcquired: .contact
        case .trackLocked: .contactLock
        case .trackLost: .contactLost
        case .contactDisabled: .targetDown
        case .shotHit: .click
        case .landed, .orbitReached: .arrival
        case .assistEngaged, .assistEnded: .click
        case .hardContact, .gearDamaged, .deckFloor, .airframeStress: .warning
        case .enteredAtmosphere, .leftAtmosphere: .sphereChange
        case .voyageStarted: .burnStart
        case .voyagePhase: .nodePlanned
        case .voyageComplete: .arrival
        case .voyageAborted: .click
        case .stationContact, .probeLost: .warning
        case .docked: .dockingLatch
        case .undocked, .probeReleased: .sealed
        case .probeArrived: .sphereChange
        case .softCapture: .contactLock
        case .warpLimited, .radiatorsMoving, .shotFired, .shotMissed, .gearMoving, .touchdown, .liftOff: nil
        }
    }
}

/// Single-writer level exchange. The audio thread keeps its last copy when the writer is busy, so it never blocks.
private final class LevelStore: @unchecked Sendable {
    private let lock = NSLock()
    private var shared = SoundLevels()
    func set(_ l: SoundLevels) { lock.lock(); shared = l; lock.unlock() }
    private var copy = SoundLevels()
    var current: SoundLevels {
        if lock.try() { copy = shared; lock.unlock() }
        return copy
    }
}
