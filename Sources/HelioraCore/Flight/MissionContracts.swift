import Foundation

/// Structured multi-leg orbital-to-surface mission contracts.
public enum OrbitalSurfaceContractID: String, CaseIterable, Codable, Sendable, Identifiable {
    case orbitalStationResupply
    case europaCryoSampleReturn
    case marsAerocaptureRescue

    public var id: String { rawValue }
}

/// One stage inside a multi-leg orbital-to-surface contract.
public struct ContractLeg: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let objective: String
    public let targetBody: BodyID
    public let targetDeltaVMs: Double
    public let payloadDeltaKg: Double
    public var isCompleted: Bool

    public init(
        id: String,
        title: String,
        objective: String,
        targetBody: BodyID,
        targetDeltaVMs: Double,
        payloadDeltaKg: Double,
        isCompleted: Bool = false
    ) {
        self.id = id
        self.title = title
        self.objective = objective
        self.targetBody = targetBody
        self.targetDeltaVMs = targetDeltaVMs
        self.payloadDeltaKg = payloadDeltaKg
        self.isCompleted = isCompleted
    }
}

/// A complete multi-leg orbital-to-surface mission contract with live leg progression.
public struct OrbitalSurfaceContract: Identifiable, Equatable, Sendable {
    public let id: OrbitalSurfaceContractID
    public let title: String
    public let subtitle: String
    public let descentWorld: DescentWorld
    public var legs: [ContractLeg]
    public var activeLegIndex: Int
    public var payloadMassKg: Double
    public let deltaVBudgetMs: Double
    public var deltaVUsedMs: Double

    public var completedCount: Int {
        legs.filter(\.isCompleted).count
    }

    public var progress: Double {
        guard !legs.isEmpty else { return 0 }
        return Double(completedCount) / Double(legs.count)
    }

    public var isComplete: Bool {
        !legs.isEmpty && completedCount == legs.count
    }

    public var activeLeg: ContractLeg? {
        guard legs.indices.contains(activeLegIndex) else { return nil }
        return legs[activeLegIndex]
    }
}

/// Manages multi-leg orbital-to-surface contracts with progression, payload, and delta-v tracking.
public struct OrbitalSurfaceContractEngine: Sendable {
    public private(set) var contracts: [OrbitalSurfaceContract]
    public var activeContractID: OrbitalSurfaceContractID = .marsAerocaptureRescue

    public var activeContract: OrbitalSurfaceContract {
        contracts.first { $0.id == activeContractID } ?? contracts[0]
    }

    public init() {
        contracts = Self.defaultContracts()
    }

    public mutating func select(_ id: OrbitalSurfaceContractID) {
        activeContractID = id
    }

    /// Marks the active leg complete and advances to the next leg.
    @discardableResult
    public mutating func completeCurrentLeg() -> Bool {
        guard let idx = contracts.firstIndex(where: { $0.id == activeContractID }) else { return false }
        var c = contracts[idx]
        guard c.legs.indices.contains(c.activeLegIndex) else { return false }
        if !c.legs[c.activeLegIndex].isCompleted {
            c.legs[c.activeLegIndex].isCompleted = true
            c.deltaVUsedMs += c.legs[c.activeLegIndex].targetDeltaVMs
            c.payloadMassKg = max(0, c.payloadMassKg + c.legs[c.activeLegIndex].payloadDeltaKg)
        }
        if c.activeLegIndex + 1 < c.legs.count {
            c.activeLegIndex += 1
        }
        contracts[idx] = c
        return true
    }

    /// Jumps directly to a leg index, marking prior legs completed and resetting later legs.
    public mutating func jumpToLeg(_ legIndex: Int) {
        guard let idx = contracts.firstIndex(where: { $0.id == activeContractID }) else { return }
        var c = contracts[idx]
        let clamped = min(max(0, legIndex), max(0, c.legs.count - 1))
        var usedDV = 0.0
        var mass = Self.initialPayloadMass(for: c.id)
        for i in c.legs.indices {
            let done = i < clamped
            c.legs[i].isCompleted = done
            if done {
                usedDV += c.legs[i].targetDeltaVMs
                mass = max(0, mass + c.legs[i].payloadDeltaKg)
            }
        }
        c.activeLegIndex = clamped
        c.deltaVUsedMs = usedDV
        c.payloadMassKg = mass
        contracts[idx] = c
    }

