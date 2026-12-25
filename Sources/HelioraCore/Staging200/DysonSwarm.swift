import Foundation

/// The five construction stages of the swarm, staged for 2.0.0.
public enum DysonStage: Int, CaseIterable, Codable, Comparable, Sendable {
    case survey = 1, materialLift, ringFabrication, relayClosure, defendedShell
    public var title: String {
        switch self {
        case .survey: "Survey and collector seed"
        case .materialLift: "Mercury material lift"
        case .ringFabrication: "Swarm ring fabrication"
        case .relayClosure: "Power relay closure"
        case .defendedShell: "Defended shell completion"
        }
    }
    /// Collectors that must be flying before the next stage opens.
    public var collectorGoal: Int { [240, 4_000, 60_000, 900_000, 12_000_000][rawValue - 1] }
    public var next: DysonStage? { DysonStage(rawValue: rawValue + 1) }
    public static func < (a: DysonStage, b: DysonStage) -> Bool { a.rawValue < b.rawValue }
}

public enum SwarmResource: String, CaseIterable, Codable, Sendable { case regolith, metal, silicon, volatiles, deuterium, helium3, collectors, energy }

public enum FoundryRole: String, Codable, Sendable { case mine, massDriver, smelter, collectorYard, relay, depot }

public struct FoundryNode: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var role: FoundryRole
    public var site: BodyID
    /// Units consumed and produced per simulated day at full power.
    public var consumes: [SwarmResource: Double]
    public var produces: [SwarmResource: Double]
    public init(id: String, role: FoundryRole, site: BodyID, consumes: [SwarmResource: Double], produces: [SwarmResource: Double]) {
        self.id = id; self.role = role; self.site = site; self.consumes = consumes; self.produces = produces
    }
}

/// Stock of every resource. It can never go negative, so a chain stalls instead of creating material.
public struct ResourceLedger: Codable, Hashable, Sendable {
    public private(set) var stock: [SwarmResource: Double]
    public init(_ stock: [SwarmResource: Double] = [:]) { self.stock = stock }
    public subscript(_ r: SwarmResource) -> Double { stock[r] ?? 0 }
    public mutating func deposit(_ amount: Double, of r: SwarmResource) { stock[r, default: 0] += max(0, amount) }

    /// Runs one node and returns the share of full output it reached, 0 to 1.
    @discardableResult
    public mutating func run(_ node: FoundryNode, days: Double) -> Double {
        var share = 1.0
        for (r, rate) in node.consumes where rate * days > 0 { share = min(share, self[r] / (rate * days)) }
        for (r, rate) in node.consumes { stock[r, default: 0] = max(0, self[r] - rate * days * share) }
        for (r, rate) in node.produces { deposit(rate * days * share, of: r) }
        return share
    }
}

public struct SwarmTelemetry: Sendable {
    public var stage: DysonStage
    public var collectors: Int
    /// Watts intercepted from the Sun.
    public var power: Double
    public var ringRadii: [Double]
}

public protocol SwarmTelemetryProvider: Sendable {
    func telemetry(at time: SimulationTime) -> SwarmTelemetry
    /// Collector orbits. Positions come out in AU.
    var orbits: OrbitBatch { get }
}

/// The survey beacons that 1.0.0 really shows: 240 markers on five staged rings between the Sun and Mercury.
public struct SurveyBeacons: SwarmTelemetryProvider {
    public let orbits: OrbitBatch
    public static let ringRadii = [0.11, 0.145, 0.18, 0.215, 0.25]
    public static let perRing = 48
    /// Area of one survey collector in m².
    public static let collectorArea = 40_000.0

    public init() {
        var batch = OrbitBatch()
        for (k, a) in SurveyBeacons.ringRadii.enumerated() {
            let rate = sqrt(Astro.sunMu / pow(a * Astro.au, 3))
            for i in 0..<SurveyBeacons.perRing {
                batch.append(semiMajorAxis: a, eccentricity: 0, inclination: (Double(k) * 1.6 - 3.2).radians, node: Double(k) * 0.9, periapsis: 0,
                             meanAnomaly: 2 * .pi * Double(i) / Double(SurveyBeacons.perRing), meanMotion: rate)
            }
        }
        orbits = batch
    }

    public func telemetry(at time: SimulationTime) -> SwarmTelemetry {
        let power = SurveyBeacons.ringRadii.reduce(0.0) { $0 + Double(SurveyBeacons.perRing) * SurveyBeacons.collectorArea * 1361 / ($1 * $1) }
        return SwarmTelemetry(stage: .survey, collectors: orbits.count, power: power, ringRadii: SurveyBeacons.ringRadii)
    }
}
