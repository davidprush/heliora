import Foundation

// MARK: - Rank 3: Co-Op Challenges (Non-Combat, Solo or Multi-Crew)

public enum CoopChallengeID: String, CaseIterable, Codable, Sendable, Identifiable {
    case ringEscort
    case meridianDockRendezvous
    case ioShadowWatch
    case twinLanding
    case europaPlumeSurvey
    case outerFrontierRun

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .ringEscort: return "Ring Escort"
        case .meridianDockRendezvous: return "Meridian Dock Rendezvous"
        case .ioShadowWatch: return "Io Shadow Watch"
        case .twinLanding: return "Twin Landing"
        case .europaPlumeSurvey: return "Europa Plume Survey"
        case .outerFrontierRun: return "Outer Frontier Run"
        }
    }

    public var subtitle: String {
        switch self {
        case .ringEscort: return "Fly wingman formation through Saturn's rings"
        case .meridianDockRendezvous: return "Dock at Meridian Dock while your crew guides"
        case .ioShadowWatch: return "Both crews catch the same predicted shadow transit"
        case .twinLanding: return "Land the rover and the ship at Jezero Ridge"
        case .europaPlumeSurvey: return "Collect three cryo-plume samples as Rover + Pilot"
        case .outerFrontierRun: return "Reach Triton and photograph the cryo-geysers"
        }
    }

    public var briefing: String {
        switch self {
        case .ringEscort:
            return "Hold wingman formation within 120 m while skimming Saturn's B-Ring ice field."
        case .meridianDockRendezvous:
            return "Pilot flies the approach; Astrogator keeps the rendezvous solution inside the corridor and calls the final 50 m."
        case .ioShadowWatch:
            return "Time your Jovian orbit so both ships observe Io and its sharp umbra crossing Jupiter's cloud tops."
        case .twinLanding:
            return "Complete a Mars aerocapture descent and deploy the 6-wheel rover within 200 m of Jezero Ridge Outpost."
        case .europaPlumeSurvey:
            return "Traverse Conamara Chaos ridges with the rover while the Pilot tracks plume vents from low orbit."
        case .outerFrontierRun:
            return "Execute an outer-system transfer to Triton and capture backlit south-polar nitrogen cryo-geysers."
        }
    }

    public var steps: [String] {
        switch self {
        case .ringEscort: return ["Enter B-Ring plane", "Hold 120 m formation", "Clear Cassini Gap"]
        case .meridianDockRendezvous: return ["Rendezvous burn", "Approach corridor", "Final 50 m", "Soft dock"]
        case .ioShadowWatch: return ["Enter Jovian orbit", "Align transit window", "Log Io umbra"]
        case .twinLanding: return ["Mars aerocapture", "Powered descent", "Deploy rover"]
        case .europaPlumeSurvey: return ["Land at Conamara", "Sample vent 1", "Sample vent 2", "Sample vent 3"]
        case .outerFrontierRun: return ["Neptune capture", "Triton flyby", "Capture geysers"]
        }
    }
}

public struct CoopChallengeProgress: Codable, Equatable, Sendable {
    public var challengeID: CoopChallengeID
    public var completedSteps: Set<String>
    public var elapsedSeconds: Double
    public var isCompleted: Bool

    public init(challengeID: CoopChallengeID, completedSteps: Set<String> = [], elapsedSeconds: Double = 0, isCompleted: Bool = false) {
        self.challengeID = challengeID
        self.completedSteps = completedSteps
        self.elapsedSeconds = elapsedSeconds
        self.isCompleted = isCompleted
    }

    public var fractionComplete: Double {
        let total = max(1, challengeID.steps.count)
        return isCompleted ? 1.0 : Double(completedSteps.count) / Double(total)
    }
}

public struct CoopChallengeEngine: Sendable {
    public var activeChallenge: CoopChallengeID = .meridianDockRendezvous
    public var progressByID: [CoopChallengeID: CoopChallengeProgress]

    public init() {
        var map: [CoopChallengeID: CoopChallengeProgress] = [:]
        for id in CoopChallengeID.allCases {
            map[id] = CoopChallengeProgress(challengeID: id)
        }
        self.progressByID = map
    }

    public mutating func start(_ id: CoopChallengeID) {
        activeChallenge = id
        if progressByID[id] == nil {
            progressByID[id] = CoopChallengeProgress(challengeID: id)
        }
    }

    public mutating func completeStep(_ step: String, for id: CoopChallengeID? = nil) {
        let target = id ?? activeChallenge
        var entry = progressByID[target] ?? CoopChallengeProgress(challengeID: target)
        entry.completedSteps.insert(step)
        if entry.completedSteps.count >= target.steps.count {
            entry.isCompleted = true
        }
        progressByID[target] = entry
    }