    public mutating func reset() {
        contracts = Self.defaultContracts()
    }

    private static func initialPayloadMass(for id: OrbitalSurfaceContractID) -> Double {
        switch id {
        case .orbitalStationResupply: return 1_850.0
        case .europaCryoSampleReturn: return 420.0
        case .marsAerocaptureRescue: return 680.0
        }
    }

    public static func defaultContracts() -> [OrbitalSurfaceContract] {
        [
            OrbitalSurfaceContract(
                id: .orbitalStationResupply,
                title: "Orbital Station Resupply",
                subtitle: "Meridian Dock → Tranquillitatis Base",
                descentWorld: .luna,
                legs: [
                    ContractLeg(id: "resupply-dock", title: "Station Dock", objective: "Hard-dock at Meridian Orbital Station", targetBody: .earth, targetDeltaVMs: 180, payloadDeltaKg: 1_200),
                    ContractLeg(id: "resupply-transfer", title: "Cargo Load", objective: "Transfer 1,200 kg pressurized habitat spares", targetBody: .earth, targetDeltaVMs: 60, payloadDeltaKg: 0),
                    ContractLeg(id: "resupply-deorbit", title: "Lunar Deorbit", objective: "Execute powered descent corridor to Mare Tranquillitatis", targetBody: .moon, targetDeltaVMs: 1_720, payloadDeltaKg: 0),
                    ContractLeg(id: "resupply-deliver", title: "Outpost Delivery", objective: "Touchdown & unload cargo at Tranquillitatis Base", targetBody: .moon, targetDeltaVMs: 240, payloadDeltaKg: -1_200)
                ],
                activeLegIndex: 0,
                payloadMassKg: 1_850,
                deltaVBudgetMs: 2_600,
                deltaVUsedMs: 0
            ),
            OrbitalSurfaceContract(
                id: .europaCryoSampleReturn,
                title: "Europa Cryo-Sample Return",
                subtitle: "Conamara Cryo-Post → Jovian Relay",
                descentWorld: .europa,
                legs: [
                    ContractLeg(id: "europa-descent", title: "Powered Descent", objective: "Vacuum retro-burn to Conamara Chaos ice pad", targetBody: .europa, targetDeltaVMs: 1_480, payloadDeltaKg: 0),
                    ContractLeg(id: "europa-drill", title: "Rover Core Drill", objective: "Extract 180 kg subsurface brine cryo-cores", targetBody: .europa, targetDeltaVMs: 40, payloadDeltaKg: 180),
                    ContractLeg(id: "europa-ascent", title: "Cryo Ascent", objective: "Ascend to 180 km parking orbit", targetBody: .europa, targetDeltaVMs: 1_520, payloadDeltaKg: 0),
                    ContractLeg(id: "europa-dock", title: "Orbital Dock", objective: "Rendezvous & lock samples into orbital lab", targetBody: .europa, targetDeltaVMs: 160, payloadDeltaKg: -180)
                ],
                activeLegIndex: 0,
                payloadMassKg: 420,
                deltaVBudgetMs: 3_600,
                deltaVUsedMs: 0
            ),
            OrbitalSurfaceContract(
                id: .marsAerocaptureRescue,
                title: "Mars Aerocapture Rescue",
                subtitle: "Hyperbolic Entry → Jezero Ridge Outpost",
                descentWorld: .mars,
                legs: [
                    ContractLeg(id: "mars-approach", title: "Entry Interface", objective: "Align 125 km Mars atmospheric entry corridor", targetBody: .mars, targetDeltaVMs: 220, payloadDeltaKg: 0),
                    ContractLeg(id: "mars-aerobrake", title: "Aerobrake Pass", objective: "Shed 2.8 km/s inside thermal shield corridor", targetBody: .mars, targetDeltaVMs: 90, payloadDeltaKg: 0),
                    ContractLeg(id: "mars-landing", title: "Powered Landing", objective: "Retro-touchdown within 500 m of Jezero Ridge Outpost", targetBody: .mars, targetDeltaVMs: 640, payloadDeltaKg: 320)
                ],
                activeLegIndex: 1,
                payloadMassKg: 680,
                deltaVBudgetMs: 1_400,
                deltaVUsedMs: 220
            )
        ]
    }
}
