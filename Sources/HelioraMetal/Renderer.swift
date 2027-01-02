import CoreGraphics
import Foundation
import HelioraCore
import Metal
import os.signpost
import simd

/// Draws a RenderScene: HDR scene pass, bloom chain, then tone mapping into the target.
public final class Renderer {
    public let device: MTLDevice
    public let queue: MTLCommandQueue
    private let library: MTLLibrary
    private let noise: MTLTexture, earthDay: MTLTexture, earthMask: MTLTexture, earthLights: MTLTexture
    private let hull: MTLBuffer, hullCount: Int, rocks: MTLBuffer, rockCount: Int
    private let shadowMap: MTLTexture
    /// Meshes of stations, probes and the docking ring. Each is made when it first comes near.
    private var meshes: [StructureDraw.Mesh: (MTLBuffer, Int)] = [:], noseRing: (MTLBuffer, Int)?
    private var structureShadow: MTLTexture?, structureShadowPipeline: MTLRenderPipelineState?, structureShadowPass: MTLRenderPassDescriptor?
    /// Heights of the measured worlds in km, for shading from orbit, and the named landforms.
    private let reliefMaps: [MTLTexture], landforms: MTLBuffer
    /// Made when a scene first comes near the ground.
    private var ground: TerrainRenderer?
    /// Made when a scene first has air around the camera.
    private var airs: AirRenderer?
    private let bands: MTLTexture, blankWeather: MTLTexture, blankHaze: MTLTexture
    private let meter: MTLComputePipelineState
    private var lastEye: MTLBuffer?
    /// Made when particles or the flight deck are first shown.
    private var grains: GrainRenderer?, cockpit: CockpitRenderer?
    private let blankLand: MTLTexture
    /// Times of each pass, for the panel. Nil where the graphics chip cannot tell.
    public let passClock: PassClock?
    public var profiler: FrameProfiler?
    public let pipelineRegistry: PipelineRegistry
    public private(set) var activeStreamingBudget: StreamingBudget = .m5

    public func applyQualityProfile(_ profile: RenderQualityProfile) {
        let b = StreamingBudget(timeBudgetMs: profile.streamingTimeBudgetMs, byteBudget: profile.streamingByteBudget, maxPatchesPerFrame: profile.maxPatchesPerFrame)
        activeStreamingBudget = b
        ground?.streamingBudget = b
    }
    private var memoryPressureSource: DispatchSourceMemoryPressure?
    public private(set) var initMilliseconds: Double = 0
    public internal(set) var framePathPipelineCompiles: Int = 0
    private var hasEncodedFirstFrame = false
    /// Particles and bodies in the last picture.
    public private(set) var drawn = (particles: 0, bodies: 0)
    /// Ring lumps that were in view in the last finished picture.
    var lumpsInView: Int { grains?.inView ?? 0 }
    private var special: [String: MTLRenderPipelineState] = [:]
    private var lastFrame = 0.0
    private let shadowPipeline: MTLRenderPipelineState
    private var scenePipelines: [Int: ScenePipelines] = [:]
    private let bright: MTLRenderPipelineState, down: MTLRenderPipelineState, grow: MTLRenderPipelineState, finish: MTLRenderPipelineState
    private let writeDepth: MTLDepthStencilState, readDepth: MTLDepthStencilState, noDepth: MTLDepthStencilState, shadowDepth: MTLDepthStencilState
    /// Newest last. The main view and the telescope keep one each.
    private var targets: [Targets] = []
    private let arenas: [MTLBuffer]
    private var arenaIndex = 0, arenaOffset = 0
    private let inFlight = DispatchSemaphore(value: 5)
    public struct LiveRenderMetrics: Sendable {
        public var gpuName: String
        public var drawCalls: Int
        public var instanceCount: Int
        public var particleCount: Int
        public var frameTimeMs: Double
        public var frameP95Ms: Double
        public var appFootprintBytes: UInt64
        public var terrainCacheBytes: Int
        public var culledInstances: Int
        public init(gpuName: String = "Apple Silicon GPU", drawCalls: Int = 0, instanceCount: Int = 0, particleCount: Int = 0, frameTimeMs: Double = 0, frameP95Ms: Double = 0, appFootprintBytes: UInt64 = 0, terrainCacheBytes: Int = 0, culledInstances: Int = 0) {
            self.gpuName = gpuName; self.drawCalls = drawCalls; self.instanceCount = instanceCount; self.particleCount = particleCount; self.frameTimeMs = frameTimeMs
            self.frameP95Ms = frameP95Ms; self.appFootprintBytes = appFootprintBytes; self.terrainCacheBytes = terrainCacheBytes; self.culledInstances = culledInstances
        }
    }
    public private(set) var lastMetrics = LiveRenderMetrics()
    private var recentFrameRing = [Double](repeating: 0, count: 60)
    private var recentFrameScratch = [Double](repeating: 0, count: 60)
    private var recentFrameCursor: Int = 0
    private var recentFrameCount: Int = 0
    private var cachedP95Ms: Double = 0
    private var metricsFrameCounter: Int = 0
    /// Current GPU terrain cache footprint in bytes (0 when terrain has not been initialized).
    public var terrainCacheBytes: Int { ground?.bytes ?? 0 }
    private static let hdr = MTLPixelFormat.rgba16Float, depthFormat = MTLPixelFormat.depth32Float
    static let bloomLevels = 6

    private struct ScenePipelines { let sky, star, deepSky, surface, corona, air, ring, dust, torus, line, sprite, rock, hull, plume, comet, aurora: MTLRenderPipelineState }
    /// What the ship's shadow map was drawn from.
    private struct HullShade {
        var matrix: simd_float4x4, panels: Float, legs: Float
        /// Within a tenth of a texel all over the ship.
        func isClose(to o: HullShade) -> Bool { panels == o.panels && legs == o.legs && simd_almost_equal_elements(matrix, o.matrix, 2.5e-6) }
    }
    private var hullShade: HullShade?
    /// The Milky Way and the dark around it as a cube map. It never changes, so it is painted once.
    private let skyMap: MTLTexture
    /// The stars of the catalogue. They never change, so they stay on the graphics chip.
    private let starStore: MTLBuffer, starCount: Int
    private struct Targets { let width, height, samples: Int; let color: MTLTexture?, depth: MTLTexture, resolved: MTLTexture; let downs: [MTLTexture]; let eye: MTLBuffer; let scenePass: MTLRenderPassDescriptor; let brightPass: MTLRenderPassDescriptor; let downPasses: [MTLRenderPassDescriptor]; let upPasses: [MTLRenderPassDescriptor]; let finishPass: MTLRenderPassDescriptor }