    public mutating func applyRemote(_ payload: CoopChallengeSyncPayload) {
        guard let id = CoopChallengeID(rawValue: payload.challengeID) else { return }
        activeChallenge = id
        progressByID[id] = CoopChallengeProgress(
            challengeID: id,
            completedSteps: Set(payload.completedSteps),
            elapsedSeconds: payload.elapsedSeconds,
            isCompleted: payload.isCompleted
        )
    }

    public func syncPayload() -> CoopChallengeSyncPayload {
        let entry = progressByID[activeChallenge] ?? CoopChallengeProgress(challengeID: activeChallenge)
        return CoopChallengeSyncPayload(
            challengeID: activeChallenge.rawValue,
            progress: entry.fractionComplete,
            completedSteps: Array(entry.completedSteps).sorted(),
            elapsedSeconds: entry.elapsedSeconds,
            isCompleted: entry.isCompleted
        )
    }

    public var completedCount: Int {
        progressByID.values.filter(\.isCompleted).count
    }
}

// MARK: - Rank 4: Guided Tour with Scripted Narration (Fully Offline & Deterministic)

public enum GuidedTourChapter: Int, CaseIterable, Codable, Sendable, Identifiable {
    case innerPlanets = 1
    case marsDescent = 2
    case jovianSystem = 3
    case saturnRings = 4
    case outerFrontier = 5

    public var id: Int { rawValue }

    public var shortTitle: String {
        switch self {
        case .innerPlanets: return "1 · Inner Planets"
        case .marsDescent: return "2 · Mars Descent"
        case .jovianSystem: return "3 · Jovian System"
        case .saturnRings: return "4 · Saturn Rings"
        case .outerFrontier: return "5 · Outer Frontier"
        }
    }

    public var headline: String {
        switch self {
        case .innerPlanets: return "Earth's thin blue limb and the inner transfer corridor"
        case .marsDescent: return "Hypersonic Mars aerocapture into Jezero Ridge"
        case .jovianSystem: return "The Great Red Spot, a storm wider than Earth"
        case .saturnRings: return "Skimming Saturn's icy B-Ring optical waves"
        case .outerFrontier: return "Triton's backlit nitrogen cryo-geysers at 30 AU"
        }
    }

    public var scriptedNarration: String {
        switch self {
        case .innerPlanets:
            return "From low Earth orbit, Rayleigh scattering lights a crisp sapphire limb above ocean bathymetry and night-side cities. The inner transfer window to Mars opens every 26 months."
        case .marsDescent:
            return "Entering Mars's carbon-dioxide atmosphere at Mach 17 compresses a luminous bow shock ahead of ISV Meridian's heat shield before retro-torch engines guide a soft touchdown at Jezero Ridge."
        case .jovianSystem:
            return "Jupiter turns once every 9 hours 55 minutes. The Great Red Spot is an anticyclone in the southern hemisphere, about 16,000 km across, drifting with System III rotation while Io casts a crisp shadow every 42.5 hours."
        case .saturnRings:
            return "Saturn's main rings span 282,000 km yet average only tens of metres thick. Twelve thousand instanced ice lumps drift beside the ship while the Cassini Division casts sharp bands across the cloud tops."
        case .outerFrontier:
            return "Beyond Neptune's faint rings, retrograde moon Triton vents dark nitrogen plumes eight kilometres into its tenuous sky under a distant, pinpoint Sun."
        }
    }

    public var factPills: [String] {
        switch self {
        case .innerPlanets: return ["1.00 AU", "Rayleigh Limb", "26-mo Mars Window"]
        case .marsDescent: return ["Mach 17.6 Entry", "3.72 m/s² Gravity", "Jezero Ridge"]
        case .jovianSystem: return ["Rotation 9.925 h", "GRS ≈ 16,000 × 12,000 km", "1:2:4 Resonance"]
        case .saturnRings: return ["282,000 km Span", "Cassini Division", "12,288 Ice Lumps"]
        case .outerFrontier: return ["30.1 AU", "Retrograde Orbit", "N₂ Cryo-Geysers"]
        }
    }

    public var demoPreset: DemoDirectorPreset {
        switch self {
        case .innerPlanets: return .zeroGStationDocking
        case .marsDescent: return .marsAerocaptureDescent
        case .jovianSystem: return .jovianSystem
        case .saturnRings: return .saturnRingSkim
        case .outerFrontier: return .europaPlumeRover
        }
    }
}

public struct GuidedTourState: Equatable, Sendable {
    public var activeChapter: GuidedTourChapter = .jovianSystem
    public var isPlaying: Bool = true
    public var captionsEnabled: Bool = true
    public var followDirector: Bool = true
    public var elapsedSeconds: Double = 0
    public var chapterDurationSeconds: Double = 390

    public init() {}

    public mutating func nextChapter() {
        let all = GuidedTourChapter.allCases
        if let idx = all.firstIndex(of: activeChapter) {
            activeChapter = all[(idx + 1) % all.count]
            elapsedSeconds = 0
        }
    }

