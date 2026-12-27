import Foundation
import simd

/// Modular orbital station building blocks for interactive 2549 station assembly.
public enum StationModuleKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case truss
    case habitat
    case solarRadiator
    case dockingBay

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .truss: "Structural Truss"
        case .habitat: "Habitat Ring"
        case .solarRadiator: "Solar & Radiator"
        case .dockingBay: "Docking Bay"
        }
    }

    public var shortTitle: String {
        switch self {
        case .truss: "Truss"
        case .habitat: "Habitat"
        case .solarRadiator: "Solar"
        case .dockingBay: "Dock Bay"
        }
    }

    public var massTonnes: Double {
        switch self {
        case .truss: 18.5
        case .habitat: 64.0
        case .solarRadiator: 14.0
        case .dockingBay: 22.0
        }
    }

    /// Positive generates power; negative draws power (kW).
    public var powerKW: Double {
        switch self {
        case .truss: -2.0
        case .habitat: -28.0
        case .solarRadiator: 95.0
        case .dockingBay: -6.0
        }
    }

    /// Positive rejects heat; negative adds heat load (kW).
    public var thermalKW: Double {
        switch self {
        case .truss: 8.0
        case .habitat: -14.0
        case .solarRadiator: 42.0
        case .dockingBay: -4.0
        }
    }

    public var crewCapacity: Int {
        switch self {
        case .truss: 0
        case .habitat: 12
        case .solarRadiator: 0
        case .dockingBay: 2
        }
    }

    public var spanMeters: Double {
        switch self {
        case .truss: 24.0
        case .habitat: 22.0
        case .solarRadiator: 34.0
        case .dockingBay: 16.0
        }
    }
}

public enum DockingBayState: String, Codable, Sendable, Equatable {
    case undocked
    case approaching
    case softCapture
    case hardDocked

    public var title: String {
        switch self {
        case .undocked: "Undocked"
        case .approaching: "Approach"
        case .softCapture: "Soft Capture"
        case .hardDocked: "Hard Docked"
        }
    }
}

/// An attachment or vessel-docking port on the modular orbital station.
public struct StationPort: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public var label: String
    /// Position in station-local axes (+x forward, +y port/left, +z zenith), in metres.
    public var localPositionMeters: SIMD3<Double>
    /// Outward unit normal of the port in station-local axes.
    public var axis: SIMD3<Double>
    public var occupiedByModuleID: UUID?
    public var isDockingBay: Bool
    public var dockedVessel: String?

    public var isOpen: Bool { occupiedByModuleID == nil }

    public init(
        id: String,
        label: String,
        localPositionMeters: SIMD3<Double>,
        axis: SIMD3<Double>,
        occupiedByModuleID: UUID? = nil,
        isDockingBay: Bool = false,
        dockedVessel: String? = nil
    ) {
        self.id = id
        self.label = label
        self.localPositionMeters = localPositionMeters
        self.axis = simd_length(axis) > 1e-6 ? simd_normalize(axis) : SIMD3(1, 0, 0)
        self.occupiedByModuleID = occupiedByModuleID
        self.isDockingBay = isDockingBay
        self.dockedVessel = dockedVessel
    }
}

/// One installed module in an orbital station assembly.
public struct StationModule: Hashable, Codable, Sendable, Identifiable {
    public let id: UUID
    public let kind: StationModuleKind
    public var label: String
    public let attachedToPortID: String
    public let localPositionMeters: SIMD3<Double>
    public let axis: SIMD3<Double>
    public let massTonnes: Double
    public let powerKW: Double
    public let thermalKW: Double
    public let crewCapacity: Int

    public init(
        id: UUID = UUID(),
        kind: StationModuleKind,
        label: String,
        attachedToPortID: String,
        localPositionMeters: SIMD3<Double>,
        axis: SIMD3<Double>
    ) {
        self.id = id
        self.kind = kind
        self.label = label
        self.attachedToPortID = attachedToPortID
        self.localPositionMeters = localPositionMeters
        self.axis = simd_length(axis) > 1e-6 ? simd_normalize(axis) : SIMD3(1, 0, 0)
        self.massTonnes = kind.massTonnes
        self.powerKW = kind.powerKW
        self.thermalKW = kind.thermalKW
        self.crewCapacity = kind.crewCapacity
    }
}