    public init(device wanted: MTLDevice? = nil) throws {
        let initStart = DispatchTime.now().uptimeNanoseconds
        guard let device = wanted ?? MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { throw RendererError.noDevice }
        self.device = device
        self.queue = queue
        let library = try Resources.library(device: device)
        self.library = library
        let metallibData = Bundle.main.url(forResource: "Heliora", withExtension: "metallib").flatMap { try? Data(contentsOf: $0) }
        let reg = PipelineRegistry(device: device, key: PipelineArchiveKey.current(device: device, shaderBytes: metallibData))
        self.pipelineRegistry = reg
        noise = try Textures.noise(device: device, queue: queue)
        earthDay = try Textures.map(["Earth/earth_day.jpg"], format: .rgba8Unorm_srgb, device: device, queue: queue)
        earthMask = try Textures.map(["Earth/earth_land.png", "Earth/earth_lines.png"], format: .rg8Unorm, device: device, queue: queue)
        earthLights = try Textures.map(["Earth/earth_lights.jpg"], format: .r8Unorm, device: device, queue: queue)

        reliefMaps = try [BodyID.earth, .mars, .moon].map { try Textures.relief($0, device: device, queue: queue) }
        let forms = LandformList.shared.values
        guard let list = device.makeBuffer(bytes: forms, length: forms.count * MemoryLayout<LandformData>.stride) else { throw RendererError.render("no buffer memory") }
        landforms = list

        bands = try RingTable.texture(device: device, queue: queue)
        func blank(_ deep: Bool) throws -> MTLTexture {
            let d = MTLTextureDescriptor()
            d.textureType = deep ? .type3D : .type2D; d.pixelFormat = .rgba16Float; d.width = 1; d.height = 1
            guard let t = device.makeTexture(descriptor: d) else { throw RendererError.texture("sky") }
            return t
        }
        blankWeather = try blank(false); blankHaze = try blank(true)
        let land = MTLTextureDescriptor()
        land.textureType = .type2DArray; land.pixelFormat = .depth32Float; land.width = 1; land.height = 1; land.arrayLength = ShadowCascades.count; land.usage = [.shaderRead, .renderTarget]; land.storageMode = .private
        guard let flat = device.makeTexture(descriptor: land) else { throw RendererError.texture("shadow map") }
        blankLand = flat; passClock = PassClock(device: device)
        guard let m = library.makeFunction(name: "meterExposure") else { throw RendererError.shader("meterExposure is missing") }
        meter = try reg.makeComputePipeline(function: m)

        let points = SkyData.points
        guard !points.isEmpty, let kept = device.makeBuffer(bytes: points, length: points.count * MemoryLayout<StarData>.stride) else { throw RendererError.missingResource("Sky/stars.bin") }
        starStore = kept; starCount = points.count
        skyMap = try Textures.sky(device: device, library: library, queue: queue, noise: noise, registry: reg)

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

        func post(_ name: String, _ format: MTLPixelFormat, vertex: String = "screenVertex") throws -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: vertex)
            d.fragmentFunction = library.makeFunction(name: name)
            d.colorAttachments[0].pixelFormat = format
            return try reg.makeRenderPipeline(descriptor: d)
        }
        bright = try post("brightFragment", Renderer.hdr); down = try post("downFragment", Renderer.hdr)
        finish = try post("finishFragment", .bgra8Unorm, vertex: "finishVertex")
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = library.makeFunction(name: "hullShadowVertex")
        d.depthAttachmentPixelFormat = Renderer.depthFormat
        shadowPipeline = try reg.makeRenderPipeline(descriptor: d)
        grow = try {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: "screenVertex")
            d.fragmentFunction = library.makeFunction(name: "upFragment")
            d.colorAttachments[0].pixelFormat = Renderer.hdr
            d.colorAttachments[0].isBlendingEnabled = true
            d.colorAttachments[0].destinationRGBBlendFactor = .one
            return try reg.makeRenderPipeline(descriptor: d)
        }()
        let mp = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        mp.setEventHandler { [weak self] in self?.handleMemoryPressure() }
        mp.resume()
        memoryPressureSource = mp
        initMilliseconds = Double(DispatchTime.now().uptimeNanoseconds - initStart) / 1e6
    }

    /// Surface programs built for one kind of body, by kind and samples. They are made in the background, and the general one stands in until then.

    /// Prewarms common pipelines and subsystems off the frame path so the first interactive frame never stalls on shader compilation.
    public func prewarm(samples: [Int] = [4], includeSubsystems: Bool = true) throws {
        let supported = samples.filter { device.supportsTextureSampleCount($0) }
        let list = supported.isEmpty ? [1] : supported
        for s in list {
            _ = try pipelines(samples: s)
            if let v = library.makeFunction(name: "surfaceVertex") {
                for kind in 0..<8 {
                    if let f = try? surfaceFunction(kind: Int32(kind)),
                       let p = try? pipelineRegistry.makeRenderPipeline(descriptor: sceneDescriptor(v, f, samples: s)) {
                        kindPrograms.store(kind * 16 + s, state: p)
                    }
                }
            }
        }
        if includeSubsystems {
            _ = try makeAir()
            let g = try makeGround()
            try g.prewarm(samples: list)
            if grains == nil { grains = try GrainRenderer(device: device, library: library, registry: pipelineRegistry) }
            if cockpit == nil { cockpit = try CockpitRenderer(device: device, library: library, registry: pipelineRegistry) }
            if structureShadow == nil {
                let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Renderer.depthFormat, width: 2048, height: 2048, mipmapped: false)
                t.usage = [.renderTarget, .shaderRead]; t.storageMode = .private
                structureShadow = device.makeTexture(descriptor: t)
                let d = MTLRenderPipelineDescriptor()
                d.vertexFunction = library.makeFunction(name: "structureShadowVertex"); d.depthAttachmentPixelFormat = Renderer.depthFormat
                structureShadowPipeline = try pipelineRegistry.makeRenderPipeline(descriptor: d)
            }
            for s in list {
                _ = try pipeline("cabinVertex", "cabinFragment", samples: s, blend: false)
                _ = try pipeline("deckScreenVertex", "deckScreenFragment", samples: s, blend: false)
                _ = try pipeline("cabinVertex", "canopyFragment", samples: s)
                _ = try pipeline("screenVertex", "airSkyFragment", samples: s, twoSources: true)
                _ = try pipeline("structureVertex", "structureFragment", samples: s, blend: false)
                _ = try pipeline("grainIceVertex", "grainIceFragment", samples: s, blend: false)
                _ = try pipeline("iceVertex", "iceFragment", samples: s, blend: false)
                _ = try pipeline("iceCardVertex", "iceCardFragment", samples: s, blend: false)
                _ = try pipeline("screenVertex", "cloudFragment", samples: s)
                _ = try pipeline("handleVertex", "handleFragment", samples: s, blend: false)
                _ = try pipeline("plasmaVertex", "plasmaFragment", samples: s)
                _ = try pipeline("sparkVertex", "sparkFragment", samples: s)
                _ = try pipeline("dustGrainVertex", "dustGrainFragment", samples: s)
            }
        }
        pipelineRegistry.saveIfNeeded()
        framePathPipelineCompiles = 0
    }

    public func handleMemoryPressure() {
        ground?.trimCache()
        if targets.count > 2 { targets.removeFirst(targets.count - 2) }
    }

    private final class KindPrograms: @unchecked Sendable {
        private let lock = NSLock(); private var ready: [Int: MTLRenderPipelineState] = [:], asked: Set<Int> = []
        func state(_ key: Int, make: (@escaping @Sendable (MTLRenderPipelineState?) -> Void) -> Void) -> MTLRenderPipelineState? {
            lock.lock(); let p = ready[key], first = p == nil && asked.insert(key).inserted; lock.unlock()
            if first { make { made in if let made { self.lock.lock(); self.ready[key] = made; self.lock.unlock() } } }
            return p
        }
        func store(_ key: Int, state: MTLRenderPipelineState) { lock.lock(); ready[key] = state; asked.insert(key); lock.unlock() }
    }
    private let kindPrograms = KindPrograms()
    private func surfaceFunction(kind: Int32? = nil) throws -> MTLFunction {
        let values = MTLFunctionConstantValues()
        if var kind { values.setConstantValue(&kind, type: .int, index: 0) }
        return try library.makeFunction(name: "surfaceFragment", constantValues: values)
    }
    private func surface(kind: Int, samples: Int) -> MTLRenderPipelineState? {
        kindPrograms.state(kind * 16 + samples) { done in
            guard let v = library.makeFunction(name: "surfaceVertex"), let f = try? surfaceFunction(kind: Int32(kind)) else { return }
            pipelineRegistry.makeRenderPipelineAsync(descriptor: sceneDescriptor(v, f, samples: samples), completion: done)
        }
    }

    private func sceneDescriptor(_ v: MTLFunction, _ f: MTLFunction, samples: Int, blend: Bool = true) -> MTLRenderPipelineDescriptor {
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = v; d.fragmentFunction = f
        d.rasterSampleCount = samples
        d.depthAttachmentPixelFormat = Renderer.depthFormat
        let c = d.colorAttachments[0]!
        c.pixelFormat = Renderer.hdr
        // Premultiplied colour: alpha 0 adds light, alpha 1 covers.
        c.isBlendingEnabled = blend
        c.sourceRGBBlendFactor = .one; c.sourceAlphaBlendFactor = .one
        c.destinationRGBBlendFactor = .oneMinusSourceAlpha; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        return d
    }

    private func pipelines(samples: Int) throws -> ScenePipelines {
        if let p = scenePipelines[samples] { return p }
        if hasEncodedFirstFrame { framePathPipelineCompiles += 16 }
        func make(_ vertex: String, _ fragment: String, blend: Bool = true) throws -> MTLRenderPipelineState {
            guard let v = library.makeFunction(name: vertex), let f = fragment == "surfaceFragment" ? try surfaceFunction() : library.makeFunction(name: fragment) else { throw RendererError.shader("\(vertex) or \(fragment) is missing") }
            return try pipelineRegistry.makeRenderPipeline(descriptor: sceneDescriptor(v, f, samples: samples, blend: blend))
        }
        let p = ScenePipelines(sky: try make("screenVertex", "skyFragment", blend: false), star: try make("starVertex", "starFragment"), deepSky: try make("deepSkyVertex", "deepSkyFragment"),
                               surface: try make("surfaceVertex", "surfaceFragment"), corona: try make("coronaVertex", "coronaFragment"),
                               air: try make("airVertex", "airFragment"), ring: try make("ringVertex", "ringFragment"), dust: try make("dustRingVertex", "dustRingFragment"), torus: try make("torusVertex", "torusFragment"),
                               line: try make("lineVertex", "lineFragment"), sprite: try make("spriteVertex", "spriteFragment"),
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
        guard let eye = device.makeBuffer(length: 16, options: .storageModeShared) else { throw RendererError.render("no buffer memory") }
        eye.contents().storeBytes(of: SIMD4<Float>.zero, as: SIMD4<Float>.self)
        let colorTex = samples > 1 ? try texture(Renderer.hdr, width, height, samples: samples, memoryless: true) : nil
        let depthTex = try texture(Renderer.depthFormat, width, height, samples: samples, memoryless: true)
        let resolvedTex = try texture(Renderer.hdr, width, height)
        let downTexs = try sizes.map { try texture(Renderer.hdr, $0.0, $0.1) }
        let scenePass = MTLRenderPassDescriptor()
        scenePass.colorAttachments[0].texture = colorTex ?? resolvedTex
        scenePass.colorAttachments[0].resolveTexture = colorTex == nil ? nil : resolvedTex
        scenePass.colorAttachments[0].loadAction = .clear
        scenePass.colorAttachments[0].storeAction = colorTex == nil ? .store : .multisampleResolve
        scenePass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        scenePass.depthAttachment.texture = depthTex
        scenePass.depthAttachment.clearDepth = 0
        scenePass.depthAttachment.loadAction = .clear
        scenePass.depthAttachment.storeAction = .dontCare
        func cachedPass(_ tex: MTLTexture, keep: Bool = false) -> MTLRenderPassDescriptor {
            let d = MTLRenderPassDescriptor()
            d.colorAttachments[0].texture = tex
            d.colorAttachments[0].loadAction = keep ? .load : .dontCare
            d.colorAttachments[0].storeAction = .store
            return d
        }
        let brightPass = cachedPass(downTexs[0])
        let downPasses = (1..<Renderer.bloomLevels).map { cachedPass(downTexs[$0]) }
        let upPasses = (1..<Renderer.bloomLevels).map { cachedPass(downTexs[$0 - 1], keep: true) }
        let finishPass = MTLRenderPassDescriptor()
        finishPass.colorAttachments[0].loadAction = .dontCare
        finishPass.colorAttachments[0].storeAction = .store
        let t = Targets(width: width, height: height, samples: samples, color: colorTex, depth: depthTex, resolved: resolvedTex, downs: downTexs, eye: eye,
                        scenePass: scenePass, brightPass: brightPass, downPasses: downPasses, upPasses: upPasses, finishPass: finishPass)
        if targets.count > 2 { targets.removeFirst() }
        targets.append(t)
        return t
    }

    // MARK: Encoding

    private func store<T>(_ values: [T]) -> (MTLBuffer, Int)? {
        let length = values.count * MemoryLayout<T>.stride, arena = arenas[arenaIndex], at = arenaOffset
        guard length > 0, at + length <= arena.length else { return nil }
        values.withUnsafeBytes { arena.contents().advanced(by: at).copyMemory(from: $0.baseAddress!, byteCount: length) }
        arenaOffset = (at + length + 255) & ~255
        return (arena, at)
    }
    private func copy(_ p: UnsafeRawPointer, _ length: Int) -> (MTLBuffer, Int)? {
        let arena = arenas[arenaIndex], at = arenaOffset
        guard length > 0, at + length <= arena.length else { return nil }
        arena.contents().advanced(by: at).copyMemory(from: p, byteCount: length)
        arenaOffset = (at + length + 255) & ~255
        return (arena, at)
    }
    private func upload<T>(_ values: [T], _ encoder: MTLRenderCommandEncoder, index: Int) -> Bool {
        guard let (arena, at) = store(values) else { return false }
        encoder.setVertexBuffer(arena, offset: at, index: index)
        encoder.setFragmentBuffer(arena, offset: at, index: index)
        return true
    }

    /// Pipelines that only a few scenes need.
    private func pipeline(_ vertex: String, _ fragment: String, samples: Int, blend: Bool = true, twoSources: Bool = false) throws -> MTLRenderPipelineState {
        let key = "\(fragment)/\(samples)"
        if let p = special[key] { return p }
        let d = MTLRenderPipelineDescriptor()
        guard let v = library.makeFunction(name: vertex), let f = library.makeFunction(name: fragment) else { throw RendererError.shader("\(vertex) or \(fragment) is missing") }
        d.vertexFunction = v; d.fragmentFunction = f; d.rasterSampleCount = samples; d.depthAttachmentPixelFormat = Renderer.depthFormat
        let c = d.colorAttachments[0]!
        c.pixelFormat = Renderer.hdr; c.isBlendingEnabled = blend; c.sourceRGBBlendFactor = .one; c.sourceAlphaBlendFactor = .one
        // The sky tints what shines through it, so red, green and blue fade by different amounts.
        c.destinationRGBBlendFactor = twoSources ? .source1Color : .oneMinusSourceAlpha; c.destinationAlphaBlendFactor = twoSources ? .one : .oneMinusSourceAlpha
        if hasEncodedFirstFrame { framePathPipelineCompiles += 1 }
        let p = try pipelineRegistry.makeRenderPipeline(descriptor: d)
        special[key] = p
        return p
    }
    private func makeAir() throws -> AirRenderer {
        if let airs { return airs }
        let a = try AirRenderer(device: device, library: library, registry: pipelineRegistry)
        airs = a
        return a
    }
    /// Bytes held for sky tables and clouds.
    /// Eye adaptation of the last finished picture: exposure in use, exposure wanted, share of the picture with light in it.
    public var exposure: SIMD3<Float> { lastEye.map { let v = $0.contents().load(as: SIMD4<Float>.self); return SIMD3(v.x, v.y, v.z) } ?? SIMD3(1, 1, 0) }
    public var skyBytes: Int { airs?.bytes ?? 0 }

    /// Bytes held for the ground, and how many tiles the last frame drew.
    public var terrainUse: (bytes: Int, tiles: Int, held: Int) { (ground?.bytes ?? 0, ground?.tilesDrawn ?? 0, ground?.tilesHeld ?? 0) }

    func makeGround() throws -> TerrainRenderer {
        if let ground { return ground }
        let g = try TerrainRenderer(device: device, library: library, registry: pipelineRegistry, rockMesh: rocks, rockCount: rockCount)
        g.streamingBudget = activeStreamingBudget
        ground = g
        return g
    }
    /// Largest and typical difference in metres between the ground on the GPU and the ground the ship lands on, over one tile.
    public func groundDifference(_ id: BodyID, tile: CubeTile) throws -> (worst: Double, typical: Double) {
        guard let field = HeightField.of(id) else { return (0, 0) }
        let gpu = try makeGround().heights(of: tile, field: field, queue: queue), side = TerrainRenderer.mapSide + 2, texel = HeightField.texel(level: tile.level)
        var worst = 0.0, sum = 0.0, n = 0
        for j in stride(from: 5, to: side - 5, by: 7) { for i in stride(from: 5, to: side - 5, by: 7) {
            let a = SIMD2((Double(i) - 4.5) / 256 * 2 - 1, (Double(j) - 4.5) / 256 * 2 - 1), e = abs(Double(gpu[j * side + i]) - field.sample(tile.direction(a), texel: texel).metres)
            worst = max(worst, e.isNaN ? .infinity : e); sum += e * e; n += 1
        } }
        return (worst, sqrt(sum / Double(n)))
    }

    private func buffer(_ mesh: [HullVertex]) throws -> (MTLBuffer, Int) {
        guard let b = device.makeBuffer(bytes: mesh, length: mesh.count * MemoryLayout<HullVertex>.stride) else { throw RendererError.render("no buffer memory") }
        return (b, mesh.count)
    }
    private func mesh(_ m: StructureDraw.Mesh, dynamicMeshes: [Int: [HullVertex]] = [:]) throws -> (MTLBuffer, Int) {
        if let b = meshes[m] { return b }
        let b: (MTLBuffer, Int)
        switch m {
        case .station(let id): b = try buffer(StationMesh.build(id))
        case .modularStation(let sig):
            let verts = dynamicMeshes[sig] ?? StationMesh.build(.meridianDock)
            b = try buffer(verts)
        case .evaSuit: b = try buffer(StationMesh.evaAstronaut())
        case .outpostHab: b = try buffer(StationMesh.outpostHabitat())
        case .outpostSolar: b = try buffer(StationMesh.outpostSolarArray())
        case .outpostRTG: b = try buffer(StationMesh.outpostRTGArray())
        case .outpostComms: b = try buffer(StationMesh.outpostCommsRelay())
        case .probe: b = try buffer(StationMesh.probe())
        case .rover: b = try buffer(StationMesh.rover())
        case .beacon: b = try buffer(StationMesh.beacon())
        case .freighter: b = try buffer(StationMesh.freighter())
        case .wingmanMeridian: b = try buffer(MeridianMesh.build())
        }
        meshes[m] = b
        return b
    }
    /// Shadows that the nearest station throws on itself.
    private func drawStructureShadow(_ s: StructureDraw, dynamicMeshes: [Int: [HullVertex]], commands: MTLCommandBuffer) throws {
        if structureShadow == nil {
            let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Renderer.depthFormat, width: 2048, height: 2048, mipmapped: false)
            t.usage = [.renderTarget, .shaderRead]; t.storageMode = .private
            structureShadow = device.makeTexture(descriptor: t)
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: "structureShadowVertex"); d.depthAttachmentPixelFormat = Renderer.depthFormat
            if hasEncodedFirstFrame { framePathPipelineCompiles += 1 }
            structureShadowPipeline = try pipelineRegistry.makeRenderPipeline(descriptor: d)
        }
        let d = structureShadowPass ?? {
            let desc = MTLRenderPassDescriptor()
            desc.depthAttachment.clearDepth = 1; desc.depthAttachment.loadAction = .clear; desc.depthAttachment.storeAction = .store
            structureShadowPass = desc
            return desc
        }()
        let m = try mesh(s.mesh, dynamicMeshes: dynamicMeshes)
        var u = s.uniforms
        d.depthAttachment.texture = structureShadow
        d.sampleBufferAttachments[0]?.sampleBuffer = nil
        guard let e = PassClock.render(passClock, .shadows, d, commands), let p = structureShadowPipeline else { throw RendererError.render("no encoder") }
        e.setRenderPipelineState(p); e.setDepthStencilState(shadowDepth); e.setDepthBias(1.2, slopeScale: 1.8, clamp: 0.01)
        e.setVertexBuffer(m.0, offset: 0, index: 1); e.setVertexBytes(&u, length: MemoryLayout<StructureUniforms>.stride, index: 2)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: m.1); e.endEncoding()
    }

    /// The ground of a frame: chosen tiles, their place in the arena and the uniforms.
    private struct GroundPass { var plan: TerrainRenderer.Plan; var uniforms: TerrainFrameData; var draws: (MTLBuffer, Int); var rocks: (MTLBuffer, Int)? }
    private func prepareGround(_ scene: RenderScene, frame: FrameUniforms, commands: MTLCommandBuffer) throws -> GroundPass? {
        guard let t = scene.terrain else { return nil }
        let g = try makeGround(); g.isBusy = (passClock?.times.frame ?? 0) > 10.5
        let plan = g.plan(t, pose: scene.pose, aspect: Double(frame.right.w / frame.up.w))
        g.make(plan, scene: t, noise: noise, earthDay: earthDay, relief: reliefMaps, clock: passClock, commands: commands)
        var f = g.uniforms(t, air: scene.air, frame: frame, pose: scene.pose, height: Double(frame.viewport.y))
        guard let draws = store(plan.draws) else { return nil }
        let stones = store(plan.rocks)
        g.drawShadows(plan, &f, draws: draws, casters: store(plan.casters), rocks: stones, camera: t.anchor.camera, isComplete: t.isComplete, clock: passClock, commands: commands)
        return GroundPass(plan: plan, uniforms: f, draws: draws, rocks: stones)
    }

    /// Encodes one frame. The scene is drawn at the given scale of the target and then resampled.
    public func encode(_ scene: RenderScene, into target: MTLTexture, commands: MTLCommandBuffer, scale: Double = 1, settles: Bool = false) throws {
        inFlight.wait()
        let gate = inFlight
        commands.addCompletedHandler { _ in gate.signal() }
        passClock?.begin(commands)
        arenaIndex = (arenaIndex + 1) % arenas.count
        arenaOffset = 0
        let samples = device.supportsTextureSampleCount(scene.options.samples) ? scene.options.samples : 1
        let scale = scale * min(1, max(0.5, scene.detailScale))
        let w = max(16, Int(Double(target.width) * scale)), h = max(16, Int(Double(target.height) * scale))
        let t = try targets(width: w, height: h, samples: samples), p = try pipelines(samples: samples)
        var frame = scene.frame
        // Line and point sizes are given in target pixels.
        frame.viewport = SIMD4(Float(target.width), Float(target.height), 1 / Float(target.width), 1 / Float(target.height))

        let now = Double(DispatchTime.now().uptimeNanoseconds) / 1e9
        // Eyes take about a second to settle. Still pictures start settled.
        if !settles { frame.adapt.w = Float(1 - exp(-min(max(now - lastFrame, 0.001), 0.2) * 1.6)) }
        lastFrame = now
        var airFrame = scene.air?.frame ?? AirFrameData()
        let sky = try scene.air.map { _ in try makeAir() }, clouds = try scene.air.flatMap { try sky?.prepare(&airFrame, scene: $0, frame: &frame, noise: noise, width: w, height: h, settles: settles, clock: passClock, commands: commands) }
        let groundPass = try prepareGround(scene, frame: frame, commands: commands), legs = store(scene.gear)
        if grains == nil, !scene.grains.isEmpty { grains = try GrainRenderer(device: device, library: library, registry: pipelineRegistry) }
        let ready = try grains?.prepare(scene.grains, ice: scene.ice, frame: &frame, clock: passClock, commands: commands, copy: copy) ?? []
        drawn = (ready.reduce(0) { $0 + $1.scene.frame.count }, scene.spheres.count + scene.suns.count + scene.underlay.count + scene.comets.count / 3)
        var deck = scene.cockpit
        if deck != nil { if cockpit == nil { cockpit = try CockpitRenderer(device: device, library: library, registry: pipelineRegistry) }; cockpit!.prepare(&deck!, shadowDepth: shadowDepth, clock: passClock, commands: commands) { store($0) } }
        // The ship's shadow map is good until the light, the panels or the legs move.
        let shade = HullShade(matrix: frame.shadowMatrix, panels: frame.panelsPort.w, legs: scene.gearExtension)
        if scene.showsShip, hullShade.map({ !$0.isClose(to: shade) }) ?? true {
            hullShade = shade
            let d = MTLRenderPassDescriptor()
            d.depthAttachment.texture = shadowMap
            d.depthAttachment.clearDepth = 1
            d.depthAttachment.loadAction = .clear
            d.depthAttachment.storeAction = .store
            guard let e = PassClock.render(passClock, .shadows, d, commands) else { throw RendererError.render("no encoder") }
            e.setRenderPipelineState(shadowPipeline)
            e.setDepthStencilState(shadowDepth)
            e.setDepthBias(1.2, slopeScale: 1.6, clamp: 0.01)
            e.setVertexBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 0)
            e.setVertexBuffer(hull, offset: 0, index: 1)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: hullCount)
            if let legs { e.setVertexBuffer(legs.0, offset: legs.1, index: 1); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: scene.gear.count) }
            e.endEncoding()
        }

        if let s = scene.structures.first(where: { $0.uniforms.info.z > 0.5 }) { try drawStructureShadow(s, dynamicMeshes: scene.dynamicMeshes, commands: commands) }
        if scene.showsNoseRing, noseRing == nil { noseRing = try buffer(StationMesh.noseRing()) }

        guard let e = PassClock.render(passClock, .scene, t.scenePass, commands) else { throw RendererError.render("no encoder") }
        e.setVertexBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 0)
        e.setFragmentBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 0)
        e.setFragmentTexture(noise, index: 0)
        e.setFragmentTextures([earthDay, earthMask, earthLights, shadowMap], range: 1..<5)
        e.setFragmentTextures(reliefMaps, range: 8..<11)
        e.setFragmentBuffer(landforms, offset: 0, index: 5)
        e.setFragmentTexture(bands, index: 11)
        e.setFragmentBytes(&airFrame, length: MemoryLayout<AirFrameData>.stride, index: 6)
        e.setFragmentTextures([sky?.table ?? blankWeather, sky?.sky ?? blankWeather, sky?.volume ?? blankHaze, clouds?.color ?? blankWeather, clouds?.far ?? blankWeather, sky?.weather ?? blankWeather], range: 12..<18)
        e.setFragmentTexture(skyMap, index: 18)
        var land = groundPass.map { LandShadeData($0.uniforms) } ?? LandShadeData()
        e.setFragmentBytes(&land, length: MemoryLayout<LandShadeData>.stride, index: 7); e.setFragmentTexture(groundPass == nil ? blankLand : self.ground?.shadows ?? blankLand, index: 7)

        func instances<T>(_ values: [T], _ state: MTLRenderPipelineState, _ depth: MTLDepthStencilState, type: MTLPrimitiveType = .triangleStrip, vertices: Int = 4) {
            guard !values.isEmpty else { return }
            e.setRenderPipelineState(state)
            e.setDepthStencilState(depth)
            guard upload(values, e, index: 1) else { return }
            e.drawPrimitives(type: type, vertexStart: 0, vertexCount: vertices, instanceCount: values.count)
        }
        func flightDeck(isGlass: Bool) throws {
            guard let deck, let cockpit else { return }
            cockpit.draw(deck, cabin: try pipeline("cabinVertex", "cabinFragment", samples: samples, blend: false), screen: try pipeline("deckScreenVertex", "deckScreenFragment", samples: samples, blend: false), canopy: try pipeline("cabinVertex", "canopyFragment", samples: samples),
                         write: writeDepth, read: readDepth, encoder: e, isGlass: isGlass)
            e.setFragmentTexture(shadowMap, index: 4)
        }
        // Solid ground goes first where there is air, so the sky behind it is never worked out.
        var ground = groundPass
        let isGroundFirst = scene.air != nil && scene.underlay.isEmpty && (ground?.uniforms.fade.x ?? 0) > 0.999
        func drawGround() throws {
            guard ground != nil, let g = self.ground, let t = scene.terrain else { return }
            e.setDepthStencilState(writeDepth)
            try g.draw(ground!.plan, &ground!.uniforms, scene: t, draws: ground!.draws, rocks: ground!.rocks, encoder: e, samples: samples)
        }
        // The flight deck goes first, so nothing behind it is ever shaded. Where the sky is painted over everything, it has to come after that.
        let isDeckFirst = scene.air == nil || isGroundFirst
        if isDeckFirst { try flightDeck(isGlass: false) }
        if isGroundFirst { try drawGround() }
        if scene.showsSky {
            e.setRenderPipelineState(p.sky)
            e.setDepthStencilState(readDepth)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            if !scene.deepSky.isEmpty { instances(scene.deepSky, p.deepSky, readDepth) }
            e.setRenderPipelineState(p.star); e.setDepthStencilState(readDepth)
            e.setVertexBuffer(starStore, offset: 0, index: 1)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: starCount)
        }
        let hasAir = scene.air != nil, spriteStore = store(scene.sprites)
        func sprites(_ range: Range<Int>) {
            guard !range.isEmpty, let spriteStore else { return }
            e.setRenderPipelineState(p.sprite); e.setDepthStencilState(readDepth)
            e.setVertexBuffer(spriteStore.0, offset: spriteStore.1, index: 1); e.setFragmentBuffer(spriteStore.0, offset: spriteStore.1, index: 1)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: range.count, baseInstance: range.lowerBound)
        }
        let fwd = SIMD3<Float>(frame.forward.x, frame.forward.y, frame.forward.z)
        let rgt = SIMD3<Float>(frame.right.x, frame.right.y, frame.right.z)
        let upv = SIMD3<Float>(frame.up.x, frame.up.y, frame.up.z)
        let tanX = frame.right.w, tanY = frame.up.w
        let secX = sqrt(1 + tanX * tanX), secY = sqrt(1 + tanY * tanY)
        func inFrustum(_ center: SIMD3<Float>, radius: Float) -> Bool {
            let z = simd_dot(center, fwd)
            if z < -radius { return false }
            let rPad = radius * 1.15
            if abs(simd_dot(center, rgt)) > max(z, 0) * tanX + rPad * secX { return false }
            if abs(simd_dot(center, upv)) > max(z, 0) * tanY + rPad * secY { return false }
            return true
        }
        var culledCount = 0
        func cullSpheres(_ list: [SphereInstance], scale: Float = 1.0) -> [SphereInstance] {
            guard list.count > 4 else { return list }
            let kept = list.filter { inFrustum(SIMD3($0.center.x, $0.center.y, $0.center.z), radius: $0.center.w * max(scale, $0.ring.y)) }
            culledCount += list.count - kept.count
            return kept
        }
        let visibleAirs = cullSpheres(scene.airs, scale: 1.08)
        let visibleAuroras: [AuroraInstance] = scene.auroras.count > 4 ? scene.auroras.filter { inFrustum(SIMD3($0.center.x, $0.center.y, $0.center.z), radius: $0.center.w * 1.12) } : scene.auroras
        let visibleDust = cullSpheres(scene.dustRings, scale: 1.05)
        let visibleRings = cullSpheres(scene.rings, scale: 1.05)
        let visibleTori: [PlasmaTorusInstance] = scene.plasmaTori.count > 4 ? scene.plasmaTori.filter { inFrustum(SIMD3($0.center.x, $0.center.y, $0.center.z), radius: $0.center.w * $0.axisZ.w * 1.1) } : scene.plasmaTori
        culledCount += (scene.auroras.count - visibleAuroras.count) + (scene.plasmaTori.count - visibleTori.count)

        /// Everything beyond the air of the body below.
        func farThings() {
            instances(scene.suns, p.corona, readDepth)
            if !hasAir { sprites(0..<scene.sprites.count) }
            instances(visibleAirs, p.air, readDepth)
            instances(visibleAuroras, p.aurora, readDepth)
            instances(visibleDust, p.dust, readDepth)
            instances(visibleTori, p.torus, readDepth)
            instances(visibleRings, p.ring, readDepth)
            instances(scene.comets, p.comet, readDepth)
        }
        let split = hasAir ? min(scene.farSprites, scene.sprites.count) : 0
        instances(scene.suns, p.surface, writeDepth)
        // Bodies that fill a good part of the view get their own program. The order stays as it was.
        var small: [SphereInstance] = []
        for s in scene.spheres {
            let away = simd_length(SIMD3(s.center.x, s.center.y, s.center.z))
            if s.center.w > away * 0.12, let own = surface(kind: Int(s.axisY.w), samples: samples) {
                instances(small, p.surface, writeDepth); small = []
                var near = s; let first = Int(s.ground.x), seen = s.ground.y > 0 ? LandformView.seen(LandformList.shared.values[first..<first + Int(s.ground.y)], on: s, frame: frame) : []
                if s.ground.y > 0, let list = store(seen) { near.ground.x = 0; near.ground.y = Float(seen.count); e.setFragmentBuffer(list.0, offset: list.1, index: 5) } else if seen.isEmpty { near.ground.y = 0 }
                instances([near], own, writeDepth); e.setFragmentBuffer(landforms, offset: 0, index: 5)
            } else { small.append(s) }
        }
        instances(small, p.surface, writeDepth)
        instances(scene.underlay, p.surface, readDepth)
        if hasAir {
            sprites(0..<split)
            farThings()
            e.setRenderPipelineState(try pipeline("screenVertex", "airSkyFragment", samples: samples, twoSources: true)); e.setDepthStencilState(isGroundFirst ? readDepth : noDepth)
            e.setFragmentBytes(&airFrame, length: MemoryLayout<AirFrameData>.stride, index: 1)
            // The sky lies just beyond the farthest ground and in front of other worlds.
            let far = isGroundFirst ? ground!.plan.draws.reduce(Float(1)) { max($0, simd_length(SIMD3($1.center.x, $1.center.y, $1.center.z)) + $1.detail.w * 512) } : 1
            if isGroundFirst { e.setViewport(MTLViewport(originX: 0, originY: 0, width: Double(w), height: Double(h), znear: Double(min(frame.forward.w / (far * 1.05), 1)), zfar: 1)) }
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            if isGroundFirst { e.setViewport(MTLViewport(originX: 0, originY: 0, width: Double(w), height: Double(h), znear: 0, zfar: 1)) }
        }
        if !isGroundFirst { try drawGround() }
        if !isDeckFirst { try flightDeck(isGlass: false) }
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
            if let legs { e.setVertexBuffer(legs.0, offset: legs.1, index: 1); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: scene.gear.count) }
            if scene.showsNoseRing, let ring = noseRing { e.setVertexBuffer(ring.0, offset: 0, index: 1); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: ring.1) }
        }
        if !scene.structures.isEmpty {
            e.setRenderPipelineState(try pipeline("structureVertex", "structureFragment", samples: samples, blend: false)); e.setDepthStencilState(writeDepth)
            e.setFragmentTexture(structureShadow ?? shadowMap, index: 4)
            for s in scene.structures {
                let m = try mesh(s.mesh, dynamicMeshes: scene.dynamicMeshes)
                var u = s.uniforms
                e.setVertexBuffer(m.0, offset: 0, index: 1)
                e.setVertexBytes(&u, length: MemoryLayout<StructureUniforms>.stride, index: 2); e.setFragmentBytes(&u, length: MemoryLayout<StructureUniforms>.stride, index: 2)
                e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: m.1)
            }
            e.setFragmentTexture(shadowMap, index: 4)
        }
        // The sheet of the rings lies behind the lumps in front of it.
        if !hasAir, scene.ice != nil { farThings() }
        if var ice = scene.ice {
            e.setDepthStencilState(writeDepth)
            if let lumps = ready.first(where: { $0.scene.frame.kind == .ice }) { grains!.drawIce(lumps, near: &ice.near, state: try pipeline("grainIceVertex", "grainIceFragment", samples: samples, blend: false), encoder: e) } else {
                e.setRenderPipelineState(try pipeline("iceVertex", "iceFragment", samples: samples, blend: false))
                e.setVertexBytes(&ice.near, length: MemoryLayout<IceFrameData>.stride, index: 1); e.setFragmentBytes(&ice.near, length: MemoryLayout<IceFrameData>.stride, index: 1)
                e.setVertexBuffer(rocks, offset: 0, index: 2)
                e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: rockCount, instanceCount: IceScene.nearSide * IceScene.nearSide * 4)
            }
            e.setRenderPipelineState(try pipeline("iceCardVertex", "iceCardFragment", samples: samples, blend: false))
            e.setVertexBytes(&ice.far, length: MemoryLayout<IceFrameData>.stride, index: 1); e.setFragmentBytes(&ice.far, length: MemoryLayout<IceFrameData>.stride, index: 1)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: IceScene.farSide * IceScene.farSide)
        }
        if !hasAir, scene.ice == nil { farThings() }
        if hasAir, clouds != nil {
            e.setRenderPipelineState(try pipeline("screenVertex", "cloudFragment", samples: samples)); e.setDepthStencilState(readDepth)
            e.setFragmentBytes(&airFrame, length: MemoryLayout<AirFrameData>.stride, index: 1)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        if hasAir { sprites(split..<scene.sprites.count) }
        instances(scene.segments, p.line, readDepth)
        instances(scene.plumes, p.plume, readDepth, type: .triangle, vertices: 36)
        if !scene.handles.isEmpty { instances(scene.handles, try pipeline("handleVertex", "handleFragment", samples: samples, blend: false), writeDepth, type: .triangle, vertices: 144) }
        if var glow = scene.plasma {
            e.setRenderPipelineState(try pipeline("plasmaVertex", "plasmaFragment", samples: samples)); e.setDepthStencilState(readDepth)
            e.setVertexBytes(&glow, length: MemoryLayout<PlasmaData>.stride, index: 1); e.setFragmentBytes(&glow, length: MemoryLayout<PlasmaData>.stride, index: 1)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 36)
        }
        for g in ready where g.scene.frame.kind != .ice {
            e.setDepthStencilState(readDepth)
            grains!.drawPoints(g, state: g.scene.frame.kind == .sparks ? try pipeline("sparkVertex", "sparkFragment", samples: samples) : try pipeline("dustGrainVertex", "dustGrainFragment", samples: samples), encoder: e)
        }
        try flightDeck(isGlass: true)
        e.endEncoding()

        guard let m = PassClock.compute(passClock, .bloom, commands) else { throw RendererError.render("no encoder") }
        lastEye = t.eye
        m.setComputePipelineState(meter); m.setBuffer(t.eye, offset: 0, index: 0); m.setBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 1); m.setTexture(t.resolved, index: 0)
        m.dispatchThreads(MTLSize(width: 1, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 1, height: 1, depth: 1)); m.endEncoding()

        // Bloom: shrink the bright parts step by step, then add them back while growing using cached descriptors.
        func pass(_ state: MTLRenderPipelineState, _ sources: [MTLTexture], descriptor d: MTLRenderPassDescriptor, more: (MTLRenderCommandEncoder) -> Void = { _ in }) throws {
            guard let e = PassClock.render(passClock, .bloom, d, commands) else { throw RendererError.render("no encoder") }
            e.setRenderPipelineState(state)
            e.setFragmentBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 0)
            e.setFragmentBuffer(t.eye, offset: 0, index: 1)
            for (i, s) in sources.enumerated() { e.setFragmentTexture(s, index: i) }
            more(e)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            e.endEncoding()
        }
        try pass(bright, [t.resolved], descriptor: t.brightPass)
        for i in 1..<Renderer.bloomLevels { try pass(down, [t.downs[i - 1]], descriptor: t.downPasses[i - 1]) }
        for i in (1..<Renderer.bloomLevels).reversed() { try pass(grow, [t.downs[i]], descriptor: t.upPasses[i - 1]) }
        var last = PostEffects.uniforms(for: scene, aspect: Float(target.width) / Float(target.height))
        t.finishPass.colorAttachments[0].texture = target
        try pass(finish, [t.resolved, t.downs[0], noise], descriptor: t.finishPass) { e in
            e.setVertexBytes(&last, length: MemoryLayout<PostUniforms>.stride, index: 1); e.setVertexTexture(t.resolved, index: 0)
            e.setFragmentBytes(&last, length: MemoryLayout<PostUniforms>.stride, index: 2)
        }
        var instanceCount = scene.spheres.count + scene.airs.count + scene.rings.count + scene.suns.count
        instanceCount += scene.sprites.count + scene.segments.count + scene.rocks.count
        instanceCount += scene.plumes.count + scene.comets.count + scene.auroras.count + scene.structures.count
        let particleCount = scene.grains.count * 256 + scene.sprites.count + scene.rocks.count
        var drawCalls = 12 + scene.structures.count
        if scene.showsSky { drawCalls += 2 }
        if scene.showsShip { drawCalls += 1 }
        if !scene.spheres.isEmpty { drawCalls += 1 }
        if !scene.rings.isEmpty { drawCalls += 1 }
        if !scene.sprites.isEmpty { drawCalls += 1 }
        if !scene.segments.isEmpty { drawCalls += 1 }
        if !scene.comets.isEmpty { drawCalls += 1 }
        if !scene.plumes.isEmpty { drawCalls += 1 }
        if !scene.auroras.isEmpty { drawCalls += 1 }
        if scene.terrain != nil { drawCalls += 2 }
        if !visibleTori.isEmpty { drawCalls += 1 }
        instanceCount += visibleTori.count
        let gpuMs = passClock?.times.frame ?? 0
        let wallMs = (Double(DispatchTime.now().uptimeNanoseconds) / 1e9 - now) * 1000.0
        let sampleMs = gpuMs > 0.05 ? gpuMs : max(wallMs, 0.1)
        recentFrameRing[recentFrameCursor] = sampleMs
        recentFrameCursor = (recentFrameCursor + 1) % 60
        if recentFrameCount < 60 { recentFrameCount += 1 }
        metricsFrameCounter &+= 1
        if metricsFrameCounter == 1 || metricsFrameCounter % 30 == 0 {
            let n = recentFrameCount
            for idx in 0..<n { recentFrameScratch[idx] = recentFrameRing[idx] }
            recentFrameScratch[0..<n].sort()
            cachedP95Ms = recentFrameScratch[min(n - 1, max(0, Int((0.95 * Double(n)).rounded(.up)) - 1))]
        }
        lastMetrics = LiveRenderMetrics(
            gpuName: device.name,
            drawCalls: drawCalls,
            instanceCount: instanceCount,
            particleCount: particleCount,
            frameTimeMs: sampleMs,
            frameP95Ms: cachedP95Ms,
            appFootprintBytes: 0,
            terrainCacheBytes: self.ground?.bytes ?? 0,
            culledInstances: culledCount
        )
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
        var scene = scene
        scene.terrain?.isComplete = true
        try encode(scene, into: target, commands: c, settles: true)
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
    public func benchmark(name: String, width: Int, height: Int, frames: Int, warmup: Int = 30, scale: Double = 1.0, inset: (size: SIMD2<Int>, scene: (Int) -> RenderScene)? = nil, scene: (Int) -> RenderScene) throws -> FrameStatistics {
        if scenePipelines[4] == nil { try prewarm(samples: [4], includeSubsystems: true) }
        let target = try offscreenTarget(width, height), small = try inset.map { try offscreenTarget($0.size.x, $0.size.y) }
        var total: [Double] = [], gpu: [Double] = []
        for i in 0..<(frames + warmup) {
            let start = DispatchTime.now().uptimeNanoseconds
            let compilesBefore = framePathPipelineCompiles
            var sceneBuildMs = 0.0
            var encodeMs = 0.0
            var gpuMs = 0.0
            try autoreleasepool {
                let spID = OSSignpostID(log: FrameProfiler.signpostLog)
                os_signpost(.begin, log: FrameProfiler.signpostLog, name: "Frame", signpostID: spID, "%{public}s", name)
                guard let c = queue.makeCommandBuffer() else { throw RendererError.render("no command buffer") }
                let tScene0 = DispatchTime.now().uptimeNanoseconds
                let built = scene(i)
                let tScene1 = DispatchTime.now().uptimeNanoseconds
                sceneBuildMs = Double(tScene1 - tScene0) / 1e6
                try encode(built, into: target, commands: c, scale: scale)
                // The inset refreshes at half the rate of the main view, as it does on the Flight Deck.
                if let inset, let small, i % 2 == 0 { try encode(inset.scene(i), into: small, commands: c) }
                let tEnc1 = DispatchTime.now().uptimeNanoseconds
                encodeMs = Double(tEnc1 - tScene1) / 1e6
                c.commit()
                c.waitUntilCompleted()
                os_signpost(.end, log: FrameProfiler.signpostLog, name: "Frame", signpostID: spID)
                if let e = c.error { throw RendererError.render(e.localizedDescription) }
                gpuMs = (c.gpuEndTime - c.gpuStartTime) * 1000
                if i >= warmup { gpu.append(gpuMs) }
            }
            hasEncodedFirstFrame = true
            let totalMs = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
            if i >= warmup { total.append(totalMs) }
            if let profiler {
                profiler.record(FrameTraceSample(
                    scene: name,
                    frameIndex: i,
                    isWarmup: i < warmup,
                    totalMs: totalMs,
                    sceneBuildMs: sceneBuildMs,
                    encodeMs: encodeMs,
                    gpuMs: gpuMs,
                    pipelineCompiles: framePathPipelineCompiles - compilesBefore,
                    terrainCacheBytes: terrainCacheBytes,
                    ramBytes: PerformanceBudget.processFootprintBytes()
                ))
            }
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
