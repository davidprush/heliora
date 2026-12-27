import Foundation
import simd

/// Modular surface outpost units deployable on Luna, Mars, Titan, and Europa.
public enum OutpostModuleKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case habitat
    case powerArray
    case commsRelay

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .habitat: "Surface Habitat"
        case .powerArray: "Solar / RTG Array"
        case .commsRelay: "Comms Relay"
        }
    }

    public var shortTitle: String {
        switch self {
        case .habitat: "Habitat"
        case .powerArray: "Power"
        case .commsRelay: "Comms"
        }
    }

    public var massTonnes: Double {
        switch self {
        case .habitat: 24.0
        case .powerArray: 9.5
        case .commsRelay: 6.2
        }
    }

    public var crewCapacity: Int {
        switch self {
        case .habitat: 6
        case .powerArray: 0
        case .commsRelay: 0
        }
    }

    /// World-aware power output/draw in kW (Solar strong on Luna/Mars; RTG preferred on hazy Titan & distant Europa).
    public func powerKW(on world: RoverWorld) -> Double {
        switch self {
        case .habitat: return -18.0
        case .commsRelay: return -8.0
        case .powerArray:
            switch world {
            case .luna: return 68.0
            case .mars: return 46.0
            case .titan: return 42.0
            case .europa: return 44.0
            }
        }
    }
}

/// One placed modular outpost unit on a planetary surface (metres relative to the landed ship).
public struct SurfaceOutpostModule: Hashable, Codable, Sendable, Identifiable {
    public let id: UUID
    public let kind: OutpostModuleKind
    public var label: String
    public var eastMeters: Double
    public var northMeters: Double
    public var heading: Double
    public var massTonnes: Double
    public var powerKW: Double
    public var crewCapacity: Int
    public var usesRTG: Bool

    public init(
        id: UUID = UUID(),
        kind: OutpostModuleKind,
        label: String,
        eastMeters: Double,
        northMeters: Double,
        heading: Double,
        world: RoverWorld
    ) {
        self.id = id
        self.kind = kind
        self.label = label
        self.eastMeters = eastMeters
        self.northMeters = northMeters
        self.heading = heading
        self.massTonnes = kind.massTonnes
        self.powerKW = kind.powerKW(on: world)
        self.crewCapacity = kind.crewCapacity
        self.usesRTG = (kind == .powerArray) && world.prefersRTG
    }
}

/// Full modular surface outpost state for the active surface world.
public struct SurfaceOutpostState: Hashable, Codable, Sendable {
    public var world: RoverWorld
    public var modules: [SurfaceOutpostModule]

    public init(world: RoverWorld = .mars) {
        self.world = world
        self.modules = []
        self.resetForWorld(world)
    }

    public mutating func resetForWorld(_ world: RoverWorld) {
        self.world = world
        self.modules = [
            SurfaceOutpostModule(
                kind: .habitat,
                label: "\(world.title) Hab 01",
                eastMeters: 10.5,
                northMeters: -14.0,
                heading: 0.35,
                world: world
            ),
            SurfaceOutpostModule(
                kind: .powerArray,
                label: world.prefersRTG ? "RTG Array 01" : "Solar Array 01",
                eastMeters: -11.5,
                northMeters: -10.5,
                heading: -0.45,
                world: world
            ),
            SurfaceOutpostModule(
                kind: .commsRelay,
                label: "Comms Relay 01",
                eastMeters: 19.5,
                northMeters: -4.5,
                heading: 0.90,
                world: world
            )
        ]
    }

    public var totalMassTonnes: Double {
        modules.reduce(0) { $0 + $1.massTonnes }
    }

    public var powerGenerationKW: Double {
        modules.filter { $0.powerKW > 0 }.reduce(0) { $0 + $1.powerKW }
    }

    public var powerDrawKW: Double {
        modules.filter { $0.powerKW < 0 }.reduce(0) { $0 + abs($1.powerKW) }
    }

    public var netPowerKW: Double { powerGenerationKW - powerDrawKW }

    public var crewCapacity: Int {
        modules.reduce(0) { $0 + $1.crewCapacity }
    }

    public var hasCommsRelay: Bool {
        modules.contains { $0.kind == .commsRelay }
    }

    public var commsLinkStatus: String {
        guard hasCommsRelay else { return "Local Only" }
        return netPowerKW >= 0 ? "Locked · High-Gain" : "Low Power"
    }

    public var commsLatencyLabel: String {
        switch world {
        case .luna: "1.3 s"
        case .mars: "12.4 m"
        case .europa: "43.2 m"
        case .titan: "79.6 m"
        }
    }

    @discardableResult
    public mutating func placeModule(_ kind: OutpostModuleKind) -> SurfaceOutpostModule {
        let countOfKind = modules.filter { $0.kind == kind }.count + 1
        let angle = Double(modules.count) * 1.15 + 0.55
        let radius = 18.0 + Double(modules.count) * 4.5
        let east = cos(angle) * radius
        let north = sin(angle) * radius - 8.0
        let label: String
        switch kind {
        case .habitat: label = "\(world.title) Hab 0\(countOfKind)"
        case .powerArray: label = world.prefersRTG ? "RTG Array 0\(countOfKind)" : "Solar Array 0\(countOfKind)"
        case .commsRelay: label = "Comms Relay 0\(countOfKind)"
        }
        let mod = SurfaceOutpostModule(
            kind: kind,
            label: label,
            eastMeters: east,
            northMeters: north,
            heading: angle * 0.5,
            world: world
        )
        modules.append(mod)
        return mod
    }

    @discardableResult
    public mutating func removeLastModule() -> SurfaceOutpostModule? {
        guard modules.count > 1 else { return nil }
        return modules.popLast()
    }
}
