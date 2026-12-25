import CoreGraphics
import Foundation
import Metal
import simd

/// Draws a RenderScene: HDR scene pass, bloom chain, then tone mapping into the target.
public final class Renderer {
    public let device: MTLDevice
    public let queue: MTLCommandQueue
    private let library: MTLLibrary
    private let noise: MTLTexture, earthDay: MTLTexture, earthMask: MTLTexture, earthLights: MTLTexture
    private let hull: MTLBuffer, hullCount: Int, rocks: MTLBuffer, rockCount: Int
    private let shadowMap: MTLTexture
    private let shadowPipeline: MTLRenderPipelineState
    private var scenePipelines: [Int: ScenePipelines] = [:]
    private let bright: MTLRenderPipelineState, down: MTLRenderPipelineState, grow: MTLRenderPipelineState, finish: MTLRenderPipelineState
    private let writeDepth: MTLDepthStencilState, readDepth: MTLDepthStencilState, noDepth: MTLDepthStencilState, shadowDepth: MTLDepthStencilState
    /// Newest last. The main view and the telescope keep one each.
    private var targets: [Targets] = []
    private let arenas: [MTLBuffer]
    private var arenaIndex = 0, arenaOffset = 0
    private let inFlight = DispatchSemaphore(value: 5)
    private static let hdr = MTLPixelFormat.rgba16Float, depthFormat = MTLPixelFormat.depth32Float
    static let bloomLevels = 6

    private struct ScenePipelines { let sky, surface, corona, air, ring, line, sprite, rock, hull, plume, comet, aurora: MTLRenderPipelineState }
    private struct Targets { let width, height, samples: Int; let color: MTLTexture?, depth: MTLTexture, resolved: MTLTexture; let downs: [MTLTexture] }

    public init(device wanted: MTLDevice? = nil) throws {
        guard let device = wanted ?? MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { throw RendererError.noDevice }
        self.device = device
        self.queue = queue
        let library = try Resources.library(device: device)
        self.library = library
        noise = try Textures.noise(device: device, queue: queue)
        earthDay = try Textures.map(["Earth/earth_day.jpg"], format: .rgba8Unorm_srgb, device: device, queue: queue)
        earthMask = try Textures.map(["Earth/earth_land.png", "Earth/earth_lines.png"], format: .rg8Unorm, device: device, queue: queue)
        earthLights = try Textures.map(["Earth/earth_lights.jpg"], format: .r8Unorm, device: device, queue: queue)

        let mesh = MeridianMesh.build(), rock = MeridianMesh.rock(seed: 2.4)
        hullCount = mesh.count
        rockCount = rock.count / 2
        let packed = rock.flatMap { [$0.x, $0.y, $0.z] }
        guard let h = device.makeBuffer(bytes: mesh, length: mesh.count * MemoryLayout<HullVertex>.stride), let r = device.makeBuffer(bytes: packed, length: packed.count * 4) else { throw RendererError.render("no buffer memory") }
        hull = h; rocks = r
        arenas = try (0..<5).map { _ in
            guard let b = device.makeBuffer(length: 4 << 20, options: [.storageModeShared, .cpuCacheModeWriteCombined]) else { throw RendererError.render("no buffer memory") }
            return b
        }

        let sd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Renderer.depthFormat, width: 2048, height: 2048, mipmapped: false)
        sd.usage = [.renderTarget, .shaderRead]
        sd.storageMode = .private
        guard let shadow = device.makeTexture(descriptor: sd) else { throw RendererError.texture("shadow map") }
        shadowMap = shadow

        func depth(_ f: MTLCompareFunction, write: Bool) -> MTLDepthStencilState {
            let d = MTLDepthStencilDescriptor()
            d.depthCompareFunction = f
            d.isDepthWriteEnabled = write
            return device.makeDepthStencilState(descriptor: d)!
        }
        writeDepth = depth(.greaterEqual, write: true); readDepth = depth(.greaterEqual, write: false)
        noDepth = depth(.always, write: false); shadowDepth = depth(.lessEqual, write: true)

