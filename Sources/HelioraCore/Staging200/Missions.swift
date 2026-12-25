import Foundation

public enum PlayMode: String, CaseIterable, Codable, Sendable { case guidedCoop, tacticalCommander, hardcoreSim }

public enum MissionObjective: Codable, Hashable, Sendable {
    case reach(BodyID)
    case orbit(BodyID, maxEccentricity: Double)
    case spendAtMost(deltaV: Double)
}

public struct MissionContract: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var briefing: String
    public var objectives: [MissionObjective]
    public var reward: Int
    public init(id: String, title: String, briefing: String, objectives: [MissionObjective], reward: Int) {
        self.id = id; self.title = title; self.briefing = briefing; self.objectives = objectives; self.reward = reward
    }

    public func completed(by simulation: Simulation, deltaVAtStart: Double) -> Bool {
        objectives.allSatisfy {
            switch $0 {
            case .reach(let id): simulation.ship.reference == id
            case .orbit(let id, let e): simulation.ship.reference == id && simulation.orbit.eccentricity <= e
            case .spendAtMost(let dv): deltaVAtStart - simulation.deltaVRemaining <= dv
            }
        }
    }
}

public struct Progress: Codable, Hashable, Sendable {
    public var completed: Set<String> = []
    public var credits = 0
    public var upgrades: Set<String> = []
    public var dysonStage = DysonStage.survey
    public init() {}
}

public protocol ProgressionStore: AnyObject {
    func load() throws -> Progress
    func save(_ progress: Progress) throws
}

/// One JSON file, replaced atomically.
public final class FileProgressionStore: ProgressionStore {
    private let url: URL
    public init(url: URL) { self.url = url }
    public func load() throws -> Progress {
        guard FileManager.default.fileExists(atPath: url.path) else { return Progress() }
        return try JSONDecoder().decode(Progress.self, from: Data(contentsOf: url))
    }
    public func save(_ progress: Progress) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(progress).write(to: url, options: .atomic)
    }
}
