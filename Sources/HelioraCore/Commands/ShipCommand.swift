import Foundation

/// How much of Version 2.0.0 is in play.
public enum FlightRules: String, Codable, CaseIterable, Sendable, Identifiable {
    /// The 1.0.0 simulator: no contacts, no damage and no heat limits.
    case freeFlight
    /// Heat, compartments and sensors all matter.
    case fullSystems
    /// Full systems, with sensors that see everything as it was when its light left.
    case hardcore
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .freeFlight: "Free Flight"
        case .fullSystems: "Full Systems"
        case .hardcore: "Hardcore Sim"
        }
    }
    public var hasSystems: Bool { self != .freeFlight }
}

/// Everything anyone can ask the ship to do. Players, controllers, the autopilot, crew stations and extensions all use it.
public enum ShipCommand: Codable, Hashable, Sendable {
    case steer(FlightInput)
    case throttle(Double)
    case hold(AttitudeHold)
    case target(BodyID)
    case warp(Double)
    case pause(Bool)
    case plan(ManeuverNode?)
    case executeNode
    case transfer(BodyID)
    case abortTransfer
    case refuel
    case place(BodyID, altitude: Double)
    case newFlight(FlightRules)
    case rules(FlightRules)
    case radiators(Double)
    case radar(Bool)
    case lidar(Bool)
    case track(UUID?)
    case fire(mount: String)
    case launchDrone
    case isolate(Compartment, Bool)
    case repair(Compartment?)
    /// A practice hit on the ship, so the crew can train without an enemy.
    case damageDrill
    /// Puts the ship beside a Lagrange point, at rest with it.
    case placeAtPoint(LagrangeID)
    /// Sets the clock. The ship keeps its orbit around the body it is at.
    case jump(SimulationTime)
    case gear(down: Bool)
    /// Holds the present height on the lift engines, or hands the ship back to the pilot.
    case hover(Bool)
    /// Lands near a point, or ahead of the ship when there is none.
    case land(SurfacePoint?)
    case takeOff
    /// Climbs from the ground or the air to a low round orbit.
    case ascend
    /// Puts the ship in a hover over a place, at a height in km over the ground.
    case placeOver(BodyID, SurfacePoint, height: Double)
    /// Puts the ship on its gear, facing a compass heading in degrees.
    case placeOnGround(BodyID, SurfacePoint, heading: Double)
    /// Puts the ship on a round orbit inside a planet's bright rings.
    case placeInRings(BodyID)
    /// Flies a planned trip in free fall. The wait for its departure date can be left out.
    case fly(VoyagePlan, skipWait: Bool)
    /// Flies from the present orbit to a station.
    case rendezvous(StationID)
    case cancelVoyage
    /// Moves on to the next burn or correction of a voyage, with the same physics.
    case skipCoast
    /// Chooses the station that the docking display works with.
    case station(StationID?)
    /// Puts the ship on a station's approach axis, at a distance in km.
    case placeAtStation(StationID, distance: Double)
    /// Docking assist on or off.
    case dock(Bool)
    case undock
    /// Releases a probe with a speed in km/s. An aimed flyby works out its own speed.
    case launchProbe(ProbeAim, speed: Double)
    case selectProbe(Int?)
    case removeProbe(Int)
    /// Chooses the small forces beside plain gravity, and the surfaces that sunlight pushes on.
    case perturbations(Perturbations)
    /// Puts the ship on an orbit around a body, given as a state in ecliptic axes.
    case placeInOrbit(BodyID, StateVector)
}

public enum CommandSource: String, Codable, CaseIterable, Sendable { case player, keyboard, controller, crew, autopilot, assistant, extensions }

public enum CommandOutcome: Codable, Hashable, Sendable {
    case applied
    /// One sentence that says why not.
    case refused(String)
    public var isApplied: Bool { self == .applied }
}

/// One command as it reached the engine.
public struct CommandRecord: Codable, Hashable, Sendable {
    public var sequence: Int
    public var source: CommandSource
    /// Set for crew stations.
    public var sender: UUID?
    public var time: SimulationTime
    public var command: ShipCommand
    public init(sequence: Int, source: CommandSource, sender: UUID? = nil, time: SimulationTime, command: ShipCommand) {
        self.sequence = sequence; self.source = source; self.sender = sender; self.time = time; self.command = command
    }
}

/// Commands wait here until the next step. They leave in one agreed order: stamped time, then arrival.
public struct CommandQueue: Codable, Hashable, Sendable {
    private var waiting: [CommandRecord] = []
    public private(set) var nextSequence = 0
    public init() {}
    public var isEmpty: Bool { waiting.isEmpty }

    public mutating func add(_ command: ShipCommand, from source: CommandSource, sender: UUID? = nil, at time: SimulationTime) {
        waiting.append(CommandRecord(sequence: nextSequence, source: source, sender: sender, time: time, command: command))
        nextSequence += 1
    }
    /// Commands due by a moment. A crew command stamped for later stays in the queue.
    mutating func due(by time: SimulationTime) -> [CommandRecord] {
        guard !waiting.isEmpty else { return [] }
        let ready = waiting.filter { $0.time <= time }.sorted { ($0.time.seconds, $0.sequence) < ($1.time.seconds, $1.sequence) }
        waiting.removeAll { $0.time <= time }
        return ready
    }
}

extension CrewCommand {
    /// The engine command behind a crew control, or nil when the values make no sense.
    public var shipCommand: ShipCommand? {
        let v = values
        guard v.allSatisfy(\.isFinite) else { return nil }
        func pick<T>(_ list: [T], _ i: Int = 0) -> T? { guard v.indices.contains(i), v[i] >= 0, v[i] < Double(list.count) else { return nil }; return list[Int(v[i])] }
        switch control {
        case .attitude:
            if v.count == 1 { return pick(AttitudeHold.allCases).map { .hold($0) } }
            guard v.count == 3 || v.count == 6 else { return nil }
            func axis(_ i: Int) -> Double { v.count > i ? v[i].clamped(-1, 1) : 0 }
            return .steer(FlightInput(rotation: Vec3(axis(0), axis(1), axis(2)), translation: Vec3(axis(3), axis(4), axis(5))))
        case .throttle: return v.first.map { .throttle($0) }
        case .warp: return v.first.map { .warp($0) }
        case .target: return pick(BodyID.allCases).map { .target($0) }
        case .weapons: return pick(WeaponMount.stagedMounts).map { .fire(mount: $0.id) }
        case .maneuverPlan:
            if v.isEmpty { return .plan(nil) }
            return v.count == 4 ? .plan(ManeuverNode(time: SimulationTime(seconds: v[0]), prograde: v[1], normal: v[2], radial: v[3])) : nil
        case .radiators: return v.first.map { .radiators($0) }
        case .powerRouting:
            // Compartment and 0 or 1 to seal it, or the compartment alone to repair it.
            guard let c = pick(Compartment.allCases) else { return nil }
            return v.count > 1 ? .isolate(c, v[1] > 0.5) : .repair(c)
        case .refuel: return .refuel
        }
    }
}