        func post(_ name: String, _ format: MTLPixelFormat) throws -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: "screenVertex")
            d.fragmentFunction = library.makeFunction(name: name)
            d.colorAttachments[0].pixelFormat = format
            return try device.makeRenderPipelineState(descriptor: d)
        }
        bright = try post("brightFragment", Renderer.hdr); down = try post("downFragment", Renderer.hdr)
        finish = try post("finishFragment", .bgra8Unorm)
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = library.makeFunction(name: "hullShadowVertex")
        d.depthAttachmentPixelFormat = Renderer.depthFormat
        shadowPipeline = try device.makeRenderPipelineState(descriptor: d)
        grow = try {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: "screenVertex")
            d.fragmentFunction = library.makeFunction(name: "upFragment")
            d.colorAttachments[0].pixelFormat = Renderer.hdr
            d.colorAttachments[0].isBlendingEnabled = true
            d.colorAttachments[0].destinationRGBBlendFactor = .one
            return try device.makeRenderPipelineState(descriptor: d)
        }()
    }

    private func pipelines(samples: Int) throws -> ScenePipelines {
        if let p = scenePipelines[samples] { return p }
        func make(_ vertex: String, _ fragment: String, blend: Bool = true) throws -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            guard let v = library.makeFunction(name: vertex), let f = library.makeFunction(name: fragment) else { throw RendererError.shader("\(vertex) or \(fragment) is missing") }
            d.vertexFunction = v; d.fragmentFunction = f
            d.rasterSampleCount = samples
            d.depthAttachmentPixelFormat = Renderer.depthFormat
            let c = d.colorAttachments[0]!
            c.pixelFormat = Renderer.hdr
            // Premultiplied colour: alpha 0 adds light, alpha 1 covers.
            c.isBlendingEnabled = blend
            c.sourceRGBBlendFactor = .one; c.sourceAlphaBlendFactor = .one
            c.destinationRGBBlendFactor = .oneMinusSourceAlpha; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try device.makeRenderPipelineState(descriptor: d)
        }
        let p = ScenePipelines(sky: try make("screenVertex", "skyFragment", blend: false), surface: try make("surfaceVertex", "surfaceFragment"), corona: try make("coronaVertex", "coronaFragment"),
                               air: try make("airVertex", "airFragment"), ring: try make("ringVertex", "ringFragment"), line: try make("lineVertex", "lineFragment"), sprite: try make("spriteVertex", "spriteFragment"),
                               rock: try make("rockVertex", "rockFragment", blend: false), hull: try make("hullVertex", "hullFragment", blend: false), plume: try make("plumeVertex", "plumeFragment"),
                               comet: try make("cometVertex", "cometFragment"), aurora: try make("auroraVertex", "auroraFragment"))
        scenePipelines[samples] = p
        return p
    }

    private func targets(width: Int, height: Int, samples: Int) throws -> Targets {
        if let t = targets.first(where: { $0.width == width && $0.height == height && $0.samples == samples }) { return t }
        func texture(_ f: MTLPixelFormat, _ w: Int, _ h: Int, samples n: Int = 1, memoryless: Bool = false) throws -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: max(1, w), height: max(1, h), mipmapped: false)
            d.usage = memoryless ? .renderTarget : [.renderTarget, .shaderRead]
            d.storageMode = memoryless ? .memoryless : .private
            if n > 1 { d.textureType = .type2DMultisample; d.sampleCount = n }
            guard let t = device.makeTexture(descriptor: d) else { throw RendererError.texture("render target") }
            return t
        }
        let sizes = (1...Renderer.bloomLevels).map { (width >> $0, height >> $0) }
        let t = Targets(width: width, height: height, samples: samples, color: samples > 1 ? try texture(Renderer.hdr, width, height, samples: samples, memoryless: true) : nil,
                        depth: try texture(Renderer.depthFormat, width, height, samples: samples, memoryless: true), resolved: try texture(Renderer.hdr, width, height),
                        downs: try sizes.map { try texture(Renderer.hdr, $0.0, $0.1) })
        if targets.count > 2 { targets.removeFirst() }
        targets.append(t)
        return t
    }

    // MARK: Encoding

    private func upload<T>(_ values: [T], _ encoder: MTLRenderCommandEncoder, index: Int) -> Bool {
        let length = values.count * MemoryLayout<T>.stride, arena = arenas[arenaIndex]
        guard length > 0, arenaOffset + length <= arena.length else { return false }
        values.withUnsafeBytes { arena.contents().advanced(by: arenaOffset).copyMemory(from: $0.baseAddress!, byteCount: length) }
        encoder.setVertexBuffer(arena, offset: arenaOffset, index: index)
        encoder.setFragmentBuffer(arena, offset: arenaOffset, index: index)
        arenaOffset = (arenaOffset + length + 255) & ~255
        return true
    }

    /// Encodes one frame. The scene is drawn at the given scale of the target and then resampled.
    public func encode(_ scene: RenderScene, into target: MTLTexture, commands: MTLCommandBuffer, scale: Double = 1) throws {
        inFlight.wait()
        let gate = inFlight
        commands.addCompletedHandler { _ in gate.signal() }
        arenaIndex = (arenaIndex + 1) % arenas.count
        arenaOffset = 0
        let samples = device.supportsTextureSampleCount(scene.options.samples) ? scene.options.samples : 1
        let w = max(16, Int(Double(target.width) * scale)), h = max(16, Int(Double(target.height) * scale))
        let t = try targets(width: w, height: h, samples: samples), p = try pipelines(samples: samples)
        var frame = scene.frame
        // Line and point sizes are given in target pixels.
        frame.viewport = SIMD4(Float(target.width), Float(target.height), 1 / Float(target.width), 1 / Float(target.height))

        if scene.showsShip {
            let d = MTLRenderPassDescriptor()
            d.depthAttachment.texture = shadowMap
            d.depthAttachment.clearDepth = 1
            d.depthAttachment.loadAction = .clear
            d.depthAttachment.storeAction = .store
            guard let e = commands.makeRenderCommandEncoder(descriptor: d) else { throw RendererError.render("no encoder") }
            e.setRenderPipelineState(shadowPipeline)
            e.setDepthStencilState(shadowDepth)
            e.setDepthBias(1.2, slopeScale: 1.6, clamp: 0.01)
            e.setVertexBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 0)
            e.setVertexBuffer(hull, offset: 0, index: 1)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: hullCount)
            e.endEncoding()
        }

        let d = MTLRenderPassDescriptor(), c = d.colorAttachments[0]!
        c.texture = t.color ?? t.resolved
        c.resolveTexture = t.color == nil ? nil : t.resolved
        c.loadAction = .clear
        c.storeAction = t.color == nil ? .store : .multisampleResolve
        c.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        d.depthAttachment.texture = t.depth
        d.depthAttachment.clearDepth = 0
        d.depthAttachment.loadAction = .clear
        d.depthAttachment.storeAction = .dontCare
        guard let e = commands.makeRenderCommandEncoder(descriptor: d) else { throw RendererError.render("no encoder") }
        e.setVertexBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 0)
        e.setFragmentBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 0)
        e.setFragmentTexture(noise, index: 0)
        e.setFragmentTextures([earthDay, earthMask, earthLights, shadowMap], range: 1..<5)

        func instances<T>(_ values: [T], _ state: MTLRenderPipelineState, _ depth: MTLDepthStencilState, type: MTLPrimitiveType = .triangleStrip, vertices: Int = 4) {
            guard !values.isEmpty else { return }
            e.setRenderPipelineState(state)
            e.setDepthStencilState(depth)
            guard upload(values, e, index: 1) else { return }
            e.drawPrimitives(type: type, vertexStart: 0, vertexCount: vertices, instanceCount: values.count)
        }
        if scene.showsSky {
            e.setRenderPipelineState(p.sky)
            e.setDepthStencilState(noDepth)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        instances(scene.suns, p.surface, writeDepth)
        instances(scene.spheres, p.surface, writeDepth)
        if !scene.rocks.isEmpty {
            e.setVertexBuffer(rocks, offset: 0, index: 2)
            var sun = scene.rockSun
            e.setVertexBytes(&sun, length: 16, index: 3)
            instances(scene.rocks, p.rock, writeDepth, type: .triangle, vertices: rockCount)
        }
        if scene.showsShip {
            e.setRenderPipelineState(p.hull)
            e.setDepthStencilState(writeDepth)
            e.setVertexBuffer(hull, offset: 0, index: 1)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: hullCount)
        }
        instances(scene.suns, p.corona, readDepth)
        instances(scene.sprites, p.sprite, readDepth)
        instances(scene.airs, p.air, readDepth)
        instances(scene.auroras, p.aurora, readDepth)
        instances(scene.rings, p.ring, readDepth)
        instances(scene.comets, p.comet, readDepth)
        instances(scene.segments, p.line, readDepth)
        instances(scene.plumes, p.plume, readDepth, type: .triangle, vertices: 36)
        e.endEncoding()

        // Bloom: shrink the bright parts step by step, then add them back while growing.
        func pass(_ state: MTLRenderPipelineState, _ sources: [MTLTexture], to out: MTLTexture, keep: Bool = false) throws {
            let d = MTLRenderPassDescriptor()
            d.colorAttachments[0].texture = out
            d.colorAttachments[0].loadAction = keep ? .load : .dontCare
            d.colorAttachments[0].storeAction = .store
            guard let e = commands.makeRenderCommandEncoder(descriptor: d) else { throw RendererError.render("no encoder") }
            e.setRenderPipelineState(state)
            e.setFragmentBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 0)
            for (i, s) in sources.enumerated() { e.setFragmentTexture(s, index: i) }
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            e.endEncoding()
        }
        try pass(bright, [t.resolved], to: t.downs[0])
        for i in 1..<Renderer.bloomLevels { try pass(down, [t.downs[i - 1]], to: t.downs[i]) }
        for i in (1..<Renderer.bloomLevels).reversed() { try pass(grow, [t.downs[i]], to: t.downs[i - 1], keep: true) }
        try pass(finish, [t.resolved, t.downs[0]], to: target)
    }

    // MARK: Pictures and timing

    private func offscreenTarget(_ w: Int, _ h: Int) throws -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .shared
        guard let t = device.makeTexture(descriptor: d) else { throw RendererError.texture("offscreen target") }
        return t
    }

    /// Renders one frame without a window.
    public func image(_ scene: RenderScene, width: Int, height: Int, transparent: Bool = false) throws -> CGImage {
        let target = try offscreenTarget(width, height)
        guard let c = queue.makeCommandBuffer() else { throw RendererError.render("no command buffer") }
        try encode(scene, into: target, commands: c)
        c.commit()
        c.waitUntilCompleted()
        if let e = c.error { throw RendererError.render(e.localizedDescription) }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        target.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        let info = CGBitmapInfo(rawValue: CGBitmapInfo.byteOrder32Little.rawValue | (transparent ? CGImageAlphaInfo.premultipliedFirst : .noneSkipFirst).rawValue)
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info, provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { throw RendererError.render("no picture") }
        return image
    }

    /// Draws frames back to back and measures each one, from scene building to the end of GPU work.
    public func benchmark(name: String, width: Int, height: Int, frames: Int, warmup: Int = 30, inset: (size: SIMD2<Int>, scene: (Int) -> RenderScene)? = nil, scene: (Int) -> RenderScene) throws -> FrameStatistics {
        let target = try offscreenTarget(width, height), small = try inset.map { try offscreenTarget($0.size.x, $0.size.y) }
        var total: [Double] = [], gpu: [Double] = []
        for i in 0..<(frames + warmup) {
            let start = DispatchTime.now().uptimeNanoseconds
            try autoreleasepool {
                guard let c = queue.makeCommandBuffer() else { throw RendererError.render("no command buffer") }
                try encode(scene(i), into: target, commands: c)
                // The inset refreshes at half the rate of the main view, as it does on the Flight Deck.
                if let inset, let small, i % 2 == 0 { try encode(inset.scene(i), into: small, commands: c) }
                c.commit()
                c.waitUntilCompleted()
                if let e = c.error { throw RendererError.render(e.localizedDescription) }
                if i >= warmup { gpu.append((c.gpuEndTime - c.gpuStartTime) * 1000) }
            }
            if i >= warmup { total.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6) }
        }
        return FrameStatistics(name: name, device: device.name, width: width, height: height, samples: total, gpu: gpu)
    }
}

public struct FrameStatistics: Codable, Sendable {
    public var name, device: String
    public var width, height, frames: Int
    public var average, p50, p95, p99, worst, gpuAverage, framesPerSecond: Double

    public init(name: String, device: String, width: Int, height: Int, samples: [Double], gpu: [Double]) {
        let s = samples.sorted()
        func rank(_ q: Double) -> Double { s.isEmpty ? 0 : s[min(s.count - 1, Int((q * Double(s.count)).rounded(.up)) - 1)] }
        self.name = name; self.device = device; self.width = width; self.height = height
        frames = s.count
        average = s.reduce(0, +) / Double(max(1, s.count))
        p50 = rank(0.50); p95 = rank(0.95); p99 = rank(0.99); worst = s.last ?? 0
        gpuAverage = gpu.reduce(0, +) / Double(max(1, gpu.count))
        framesPerSecond = average > 0 ? 1000 / average : 0
    }
    public var line: String {
        String(format: "%@ | %@ | %dx%d | %d frames | avg %.2f ms | p50 %.2f | p95 %.2f | p99 %.2f | max %.2f | gpu avg %.2f | %.1f FPS", name, device, width, height, frames, average, p50, p95, p99, worst, gpuAverage, framesPerSecond)
    }
}
