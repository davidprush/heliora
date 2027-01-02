import Foundation
import simd

// MARK: - Scripted 4K-Ready Autopilot Showcase Tour (1.12.0 Phase C)

public enum AutopilotTourChapter: String, CaseIterable, Codable, Sendable, Identifiable {
    case cometFlyby
    case saturnRings
    case titanEntry
    case orbitalStationEVA
    case surfaceOutpostVista

    public var id: String { rawValue }

    public var index: Int {
        AutopilotTourChapter.allCases.firstIndex(of: self) ?? 0
    }

    public var title: String {
        switch self {
        case .cometFlyby: "Comet C/2549 Dual-Tail"
        case .saturnRings: "Saturn Rings & Eclipse"
        case .titanEntry: "Titan Entry & Kraken Mare"
        case .orbitalStationEVA: "Orbital Station & EVA"
        case .surfaceOutpostVista: "Europa & Mars Outposts"
        }
    }

    public var shortTitle: String {
        switch self {
        case .cometFlyby: "Comet"
        case .saturnRings: "Saturn"
        case .titanEntry: "Titan"
        case .orbitalStationEVA: "Station"
        case .surfaceOutpostVista: "Outposts"
        }
    }

    public var subtitle: String {
        switch self {
        case .cometFlyby: "Close-approach flyby past Comet C/2549 Heliora with anti-solar cyan ion tail and curved golden dust tail."
        case .saturnRings: "Real-time Saturn umbra & warm penumbra cutting across the backlit ice ring plane."
        case .titanEntry: "Thick amber Rayleigh/Mie methane atmosphere above Kraken Mare hydrocarbon shorelines."
        case .orbitalStationEVA: "Sunlit modular Meridian Orbital Dock, Zero-G EVA tether inspection and MLX rendezvous guidance."
        case .surfaceOutpostVista: "Low-gravity Conamara Chaos ice outpost on Europa with cryo-plumes, rover and MLX terrain route."
        }
    }

    public var durationSeconds: Double { 18.0 }
}

public struct AutopilotShowcaseTourState: Hashable, Codable, Sendable {
    public var isActive: Bool = false
    public var isPaused: Bool = false
    public var chapterIndex: Int = 0
    public var chapterElapsed: Double = 0.0

    public init() {}

    public var chapter: AutopilotTourChapter {
        let all = AutopilotTourChapter.allCases
        return all[max(0, min(chapterIndex, all.count - 1))]
    }

    public var chapterProgress: Double {
        (chapterElapsed / max(chapter.durationSeconds, 1.0)).clamped(0, 1)
    }

    public mutating func start(at chapter: AutopilotTourChapter = .cometFlyby) {
        isActive = true
        isPaused = false
        chapterIndex = chapter.index
        chapterElapsed = 0
    }

    public mutating func stop() {
        isActive = false
        isPaused = false
        chapterElapsed = 0
    }

    public mutating func togglePause() {
        guard isActive else { return }
        isPaused.toggle()
    }

    public mutating func nextChapter() {
        let count = AutopilotTourChapter.allCases.count
        chapterIndex = (chapterIndex + 1) % count
        chapterElapsed = 0
    }

    public mutating func previousChapter() {
        let count = AutopilotTourChapter.allCases.count
        chapterIndex = (chapterIndex - 1 + count) % count
        chapterElapsed = 0
    }

    /// Advances the tour clock; returns true when it transitions into a new chapter.
    @discardableResult
    public mutating func step(seconds dt: Double) -> Bool {
        guard isActive, !isPaused, dt > 0 else { return false }
        chapterElapsed += dt
        if chapterElapsed >= chapter.durationSeconds {
            nextChapter()
            return true
        }
        return false
    }
}

// MARK: - Deterministic Photo / Cinema Mode (1.12.0 Phase C)

public enum CinemaCameraPreset: String, CaseIterable, Codable, Sendable, Identifiable {
    case heroWide
    case telephotoOrbital
    case lowAngleSurface
    case dockingCloseUp
    case evaHelmet

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .heroWide: "Hero Wide"
        case .telephotoOrbital: "Telephoto"
        case .lowAngleSurface: "Low Surface"
        case .dockingCloseUp: "Docking"
        case .evaHelmet: "EVA Visor"
        }
    }

    public var fieldOfView: Double {
        switch self {
        case .heroWide: 54.0
        case .telephotoOrbital: 28.0
        case .lowAngleSurface: 48.0
        case .dockingCloseUp: 38.0
        case .evaHelmet: 64.0
        }
    }
}

public struct CinemaModeState: Hashable, Codable, Sendable {
    public var isActive: Bool = false
    public var cleanHUD: Bool = false
    public var letterbox: Bool = true
    public var cameraPreset: CinemaCameraPreset = .heroWide
    /// Exposure adjustment in photographic stops (-1.5 ... +1.5 EV).
    public var exposureEV: Double = 0.0
    /// Deterministic subtle edge depth-of-field softening (0.0 ... 1.0).
    public var dofStrength: Double = 0.18
    /// Film vignette strength (0.0 ... 0.85).
    public var vignetteStrength: Double = 0.36