/// Full interactive orbital station construction state: module graph, open ports, docking bays, mass/power/thermal budgets.
public struct OrbitalStationAssembly: Hashable, Codable, Sendable {
    public var station: StationID
    public var modules: [StationModule]
    public var ports: [StationPort]
    public var activeDockingBayIndex: Int
    public var dockState: DockingBayState
    public var revision: Int

    public init(station: StationID = .meridianDock) {
        self.station = station
        self.modules = []
        self.ports = []
        self.activeDockingBayIndex = 0
        self.dockState = .undocked
        self.revision = 1
        self.resetToBaseline()
    }

    public mutating func resetToBaseline() {
        modules.removeAll()
        ports = [
            StationPort(id: "core-fwd", label: "Bay 1 · Forward", localPositionMeters: SIMD3(18, 0, 0), axis: SIMD3(1, 0, 0), isDockingBay: true),
            StationPort(id: "core-aft", label: "Aft Spine", localPositionMeters: SIMD3(-16, 0, 0), axis: SIMD3(-1, 0, 0), isDockingBay: false),
            StationPort(id: "core-port", label: "Port Truss", localPositionMeters: SIMD3(-8, 10, 0), axis: SIMD3(0, 1, 0), isDockingBay: false),
            StationPort(id: "core-stbd", label: "Starboard Truss", localPositionMeters: SIMD3(-8, -10, 0), axis: SIMD3(0, -1, 0), isDockingBay: false),
            StationPort(id: "core-zenith", label: "Zenith Node", localPositionMeters: SIMD3(-2, 0, 10), axis: SIMD3(0, 0, 1), isDockingBay: false),
            StationPort(id: "core-nadir", label: "Nadir Node", localPositionMeters: SIMD3(-2, 0, -10), axis: SIMD3(0, 0, -1), isDockingBay: false)
        ]
        activeDockingBayIndex = 0
        dockState = .undocked
        // Assemble an iconic, balanced baseline station:
        // Aft spine truss, pressurized habitat ring, twin solar/radiator wings, and a zenith expansion docking bay.
        _ = attachModule(.truss, toPortID: "core-aft")
        _ = attachModule(.habitat, toPortID: "core-nadir")
        _ = attachModule(.solarRadiator, toPortID: "core-port")
        _ = attachModule(.solarRadiator, toPortID: "core-stbd")
        _ = attachModule(.dockingBay, toPortID: "core-zenith")
        revision += 1
    }

    public var totalMassTonnes: Double {
        // 45 t core node + installed modules
        45.0 + modules.reduce(0) { $0 + $1.massTonnes }
    }

    public var powerGenerationKW: Double {
        24.0 + modules.filter { $0.powerKW > 0 }.reduce(0) { $0 + $1.powerKW }
    }

    public var powerDrawKW: Double {
        12.0 + modules.filter { $0.powerKW < 0 }.reduce(0) { $0 + abs($1.powerKW) }
    }

    public var netPowerKW: Double { powerGenerationKW - powerDrawKW }

    public var thermalMarginKW: Double {
        18.0 + modules.reduce(0) { $0 + $1.thermalKW }
    }

    public var crewCapacity: Int {
        4 + modules.reduce(0) { $0 + $1.crewCapacity }
    }

    public var openConstructionPorts: [StationPort] {
        ports.filter { $0.isOpen && !$0.isDockingBay }
    }

    public var dockingBays: [StationPort] {
        ports.filter { $0.isDockingBay }
    }

    public var activeDockingBay: StationPort? {
        let bays = dockingBays
        guard !bays.isEmpty else { return nil }
        return bays[activeDockingBayIndex % bays.count]
    }

    /// Stable hash signature used by the Metal renderer to cache/rebuild dynamic station geometry.
    public var meshSignature: Int {
        var hasher = Hasher()
        hasher.combine(station)
        hasher.combine(modules.count)
        for m in modules {
            hasher.combine(m.kind)
            hasher.combine(Int((m.localPositionMeters.x * 10).rounded()))
            hasher.combine(Int((m.localPositionMeters.y * 10).rounded()))
            hasher.combine(Int((m.localPositionMeters.z * 10).rounded()))
        }
        hasher.combine(activeDockingBayIndex)
        hasher.combine(dockState)
        return hasher.finalize()
    }

