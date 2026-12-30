import Foundation
import Metal

/// Parts of a frame that are timed on their own.
public enum FramePass: String, CaseIterable, Sendable {
    case clouds, tiles, shadows, rings, screens, scene, bloom
    public var title: String {
        switch self { case .clouds: "Sky and clouds"; case .tiles: "Ground tiles"; case .shadows: "Shadow maps"; case .rings: "Particles"; case .screens: "Cockpit screens"; case .scene: "Scene"; case .bloom: "Bloom and tone" }
    }
}

/// Reads the graphics chip's own clock at the edges of every pass. Results arrive when the frame is done.
public final class PassClock: @unchecked Sendable {
    private struct Page { let samples: MTLCounterSampleBuffer; var passes: [FramePass] = []; var isBusy = false }
    private static let room = 64
    private let lock = NSLock(), device: MTLDevice, reader = DispatchQueue(label: "heliora.passclock", qos: .utility)
    private var pages: [Page] = [], page = -1
    /// Nanoseconds for each tick of the graphics clock.
    private let first: (cpu: MTLTimestamp, gpu: MTLTimestamp)
    private var smooth: [FramePass: Double] = [:], frame = 0.0
    /// Counts passes even while the panel is hidden, for measurements.
    public var isOn = false

    init?(device: MTLDevice) {
        guard device.supportsCounterSampling(.atStageBoundary), let set = device.counterSets?.first(where: { $0.name == MTLCommonCounterSet.timestamp.rawValue }) else { return nil }
        self.device = device
        let d = MTLCounterSampleBufferDescriptor()
        d.counterSet = set; d.storageMode = .shared; d.sampleCount = PassClock.room * 2
        for _ in 0..<6 { guard let b = try? device.makeCounterSampleBuffer(descriptor: d) else { return nil }; pages.append(Page(samples: b)) }
        first = device.sampleTimestamps()
    }

    /// Milliseconds of each pass, and of the whole frame, eased over about a third of a second.
    public var times: (passes: [FramePass: Double], frame: Double) { lock.lock(); defer { lock.unlock() }; return (smooth, frame) }
    public func reset() { reader.sync {}; lock.lock(); smooth = [:]; frame = 0; lock.unlock() }

    func begin(_ commands: MTLCommandBuffer) {
        lock.lock()
        page = isOn ? pages.firstIndex { !$0.isBusy } ?? -1 : -1
        let mine = page
        if mine >= 0 { pages[mine].passes = []; pages[mine].isBusy = true }
        lock.unlock()
        commands.addCompletedHandler { [weak self] c in
            // Reading the counters takes most of a millisecond, so nobody waits for it.
            let whole = (c.gpuEndTime - c.gpuStartTime) * 1000
            self?.reader.async { self?.finish(mine, whole: whole) }
        }
    }

    private func finish(_ i: Int, whole: Double) {
        lock.lock(); defer { lock.unlock() }
        frame = frame == 0 ? whole : frame * 0.95 + whole * 0.05
        guard i >= 0 else { return }
        let list = pages[i].passes
        defer { pages[i].isBusy = false }
        guard !list.isEmpty, let data = try? pages[i].samples.resolveCounterRange(0..<list.count * 2) else { return }
        let now = device.sampleTimestamps(), scale = now.gpu > first.gpu ? Double(now.cpu - first.cpu) / Double(now.gpu - first.gpu) : 1
        var sums: [FramePass: Double] = [:], end: UInt64 = 0
        data.withUnsafeBytes { raw in
            let t = raw.bindMemory(to: UInt64.self)
            for (k, p) in list.enumerated() where 2 * k + 1 < t.count {
                // Passes may overlap a little. Shared time belongs to the earlier one.
                let a = max(t[2 * k], end), b = t[2 * k + 1]
                guard t[2 * k] != MTLCounterErrorValue, b != MTLCounterErrorValue, b > a else { continue }
                sums[p, default: 0] += Double(b - a) * scale / 1e6; end = max(end, b)
            }
        }
        for p in FramePass.allCases { if let v = sums[p] { smooth[p] = smooth[p].map { $0 * 0.95 + v * 0.05 } ?? v } else { smooth[p] = nil } }
    }

    private func slot(_ p: FramePass) -> (MTLCounterSampleBuffer, Int)? {
        lock.lock(); defer { lock.unlock() }
        guard page >= 0, pages[page].passes.count < PassClock.room else { return nil }
        pages[page].passes.append(p)
        return (pages[page].samples, pages[page].passes.count * 2 - 2)
    }

    static func compute(_ clock: PassClock?, _ pass: FramePass, _ commands: MTLCommandBuffer) -> MTLComputeCommandEncoder? {
        guard let (buffer, i) = clock?.slot(pass) else { return commands.makeComputeCommandEncoder() }
        let d = MTLComputePassDescriptor(), a = d.sampleBufferAttachments[0]!
        a.sampleBuffer = buffer; a.startOfEncoderSampleIndex = i; a.endOfEncoderSampleIndex = i + 1
        return commands.makeComputeCommandEncoder(descriptor: d)
    }
    static func render(_ clock: PassClock?, _ pass: FramePass, _ d: MTLRenderPassDescriptor, _ commands: MTLCommandBuffer) -> MTLRenderCommandEncoder? {
        if let (buffer, i) = clock?.slot(pass) {
            let a = d.sampleBufferAttachments[0]!
            a.sampleBuffer = buffer; a.startOfVertexSampleIndex = i; a.endOfVertexSampleIndex = MTLCounterDontSample; a.startOfFragmentSampleIndex = MTLCounterDontSample; a.endOfFragmentSampleIndex = i + 1
        } else if d.sampleBufferAttachments[0]?.sampleBuffer != nil {
            d.sampleBufferAttachments[0]?.sampleBuffer = nil
        }
        return commands.makeRenderCommandEncoder(descriptor: d)
    }
}
