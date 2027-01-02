import CryptoKit
import Foundation
import Metal

/// Key identifying a compiled Metal binary archive. Any change in OS, GPU, or shader bytes invalidates the archive.
public struct PipelineArchiveKey: Equatable, Hashable, Sendable {
    public let osVersion: String
    public let gpuName: String
    public let shaderDigest: String

    public init(osVersion: String, gpuName: String, shaderDigest: String) {
        self.osVersion = osVersion
        self.gpuName = gpuName
        self.shaderDigest = shaderDigest
    }

    public var filename: String {
        let raw = "\(osVersion)|\(gpuName)|\(shaderDigest)"
        let digest = SHA256.hash(data: Data(raw.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        return "heliora-pipelines-\(digest).metallib.archive"
    }

    public static func current(device: MTLDevice, shaderBytes: Data?) -> PipelineArchiveKey {
        let os = ProcessInfo.processInfo.operatingSystemVersionString
        let digest: String
        if let shaderBytes, !shaderBytes.isEmpty {
            digest = SHA256.hash(data: shaderBytes).prefix(16).map { String(format: "%02x", $0) }.joined()
        } else {
            digest = "runtime-source-fallback"
        }
        return PipelineArchiveKey(osVersion: os, gpuName: device.name, shaderDigest: digest)
    }
}

/// Manages persistent MTLBinaryArchive caching and prewarming so pipeline compilation never occurs on the frame path.
public final class PipelineRegistry: @unchecked Sendable {
    public let device: MTLDevice
    public let key: PipelineArchiveKey
    public let archiveURL: URL?
    public private(set) var archive: MTLBinaryArchive?
    public private(set) var loadedExistingArchive: Bool = false
    private let lock = NSLock()
    private var dirty = false
    public private(set) var registeredRenderPipelines = 0
    public private(set) var registeredComputePipelines = 0

    public init(device: MTLDevice, key: PipelineArchiveKey, cacheDirectory: URL? = nil) {
        self.device = device
        self.key = key
        let baseDir: URL? = cacheDirectory ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("com.heliora.app/PipelineArchives", isDirectory: true)
        if let baseDir {
            try? FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)
            let url = baseDir.appendingPathComponent(key.filename)
            self.archiveURL = url
            // Remove stale archive files from older OS/GPU/shader keys in the same folder.
            if let entries = try? FileManager.default.contentsOfDirectory(at: baseDir, includingPropertiesForKeys: nil) {
                for entry in entries where entry.lastPathComponent.hasPrefix("heliora-pipelines-") && entry.lastPathComponent != key.filename {
                    try? FileManager.default.removeItem(at: entry)
                }
            }
            let desc = MTLBinaryArchiveDescriptor()
            if FileManager.default.fileExists(atPath: url.path) {
                desc.url = url
                if let loaded = try? device.makeBinaryArchive(descriptor: desc) {
                    self.archive = loaded
                    self.loadedExistingArchive = true
                    return
                }
                // Corrupt or incompatible archive — remove and recreate cleanly.
                try? FileManager.default.removeItem(at: url)
            }
            let fresh = MTLBinaryArchiveDescriptor()
            self.archive = try? device.makeBinaryArchive(descriptor: fresh)
        } else {
            self.archiveURL = nil
            self.archive = nil
        }
    }

    public func makeRenderPipeline(descriptor: MTLRenderPipelineDescriptor) throws -> MTLRenderPipelineState {
        lock.lock()
        registeredRenderPipelines += 1
        if let archive {
            descriptor.binaryArchives = [archive]
            let added = (try? archive.addRenderPipelineFunctions(descriptor: descriptor)) != nil
            if added { dirty = true }
        }
        lock.unlock()
        return try device.makeRenderPipelineState(descriptor: descriptor)
    }

    public func makeRenderPipelineAsync(descriptor: MTLRenderPipelineDescriptor, completion: @escaping @Sendable (MTLRenderPipelineState?) -> Void) {
        lock.lock()
        registeredRenderPipelines += 1
        if let archive {
            descriptor.binaryArchives = [archive]
            let added = (try? archive.addRenderPipelineFunctions(descriptor: descriptor)) != nil
            if added { dirty = true }
        }
        lock.unlock()
        device.makeRenderPipelineState(descriptor: descriptor) { state, _ in completion(state) }
    }

    public func makeComputePipeline(function: MTLFunction) throws -> MTLComputePipelineState {
        let desc = MTLComputePipelineDescriptor()
        desc.computeFunction = function
        lock.lock()
        registeredComputePipelines += 1
        if let archive {
            desc.binaryArchives = [archive]
            let added = (try? archive.addComputePipelineFunctions(descriptor: desc)) != nil
            if added { dirty = true }
        }
        lock.unlock()
        return try device.makeComputePipelineState(descriptor: desc, options: [], reflection: nil)
    }

    public func saveIfNeeded() {
        lock.lock()
        let shouldSave = dirty
        let url = archiveURL
        let arc = archive
        dirty = false
        lock.unlock()
        guard shouldSave, let url, let arc else { return }
        try? arc.serialize(to: url)
    }
}