    @discardableResult
    public mutating func attachModule(_ kind: StationModuleKind, toPortID: String? = nil) -> StationModule? {
        let idx: Int?
        if let portID = toPortID {
            idx = ports.firstIndex(where: { $0.id == portID && $0.isOpen })
        } else {
            idx = ports.firstIndex(where: { $0.isOpen && !$0.isDockingBay }) ?? ports.firstIndex(where: { $0.isOpen })
        }
        guard let portIndex = idx else { return nil }
        let port = ports[portIndex]
        let countOfKind = modules.filter { $0.kind == kind }.count + 1
        let module = StationModule(
            kind: kind,
            label: "\(kind.shortTitle) \(countOfKind)",
            attachedToPortID: port.id,
            localPositionMeters: port.localPositionMeters,
            axis: port.axis
        )
        ports[portIndex].occupiedByModuleID = module.id
        modules.append(module)

        // Expose downstream ports depending on module kind
        let tip = port.localPositionMeters + port.axis * kind.spanMeters
        let suffix = modules.count
        switch kind {
        case .truss:
            let sideA = abs(port.axis.z) < 0.85 ? simd_normalize(simd_cross(port.axis, SIMD3(0, 0, 1))) : SIMD3(1, 0, 0)
            ports.append(StationPort(id: "truss-\(suffix)-end", label: "Truss \(countOfKind) End", localPositionMeters: tip, axis: port.axis, isDockingBay: false))
            ports.append(StationPort(id: "truss-\(suffix)-port", label: "Truss \(countOfKind) Port", localPositionMeters: port.localPositionMeters + port.axis * (kind.spanMeters * 0.55) + sideA * 4.5, axis: sideA, isDockingBay: false))
            ports.append(StationPort(id: "truss-\(suffix)-stbd", label: "Truss \(countOfKind) Stbd", localPositionMeters: port.localPositionMeters + port.axis * (kind.spanMeters * 0.55) - sideA * 4.5, axis: -sideA, isDockingBay: false))
        case .habitat:
            ports.append(StationPort(id: "hab-\(suffix)-end", label: "Hab \(countOfKind) Node", localPositionMeters: port.localPositionMeters + port.axis * 16.0, axis: port.axis, isDockingBay: false))
        case .dockingBay:
            let bayNum = dockingBays.count + 1
            ports.append(StationPort(id: "bay-\(suffix)-dock", label: "Bay \(bayNum) · \(port.label)", localPositionMeters: port.localPositionMeters + port.axis * 14.0, axis: port.axis, isDockingBay: true))
        case .solarRadiator:
            break
        }
        revision += 1
        return module
    }

    @discardableResult
    public mutating func detachLastModule() -> StationModule? {
        guard let last = modules.popLast() else { return nil }
        if let portIdx = ports.firstIndex(where: { $0.id == last.attachedToPortID }) {
            ports[portIdx].occupiedByModuleID = nil
        }
        // Remove any child ports created by this module that are unoccupied
        let prefix = last.kind == .truss ? "truss-\(modules.count + 1)-" :
                     last.kind == .habitat ? "hab-\(modules.count + 1)-" :
                     last.kind == .dockingBay ? "bay-\(modules.count + 1)-" : ""
        if !prefix.isEmpty {
            ports.removeAll { $0.id.hasPrefix(prefix) && $0.isOpen }
        }
        let bayCount = max(dockingBays.count, 1)
        activeDockingBayIndex = activeDockingBayIndex % bayCount
        revision += 1
        return last
    }

    public mutating func cycleActiveDockingBay() {
        let bays = dockingBays
        guard !bays.isEmpty else { return }
        activeDockingBayIndex = (activeDockingBayIndex + 1) % bays.count
        revision += 1
    }

    public mutating func setDockState(_ state: DockingBayState, vessel: String? = "ISV Meridian") {
        dockState = state
        let bays = dockingBays
        if let active = activeDockingBay, let idx = ports.firstIndex(where: { $0.id == active.id }) {
            for i in ports.indices where ports[i].isDockingBay {
                ports[i].dockedVessel = nil
            }
            if state == .softCapture || state == .hardDocked {
                ports[idx].dockedVessel = vessel
            }
        } else if bays.isEmpty {
            dockState = .undocked
        }
        revision += 1
    }
}
