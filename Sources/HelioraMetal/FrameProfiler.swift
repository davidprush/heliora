import Foundation
import os.signpost

/// Per-frame timing sample captured by the M0/1.16.0 instrumentation harness, including warm-up frames.
public struct FrameTraceSample: Codable, Sendable {
    public var scene: String
    public var frameIndex: Int
    public var isWarmup: Bool
    public var totalMs: Double
    public var sceneBuildMs: Double
    public var encodeMs: Double
    public var gpuMs: Double
    public var pipelineCompiles: Int
    public var terrainCacheBytes: Int
    public var ramBytes: UInt64

    public init(
        scene: String,
        frameIndex: Int,
        isWarmup: Bool,
        totalMs: Double,
        sceneBuildMs: Double,
        encodeMs: Double,
        gpuMs: Double,
        pipelineCompiles: Int,
        terrainCacheBytes: Int,
        ramBytes: UInt64
    ) {
        self.scene = scene
        self.frameIndex = frameIndex
        self.isWarmup = isWarmup
        self.totalMs = totalMs
        self.sceneBuildMs = sceneBuildMs
        self.encodeMs = encodeMs
        self.gpuMs = gpuMs
        self.pipelineCompiles = pipelineCompiles
        self.terrainCacheBytes = terrainCacheBytes
        self.ramBytes = ramBytes
    }
}

/// Summary of cold-start and spike timings for a benchmark run.
public struct ColdStartSummary: Codable, Sendable {
    public var rendererInitMs: Double
    public var firstFrameMs: Double
    public var warmupWorstMs: Double
    public var inFlightWorstMs: Double
    public var framePathPipelineCompiles: Int
    public var spikesOverBudget: Int
    public var budgetMs: Double
}

/// Lightweight per-frame signpost and JSONL trace recorder.
public final class FrameProfiler: @unchecked Sendable {
    public static let signpostLog = OSLog(subsystem: "com.heliora.app", category: "Frame")

    private let lock = NSLock()
    private let fileURL: URL?
    private var handle: FileHandle?
    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return e
    }()
    public private(set) var samples: [FrameTraceSample] = []
    public var firstFrameMs: Double = 0
    private var hasFirstFrame = false

    public init(outputPath: String? = nil) throws {
        if let outputPath {
            let url = URL(fileURLWithPath: outputPath)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: url.path, contents: nil)
            self.fileURL = url
            self.handle = try FileHandle(forWritingTo: url)
        } else {
            self.fileURL = nil
            self.handle = nil
        }
    }

    deinit {
        try? handle?.close()
    }

    public func record(_ sample: FrameTraceSample) {
        lock.lock()
        if !hasFirstFrame {
            hasFirstFrame = true
            firstFrameMs = sample.totalMs
        }
        samples.append(sample)
        if let handle, let data = try? encoder.encode(sample) {
            handle.write(data)
            handle.write(Data([0x0A]))
        }
        lock.unlock()
    }

    public func summary(rendererInitMs: Double, framePathPipelineCompiles: Int, budgetMs: Double = 16.7) -> ColdStartSummary {
        lock.lock()
        let copy = samples
        let first = firstFrameMs
        lock.unlock()
        let warmupWorst = copy.filter(\.isWarmup).map(\.totalMs).max() ?? 0
        let inFlight = copy.filter { !$0.isWarmup }
        let inFlightWorst = inFlight.map(\.totalMs).max() ?? 0
        let spikes = inFlight.filter { $0.totalMs >= budgetMs }.count
        return ColdStartSummary(
            rendererInitMs: rendererInitMs,
            firstFrameMs: first,
            warmupWorstMs: warmupWorst,
            inFlightWorstMs: inFlightWorst,
            framePathPipelineCompiles: framePathPipelineCompiles,
            spikesOverBudget: spikes,
            budgetMs: budgetMs
        )
    }

    public func flush() {
        lock.lock()
        try? handle?.synchronize()
        lock.unlock()
    }
}
