import Foundation

/// Structured benchmark record emitted by --benchmark-metal when --format json or --format csv is requested.
public struct BenchmarkRecord: Codable, Equatable, Sendable {
    public enum SceneSet: String, Codable, Sendable {
        case core
        case extended
    }

    public var scene: String
    public var set: SceneSet
    public var device: String
    public var width: Int
    public var height: Int
    public var frames: Int
    public var avgMs: Double
    public var p50Ms: Double
    public var p95Ms: Double
    public var p99Ms: Double
    public var maxMs: Double
    public var gpuAvgMs: Double
    public var fps: Double
    public var ramMB: Double
    public var terrainMB: Double

    public init(
        scene: String,
        set: SceneSet,
        device: String,
        width: Int,
        height: Int,
        frames: Int,
        avgMs: Double,
        p50Ms: Double,
        p95Ms: Double,
        p99Ms: Double,
        maxMs: Double,
        gpuAvgMs: Double,
        fps: Double,
        ramMB: Double,
        terrainMB: Double
    ) {
        self.scene = scene
        self.set = set
        self.device = device
        self.width = width
        self.height = height
        self.frames = frames
        self.avgMs = avgMs
        self.p50Ms = p50Ms
        self.p95Ms = p95Ms
        self.p99Ms = p99Ms
        self.maxMs = maxMs
        self.gpuAvgMs = gpuAvgMs
        self.fps = fps
        self.ramMB = ramMB
        self.terrainMB = terrainMB
    }

    public static let csvHeader = "scene,set,device,width,height,frames,avg_ms,p50_ms,p95_ms,p99_ms,max_ms,gpu_avg_ms,fps,ram_mb,terrain_mb"

    public var csvLine: String {
        let escapedScene = "\"\(scene.replacingOccurrences(of: "\"", with: "\"\""))\""
        let escapedDevice = "\"\(device.replacingOccurrences(of: "\"", with: "\"\""))\""
        return String(
            format: "%@,%@,%@,%d,%d,%d,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.2f,%.1f,%.1f",
            escapedScene, set.rawValue, escapedDevice, width, height, frames,
            avgMs, p50Ms, p95Ms, p99Ms, maxMs, gpuAvgMs, fps, ramMB, terrainMB
        )
    }

    public func jsonLine() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(self)
        return String(decoding: data, as: UTF8.self)
    }
}

/// Canonical registry of core and tracked extended benchmark scenes for --benchmark-metal --extended.
public enum BenchmarkCatalog {
    public static let coreScenes: [String] = [
        "Flight, low Earth orbit",
        "Solar Orrery",
        "Flight, full systems",
        "Solar Orrery with contacts",
        "Earth, full screen",
        "Saturn and its rings",
        "Jovian System (GRS, Aurora & Io Torus)",
        "Jovian System (Io Plasma Torus)"
    ]

    /// Extended scenes tracked against the 16.7 ms p95 M1 budget in 1.15.0.
    public static let trackedExtendedScenes: [String] = [
        "Entry over Earth",
        "cinema entry-earth",
        "Showcase, the outer frontier",
        "Preset, Live MLX transfer sweep",
        "Preset, Auroras & solar wind",
        "Preset, Live MLX transfer sweep, seat 3",
        "Preset, Earth atmospheric entry, seat 3",
        "Preset, Venus atmospheric entry, seat 3",
        "63-earth-sea-hover"
    ]

    /// Classifies a set of same-scene GPU averages into bimodal fast/slow clock modes.
    public static func classifyClockModes(gpuAverages: [Double]) -> [String] {
        guard let lo = gpuAverages.min(), let hi = gpuAverages.max(), gpuAverages.count >= 2 else {
            return gpuAverages.map { _ in "fast" }
        }
        // Only split into fast/slow when the spread exceeds 8% of the minimum GPU time.
        guard (hi - lo) / max(lo, 0.01) > 0.08 else {
            return gpuAverages.map { _ in "fast" }
        }
        let midpoint = (lo + hi) * 0.5
        return gpuAverages.map { $0 <= midpoint ? "fast" : "slow" }
    }
}