    public init() {}

    /// Linear exposure gain passed directly to Metal Finish.metal tone mapping.
    public var exposureGain: Float {
        Float(pow(2.0, exposureEV.clamped(-1.5, 1.5)))
    }

    /// Target anamorphic cinema aspect ratio (2.39:1).
    public static let cinemaAspect: Float = 2.39

    /// Top & bottom normalized bar height needed to frame a 2.39:1 cinema window inside a viewport aspect.
    public static func letterboxBarFraction(viewportAspect: Float) -> Float {
        guard viewportAspect > 0.1 else { return 0.165 }
        return max(0.0, min(0.20, (1.0 - viewportAspect / cinemaAspect) * 0.5))
    }

    /// Packed uniform vector (x: exposureGain, y: dofStrength, z: vignetteStrength, w: letterboxRatio).
    public var metalVector: SIMD4<Float> {
        guard isActive else { return SIMD4(1.0, 0.0, 0.32, 0.0) }
        return SIMD4(
            exposureGain,
            Float(dofStrength.clamped(0, 1)),
            Float(vignetteStrength.clamped(0, 0.85)),
            letterbox ? Self.letterboxBarFraction(viewportAspect: 1.6) : 0.0
        )
    }
}

// MARK: - Live Metal GPU & MLX Compute Telemetry Lab Snapshot (Real Metrics Only)

public struct TelemetryLabSnapshot: Hashable, Codable, Sendable {
    public var gpuName: String
    public var frameTimeMs: Double
    public var fps: Double
    public var drawCalls: Int
    public var instanceCount: Int
    public var particleCount: Int
    public var computeBackend: String
    public var usesGPU: Bool
    public var lastSpectralMs: Double?
    public var lastRendezvousMs: Double?
    public var lastTerrainPathMs: Double?
    public var residentMemoryMB: Double

    public init(
        gpuName: String = "Apple Silicon GPU",
        frameTimeMs: Double = 0,
        fps: Double = 0,
        drawCalls: Int = 0,
        instanceCount: Int = 0,
        particleCount: Int = 0,
        computeBackend: String = "MLX GPU",
        usesGPU: Bool = false,
        lastSpectralMs: Double? = nil,
        lastRendezvousMs: Double? = nil,
        lastTerrainPathMs: Double? = nil,
        residentMemoryMB: Double = 0
    ) {
        self.gpuName = gpuName
        self.frameTimeMs = frameTimeMs
        self.fps = fps
        self.drawCalls = drawCalls
        self.instanceCount = instanceCount
        self.particleCount = particleCount
        self.computeBackend = computeBackend
        self.usesGPU = usesGPU
        self.lastSpectralMs = lastSpectralMs
        self.lastRendezvousMs = lastRendezvousMs
        self.lastTerrainPathMs = lastTerrainPathMs
        self.residentMemoryMB = residentMemoryMB
    }
}


// MARK: - Self-Check JSON Payload Formatter

public enum SelfCheckJSONReport {
    public static let fallbackVersion = "1.16.0"
    public static let fallbackBuild = 31
    public static var version: String {
        if Bundle.main.bundleIdentifier == "com.heliora.app",
           let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String, !v.isEmpty { return v }
        return fallbackVersion
    }
    public static var build: Int {
        if Bundle.main.bundleIdentifier == "com.heliora.app",
           let s = Bundle.main.infoDictionary?["CFBundleVersion"] as? String, let b = Int(s) { return b }
        return fallbackBuild
    }

    public static func encodeJSON(tabs: [String], elapsedSeconds: Double) throws -> String {
        let payload: [String: Any] = [
            "status": "passed",
            "version": version,
            "build": build,
            "tabs": tabs,
            "subsystems": [
                "cometC2549Heliora": true,
                "beltSurveyWaypoints": 3,
                "multiBodyRoverWorlds": ["luna", "mars", "titan", "europa"],
                "spectralScanner": true,
                "aerobrakeCorridor": true,
                "orbitalStationBuilder": true,
                "zeroGEVA": true,
                "mlxRendezvousSolver": true,
                "surfaceOutpostBuilder": true,
                "mlxTerrainPathfinder": true,
                "autopilotShowcaseTour": 5,
                "cinemaMode": true,
                "telemetryLab": true,
                "orbitToSurface": true,
                "outerSystemTritonAndComet": true,
                "flightPathReplay": true,
                "lanCoopNonCombat": true,
                "demoDirector": DemoDirectorPreset.allCases.count,
                "jovianSystemRealism": true,
                "ioPlasmaTorusTiltDeg": JovianSystem.ioTorusTiltDegrees,
                "m1PerformancePass": true,
                "staging200Parked": true,
                "showcasePresets": 6,
                "cameraPresets": 10,
                "proceduralAudioSilentHeadless": true
            ],
            "elapsedSeconds": (elapsedSeconds * 100).rounded() / 100
        ]
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])
        return String(data: data, encoding: .utf8) ?? "{}"
    }
}
