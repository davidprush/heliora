import Foundation

/// The complete state of a simulation, enough to carry on with exactly the same result.
public struct SimulationSnapshot: Codable, Hashable, Sendable {
    public var time: SimulationTime
    public var ship: ShipState
    public var target: BodyID
    public var systems: FlightSystems
    public var input: FlightInput
    public var hold: AttitudeHold
    public var node: ManeuverNode?
    public var transfer: TorchTransfer?
    public var isBurningNode: Bool, executeNodeArmed: Bool
    public var requestedWarp: Double, effectiveWarp: Double
    public var isPaused: Bool
    var nodeRemaining: Vec3?
    var warnedHot: Bool
    /// Missing when the ship is in open space, so older recordings keep their fingerprints.
    public var surface: SurfaceState?
    /// Missing unless they are in use, for the same reason.
    public var voyage: Voyage?
    public var docking: DockingState?
    public var fleet: ProbeFleet?
    /// Missing while the small forces are off, as in every recording before 1.5.0.
    public var perturbations: Perturbations?

    /// A short fingerprint of the whole state. Two runs that agree to the last bit give the same one.
    public var digest: String {
        let e = JSONEncoder()
        e.outputFormatting = .sortedKeys
        guard let data = try? e.encode(self) else { return "unreadable" }
        var h: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in data { h = (h ^ UInt64(byte)) &* 0x100_0000_01B3 }
        return String(format: "%016llx", h)
    }
}

/// A flight as it was flown: where it started, every frame's length and every command. Replaying it gives the same flight.
public struct FlightRecording: Codable, Hashable, Sendable {
    public struct Entry: Codable, Hashable, Sendable {
        /// The number of frames flown before this command was applied.
        public var frame: Int
        public var record: CommandRecord
    }
    public static let currentVersion = 1
    public var version = FlightRecording.currentVersion
    public var start: SimulationSnapshot
    public var frames: [Double] = []
    public var commands: [Entry] = []
    /// Fingerprint of the state at the end, set when the recording stops.
    public var finalDigest: String?
    /// About two hours at 60 frames a second.
    public static let frameLimit = 432_000

    public init(start: SimulationSnapshot) { self.start = start }

    public func replay() -> Simulation {
        let sim = Simulation(snapshot: start)
        var next = 0
        for (i, frame) in frames.enumerated() {
            while next < commands.count, commands[next].frame <= i { sim.replay(commands[next].record); next += 1 }
            sim.step(realSeconds: frame)
            _ = sim.drainEvents()
        }
        while next < commands.count { sim.replay(commands[next].record); next += 1 }
        return sim
    }
    /// True when a replay ends in exactly the recorded state.
    public func verify() -> Bool { finalDigest != nil && replay().snapshot.digest == finalDigest }
}
