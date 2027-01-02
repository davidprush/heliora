import Foundation

/// Unified visual quality profile shared by the interactive app and the headless benchmark harness.
/// Quality affects visuals only; physics, ephemerides, collisions, and co-op state are identical across tiers.
public struct RenderQualityProfile: Equatable, Hashable, Codable, Sendable {
    public var tier: QualityTier
    public var name: String
    /// Base internal render scale before any scene detail reduction.
    public var internalScale: Double
    /// When false (High tier), removes the 0.84/0.76 per-scene reductions so every scene renders at 1.0.
    public var allowSceneDetailReduction: Bool
    /// Atmospheric ray-march step count (6, 10, 16, or 28 for photo export).
    public var atmosphereSteps: Int
    /// MSAA sample count (4 or 2).
    public var samples: Int
    /// Shadow map resolution in pixels.
    public var shadowMapSize: Int
    /// Maximum texture anisotropy (4, 8, or 16).
    public var anisotropy: Int
    /// Terrain tile cache limit in bytes.
    public var terrainCacheLimitBytes: Int
    /// Terrain per-frame streaming CPU time budget in ms.
    public var streamingTimeBudgetMs: Double
    /// Terrain per-frame streaming byte budget.
    public var streamingByteBudget: Int
    /// Maximum terrain patches generated per frame.
    public var maxPatchesPerFrame: Int
    /// MLX GPU cache limit in MB.
    public var mlxCacheLimitMB: Int
    /// Target live sweep display updates per second in showcase mode.
    public var liveSweepUpdateHz: Double

    public static let classic = RenderQualityProfile(
        tier: .classic,
        name: "Classic",
        internalScale: 1.0,
        allowSceneDetailReduction: true,
        atmosphereSteps: 10,
        samples: 4,
        shadowMapSize: 2048,
        anisotropy: 8,
        terrainCacheLimitBytes: 768 * 1024 * 1024,
        streamingTimeBudgetMs: 1.0,
        streamingByteBudget: 8 * 1024 * 1024,
        maxPatchesPerFrame: 6,
        mlxCacheLimitMB: 64,
        liveSweepUpdateHz: 0.5
    )

    public static let essential = RenderQualityProfile(
        tier: .essential,
        name: "Essential",
        internalScale: 0.72,
        allowSceneDetailReduction: true,
        atmosphereSteps: 6,
        samples: 4,
        shadowMapSize: 1024,
        anisotropy: 4,
        terrainCacheLimitBytes: 512 * 1024 * 1024,
        streamingTimeBudgetMs: 0.75,
        streamingByteBudget: 4 * 1024 * 1024,
        maxPatchesPerFrame: 4,
        mlxCacheLimitMB: 64,
        liveSweepUpdateHz: 0.5
    )

    public static let balanced = RenderQualityProfile(
        tier: .balanced,
        name: "Balanced",
        internalScale: 1.0,
        allowSceneDetailReduction: true,
        atmosphereSteps: 10,
        samples: 4,
        shadowMapSize: 2048,
        anisotropy: 8,
        terrainCacheLimitBytes: 768 * 1024 * 1024,
        streamingTimeBudgetMs: 1.0,
        streamingByteBudget: 8 * 1024 * 1024,
        maxPatchesPerFrame: 6,
        mlxCacheLimitMB: 64,
        liveSweepUpdateHz: 0.75
    )

    public static let high = RenderQualityProfile(
        tier: .high,
        name: "High",
        internalScale: 1.0,
        allowSceneDetailReduction: false,
        atmosphereSteps: 16,
        samples: 4,
        shadowMapSize: 3072,
        anisotropy: 16,
        terrainCacheLimitBytes: 1280 * 1024 * 1024,
        streamingTimeBudgetMs: 1.0,
        streamingByteBudget: 8 * 1024 * 1024,
        maxPatchesPerFrame: 6,
        mlxCacheLimitMB: 64,
        liveSweepUpdateHz: 1.0
    )

    /// High 120 Hz configuration tuned for an 8.33 ms frame budget on M5-class Macs.
    public static let high120 = RenderQualityProfile(
        tier: .high,
        name: "High 120",
        internalScale: 0.92,
        allowSceneDetailReduction: true,
        atmosphereSteps: 10,
        samples: 4,
        shadowMapSize: 2048,
        anisotropy: 16,
        terrainCacheLimitBytes: 1280 * 1024 * 1024,
        streamingTimeBudgetMs: 0.85,
        streamingByteBudget: 6 * 1024 * 1024,
        maxPatchesPerFrame: 5,
        mlxCacheLimitMB: 64,
        liveSweepUpdateHz: 1.0
    )

    public static func forTier(_ tier: QualityTier, highRefresh: Bool = false) -> RenderQualityProfile {
        switch tier {
        case .essential: return .essential
        case .balanced: return .balanced
        case .high: return highRefresh ? .high120 : .high
        case .classic: return .classic
        }
    }
}

/// Frame-rate cap mode offered in Settings -> Graphics. Default is 60 fps.
public enum FrameCapMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case automatic
    case fps30
    case fps60
    case fps120

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .automatic: return "Automatic"
        case .fps30: return "30"
        case .fps60: return "60"
        case .fps120: return "120"
        }
    }

    public static func fromLegacyCap(_ cap: Int) -> FrameCapMode {
        switch cap {
        case ...35: return .fps30
        case 100...: return .fps120
        default: return .fps60
        }
    }

    public var legacyCap: Int {
        switch self {
        case .fps30: return 30
        case .fps60, .automatic: return 60
        case .fps120: return 120
        }
    }
}

/// Hysteresis-based adaptive quality controller that protects frame pacing on Essential and 120 Hz modes.
public struct AdaptiveQualityController: Sendable {
    public private(set) var scaleMultiplier: Double = 1.0
    public private(set) var steppedDownFrom120: Bool = false
    private var overBudgetSeconds: Double = 0
    private var headroomSeconds: Double = 0

    public init() {}

    /// Updates adaptation state given the latest frame time (ms), target budget (ms), elapsed dt (s),
    /// thermal state, and Low Power Mode flag. Never drops scale below 0.67.
    public mutating func observe(
        frameMs: Double,
        budgetMs: Double,
        dt: Double,
        is120Hz: Bool = false,
        lowPowerMode: Bool = false,
        thermalSerious: Bool = false
    ) {
        let clampedDt = min(max(dt, 0.001), 0.25)
        let pressure = frameMs > budgetMs * 0.96 || lowPowerMode || thermalSerious
        if pressure {
            overBudgetSeconds += clampedDt
            headroomSeconds = 0
            if overBudgetSeconds >= 2.0 {
                overBudgetSeconds = 0
                if scaleMultiplier > 0.72 {
                    scaleMultiplier = max(0.67, scaleMultiplier - 0.06)
                } else if is120Hz {
                    steppedDownFrom120 = true
                }
            }
        } else if frameMs < budgetMs * 0.78 {
            headroomSeconds += clampedDt
            overBudgetSeconds = 0
            if headroomSeconds >= 10.0 {
                headroomSeconds = 0
                if steppedDownFrom120 {
                    steppedDownFrom120 = false
                } else if scaleMultiplier < 1.0 {
                    scaleMultiplier = min(1.0, scaleMultiplier + 0.06)
                }
            }
        } else {
            overBudgetSeconds = max(0, overBudgetSeconds - clampedDt * 0.5)
        }
    }

    public mutating func reset() {
        scaleMultiplier = 1.0
        steppedDownFrom120 = false
        overBudgetSeconds = 0
        headroomSeconds = 0
    }
}
