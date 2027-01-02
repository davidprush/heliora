import Foundation
import simd

/// Three curated, illustrative 2549 exploration expeditions built on Heliora's maneuver, aerobrake, and postcard systems.
public enum ExpeditionID: String, CaseIterable, Codable, Identifiable, Sendable {
    case earthToMoon
    case marsDescent
    case saturnBacklitRings

    public var id: String { rawValue }
}

public struct ExpeditionObjective: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var isComplete: Bool
    public var readingLabel: String
    public var readingValue: String

    public init(id: String, title: String, isComplete: Bool = false, readingLabel: String, readingValue: String) {
        self.id = id
        self.title = title
        self.isComplete = isComplete
        self.readingLabel = readingLabel
        self.readingValue = readingValue
    }
}

public struct ExpeditionDefinition: Identifiable, Equatable, Sendable {
    public var id: ExpeditionID
    public var title: String
    public var subtitle: String
    public var briefing: String
    public var disclaimer: String
    public var startBody: BodyID
    public var targetBody: BodyID
    public var startAltitudeKm: Double
    public var simulationSol: Int
    public var defaultObjectives: [ExpeditionObjective]

    public static let all: [ExpeditionDefinition] = [
        ExpeditionDefinition(
            id: .earthToMoon,
            title: "Earth to the Moon",
            subtitle: "Trans-lunar transfer & Earthrise",
            briefing: "Depart low Earth orbit on a trans-lunar injection, observe the waning crescent Moon along the coast, and frame Earthrise over the lunar limb.",
            disclaimer: "Illustrative 2549 mission profile (not a historical replay).",
            startBody: .earth,
            targetBody: .moon,
            startAltitudeKm: 420,
            simulationSol: 14,
            defaultObjectives: [
                ExpeditionObjective(id: "tli-plan", title: "Plan trans-lunar transfer", readingLabel: "Est. TLI Δv", readingValue: "3.12 km/s"),
                ExpeditionObjective(id: "crescent", title: "Observe lunar crescent phase", readingLabel: "Phase angle", readingValue: "118°"),
                ExpeditionObjective(id: "earthrise", title: "Frame Earthrise over lunar limb", readingLabel: "Light delay", readingValue: "1.28 s")
            ]
        ),
        ExpeditionDefinition(
            id: .marsDescent,
            title: "Mars Descent",
            subtitle: "Aerobrake corridor & landing",
            briefing: "Enter Mars orbit, verify the atmospheric aerobrake corridor with the live solver, and touch down near Jezero Crater.",
            disclaimer: "Illustrative 2549 entry profile (not a historical replay).",
            startBody: .mars,
            targetBody: .mars,
            startAltitudeKm: 320,
            simulationSol: 88,
            defaultObjectives: [
                ExpeditionObjective(id: "corridor", title: "Verify aerobrake corridor", readingLabel: "Entry periapsis", readingValue: "44.0 km"),
                ExpeditionObjective(id: "peak-heat", title: "Hold thermal shield within margin", readingLabel: "Peak flux", readingValue: "48 W/cm²"),
                ExpeditionObjective(id: "touchdown", title: "Land near Jezero landmark", readingLabel: "Surface g", readingValue: "3.72 m/s²")
            ]
        ),
        ExpeditionDefinition(
            id: .saturnBacklitRings,
            title: "Saturn's Backlit Rings",
            subtitle: "Umbra, penumbra & postcard",
            briefing: "Navigate into Saturn's shadow cone with the Sun behind the planet, compare umbra and penumbra across the main rings, and save a postcard.",
            disclaimer: "Illustrative 2549 observatory flight (not a historical replay).",
            startBody: .saturn,
            targetBody: .saturn,
            startAltitudeKm: 185_000,
            simulationSol: 242,
            defaultObjectives: [
                ExpeditionObjective(id: "backlit", title: "Reach Sun-behind-Saturn viewpoint", readingLabel: "Solar phase", readingValue: "172°"),
                ExpeditionObjective(id: "shadow", title: "Compare ring umbra and penumbra", readingLabel: "Ring optical depth", readingValue: "τ = 0.85"),
                ExpeditionObjective(id: "postcard", title: "Save a backlit rings postcard", readingLabel: "Solar distance", readingValue: "9.54 AU")
            ]
        )
    ]

    public static func definition(for id: ExpeditionID) -> ExpeditionDefinition {
        all.first { $0.id == id } ?? all[0]
    }
}

/// Optional additive v2 co-op cue payload so hosts can share an expedition without breaking 1.15.0 peers.
public struct ExpeditionSyncCue: Codable, Equatable, Sendable {
    public var expeditionID: ExpeditionID
    public var stepIndex: Int
    public var action: String // "start", "advance", "complete", "exit"

    public init(expeditionID: ExpeditionID, stepIndex: Int = 0, action: String = "start") {
        self.expeditionID = expeditionID
        self.stepIndex = stepIndex
        self.action = action
    }
}

/// Manages the active expedition, saved previous flight restoration, and Flight Log completion entries.
public struct ExpeditionSession: Equatable, Sendable {
    public var active: ExpeditionDefinition?
    public var objectives: [ExpeditionObjective] = []
    public var savedFlightBeforeExpedition: SavedFlight?
    public var isCoopViewer: Bool = false
    public var completedIDs: Set<ExpeditionID> = []

    public init() {}

    public var isActive: Bool { active != nil }
    public var allObjectivesComplete: Bool { !objectives.isEmpty && objectives.allSatisfy(\.isComplete) }

    public mutating func start(
        _ id: ExpeditionID,
        savingCurrentFlight current: SavedFlight,
        asCoopViewer: Bool = false
    ) {
        if savedFlightBeforeExpedition == nil {
            savedFlightBeforeExpedition = current
        }
        let def = ExpeditionDefinition.definition(for: id)
        active = def
        objectives = def.defaultObjectives
        isCoopViewer = asCoopViewer
    }

    public mutating func completeObjective(_ objectiveID: String) {
        guard let idx = objectives.firstIndex(where: { $0.id == objectiveID }) else { return }
        objectives[idx].isComplete = true
    }

    /// Marks the active expedition completed and returns a FlightLogEntry to append.
    public mutating func finishAndRecord(crewSummary: String = "ISV Meridian") -> FlightLogEntry? {
        guard let def = active else { return nil }
        for i in objectives.indices { objectives[i].isComplete = true }
        completedIDs.insert(def.id)
        return FlightLogEntry(
            title: "Expedition Complete: \(def.title)",
            location: def.targetBody.name,
            simulationSol: def.simulationSol,
            crewSummary: crewSummary
        )
    }

    /// Exits the expedition (or leaves as a co-op viewer) and returns the saved flight to restore.
    public mutating func exit() -> SavedFlight? {
        let restored = savedFlightBeforeExpedition
        active = nil
        objectives = []
        savedFlightBeforeExpedition = nil
        isCoopViewer = false
        return restored
    }
}
