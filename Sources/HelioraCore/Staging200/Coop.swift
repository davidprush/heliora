import Foundation

/// Crew stations for a shared ship. Each control belongs to exactly one station.
public enum CrewRole: String, CaseIterable, Codable, Sendable {
    case pilot, tactical, engineering
    public var controls: Set<CrewControl> {
        switch self {
        case .pilot: [.attitude, .throttle, .warp]
        case .tactical: [.target, .weapons, .maneuverPlan]
        case .engineering: [.radiators, .powerRouting, .refuel]
        }
    }
}

public enum CrewControl: String, CaseIterable, Codable, Sendable { case attitude, throttle, warp, target, weapons, maneuverPlan, radiators, powerRouting, refuel }

/// One command from one station, stamped with simulated time so both Macs apply it in the same order.
public struct CrewCommand: Codable, Hashable, Sendable {
    public var sender: UUID
    public var sequence: Int
    public var time: SimulationTime
    public var control: CrewControl
    public var values: [Double]
    public init(sender: UUID, sequence: Int, time: SimulationTime, control: CrewControl, values: [Double]) {
        self.sender = sender; self.sequence = sequence; self.time = time; self.control = control; self.values = values
    }
}

public enum CoopError: Error, Equatable { case notInCrew, wrongStation(CrewControl), stale }

public protocol CoopSessionProtocol: AnyObject {
    var crew: [UUID: Set<CrewRole>] { get }
    func join(_ member: UUID, as roles: Set<CrewRole>)
    func leave(_ member: UUID)
    /// Checks and queues a command.
    func submit(_ command: CrewCommand) throws
    /// Commands ready to apply, in one agreed order.
    func drain() -> [CrewCommand]
}

/// Both seats on one Mac. The 2.0.0 network session will follow the same rules.
public final class LocalCoopSession: CoopSessionProtocol {
    public private(set) var crew: [UUID: Set<CrewRole>] = [:]
    private var queue: [CrewCommand] = []
    private var last: [UUID: Int] = [:]
    public init() {}
    public func join(_ member: UUID, as roles: Set<CrewRole>) { crew[member] = roles; last[member] = -1 }
    public func leave(_ member: UUID) { crew[member] = nil; last[member] = nil; queue.removeAll { $0.sender == member } }
    public func submit(_ c: CrewCommand) throws {
        guard let roles = crew[c.sender] else { throw CoopError.notInCrew }
        guard roles.contains(where: { $0.controls.contains(c.control) }) else { throw CoopError.wrongStation(c.control) }
        guard c.sequence > last[c.sender] ?? -1 else { throw CoopError.stale }
        last[c.sender] = c.sequence
        queue.append(c)
    }
    public func drain() -> [CrewCommand] {
        defer { queue.removeAll() }
        return queue.sorted { ($0.time.seconds, $0.sender.uuidString, $0.sequence) < ($1.time.seconds, $1.sender.uuidString, $1.sequence) }
    }
}