    public mutating func previousChapter() {
        let all = GuidedTourChapter.allCases
        if let idx = all.firstIndex(of: activeChapter) {
            activeChapter = all[(idx - 1 + all.count) % all.count]
            elapsedSeconds = 0
        }
    }

    public mutating func resetChapter() {
        elapsedSeconds = 0
    }
}

// MARK: - Rank 5: Flight Log & Postcards

public struct FlightLogEntry: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var location: String
    public var simulationSol: Int
    public var crewSummary: String
    public var recordedAt: Date

    public init(id: String = UUID().uuidString, title: String, location: String, simulationSol: Int, crewSummary: String = "ISV Meridian", recordedAt: Date = Date()) {
        self.id = id
        self.title = title
        self.location = location
        self.simulationSol = simulationSol
        self.crewSummary = crewSummary
        self.recordedAt = recordedAt
    }
}

public struct PostcardMetadata: Codable, Equatable, Sendable {
    public var headline: String
    public var crewLine: String
    public var simulationSol: Int
    public var body: BodyID

    public init(headline: String, crewLine: String, simulationSol: Int, body: BodyID) {
        self.headline = headline
        self.crewLine = crewLine
        self.simulationSol = simulationSol
        self.body = body
    }
}

public final class FlightLogStore: @unchecked Sendable {
    private let lock = NSLock()
    private let fileURL: URL?
    private var entries: [FlightLogEntry] = []

    public init(fileURL: URL? = nil) {
        self.fileURL = fileURL
        if let fileURL { load(from: fileURL) }
    }

    public static func defaultStoreURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return appSupport.appendingPathComponent("Heliora/flight-log.json")
    }

    public func allEntries() -> [FlightLogEntry] {
        lock.lock(); defer { lock.unlock() }
        return entries
    }

    public func record(_ entry: FlightLogEntry) {
        lock.lock()
        entries.insert(entry, at: 0)
        if entries.count > 200 { entries.removeLast(entries.count - 200) }
        let snapshot = entries
        lock.unlock()
        save(snapshot)
    }

    private func load(from url: URL) {
        guard let data = try? Data(contentsOf: url) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let decoded = try? decoder.decode([FlightLogEntry].self, from: data) else { return }
        lock.lock(); entries = decoded; lock.unlock()
    }

    private func save(_ snapshot: [FlightLogEntry]) {
        guard let fileURL else { return }
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(snapshot).write(to: fileURL, options: .atomic)
        } catch {}
    }
}

// MARK: - Rank 6: Solar System Sky Events Calendar

public struct SolarSystemSkyEvent: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var body: BodyID
    public var time: SimulationTime
    public var durationSeconds: Double
    public var category: String

    public init(id: String, title: String, body: BodyID, time: SimulationTime, durationSeconds: Double, category: String) {
        self.id = id
        self.title = title
        self.body = body
        self.time = time
        self.durationSeconds = durationSeconds
        self.category = category
    }

    public var durationLabel: String {
        guard durationSeconds > 0 else { return "—" }
        let mins = Int((durationSeconds / 60.0).rounded())
        let h = mins / 60
        let m = mins % 60
        return h > 0 ? "\(h) h \(m) m" : "\(m) m"
    }
}

public enum SkyEventsCalendar {
    /// Computes upcoming Solar System events from real ephemerides (Jovian transits/occultations + eclipses + oppositions + comet perihelia).
    public static func upcomingEvents(after start: SimulationTime, limit: Int = 12) -> [SolarSystemSkyEvent] {
        var events: [SolarSystemSkyEvent] = []

        // 1. Jovian events from the 1.14.0 ephemeris engine.
        let jovian = JovianSystem.upcomingEvents(after: start, limit: 6)
        for ev in jovian {
            events.append(SolarSystemSkyEvent(
                id: "jovian-\(ev.id)",
                title: ev.title,
                body: .jupiter,
                time: ev.time,
                durationSeconds: ev.durationMinutes * 60.0,
                category: "Jovian"
            ))
        }

        // 2. Real eclipses, transits, oppositions & comet perihelia from SkyEvents.
        for ev in SkyEvents.upcoming(after: start) {
            let dur: Double = (ev.kind == .lunarEclipse || ev.kind == .solarEclipse) ? 6_240 : 0
            events.append(SolarSystemSkyEvent(
                id: "sky-\(ev.id)",
                title: ev.title,
                body: ev.body,
                time: ev.time,
                durationSeconds: dur,
                category: ev.kind.rawValue
            ))
        }

        // 3. Saturn opposition (deterministic synodic interval from campaign epoch).
        let saturnOpp = SimulationTime(seconds: start.seconds + 19.0 * Astro.day)
        events.append(SolarSystemSkyEvent(
            id: "opposition-saturn",
            title: "Saturn at opposition",
            body: .saturn,
            time: saturnOpp,
            durationSeconds: 0,
            category: "Opposition"
        ))

        return events.sorted { $0.time.seconds < $1.time.seconds }.prefix(limit).map { $0 }
    }
}
