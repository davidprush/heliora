import Foundation
import HelioraCore
import Metal
import simd

/// Carries the stones back from the thread that finds them. It is read only after that thread is done.
private final class Found: @unchecked Sendable { var rocks: [GroundRockData] = [] }

/// Keeps the tiles around the camera, makes missing ones on the GPU and draws them.
public struct StreamingBudget: Equatable, Sendable {
    public var timeBudgetMs: Double
    public var byteBudget: Int
    public var maxPatchesPerFrame: Int
    public init(timeBudgetMs: Double = 1.0, byteBudget: Int = 8 * 1024 * 1024, maxPatchesPerFrame: Int = 6) {
        self.timeBudgetMs = timeBudgetMs; self.byteBudget = byteBudget; self.maxPatchesPerFrame = maxPatchesPerFrame
    }
    public static let m5 = StreamingBudget(timeBudgetMs: 1.0, byteBudget: 8 * 1024 * 1024, maxPatchesPerFrame: 6)
    public static let m1 = StreamingBudget(timeBudgetMs: 0.75, byteBudget: 4 * 1024 * 1024, maxPatchesPerFrame: 4)
}

final class TerrainRenderer {
    var streamingBudget: StreamingBudget = .m5
    static let slots = 1200, batch = 8, meshSide = 33, mapSide = 264, colorSide = 132, shadowSide = 1536
    /// Tiles split when the camera is closer than this many tile widths.
    static let splitDistance = 2.6
    private let device: MTLDevice, meshPipeline, heightPipeline, normalPipeline, colorPipeline: MTLComputePipelineState
    private let shadowPipeline: MTLRenderPipelineState, rockShadowPipeline: MTLRenderPipelineState
    private let library: MTLLibrary
    private let registry: PipelineRegistry
    private var pipelines: [Int: (ground: MTLRenderPipelineState, rocks: MTLRenderPipelineState)] = [:]
    private let mesh, frames, indices, shaper: MTLBuffer, indexCount: Int
    private let normals, colors, heights: MTLTexture
    let shadows: MTLTexture
    private let shadowDepth: MTLDepthStencilState
    private var maps: [BodyID: MTLTexture] = [:]
    private let blankMap: MTLTexture
    private let rockMesh: MTLBuffer, rockCount: Int

    private struct Slot { var tile: CubeTile?; var used = 0; var height = 0.0; var direction = Vec3.zero; var kids = SIMD4<Int32>(repeating: -1) }
    private var pool = [Slot](repeating: Slot(), count: slots)
    private var index: [CubeTile: Int] = [:]
    private var body: BodyID?, frameNumber = 0
    private var landforms: MTLBuffer?
    private var fields = RockField()
    /// Where a shadow map lay when it was drawn.
    private struct KeptShadow { var frame: Int, body: BodyID?, camera: Vec3, sun: SIMD3<Float>, matrix: simd_float4x4, reach: Float }
    private var keptShadows = [KeptShadow?](repeating: nil, count: ShadowCascades.count)
    /// Bytes held by tiles and shadow maps.
    let bytes: Int
    private(set) var tilesDrawn = 0, tilesMade = 0
    var tilesHeld: Int { index.count }

    private let pits: MTLTexture
    /// Set while frames take long. New ground then arrives one square at a time.
    var isBusy = false
    init(device: MTLDevice, library: MTLLibrary, registry: PipelineRegistry, rockMesh: MTLBuffer, rockCount: Int) throws {
        self.registry = registry
        self.device = device; self.library = library; self.rockMesh = rockMesh; self.rockCount = rockCount
        func compute(_ n: String) throws -> MTLComputePipelineState {
            guard let f = library.makeFunction(name: n) else { throw RendererError.shader("\(n) is missing") }
            return try registry.makeComputePipeline(function: f)
        }
        meshPipeline = try compute("terrainMesh"); heightPipeline = try compute("terrainHeights"); normalPipeline = try compute("terrainNormals"); colorPipeline = try compute("terrainColors")
        func texture(_ format: MTLPixelFormat, _ side: Int, _ count: Int, _ usage: MTLTextureUsage) throws -> MTLTexture {
            let d = MTLTextureDescriptor()
            d.textureType = .type2DArray; d.pixelFormat = format; d.width = side; d.height = side; d.arrayLength = count; d.usage = usage; d.storageMode = .private
            guard let t = device.makeTexture(descriptor: d) else { throw RendererError.texture("terrain") }
            return t
        }
        normals = try texture(.rg16Snorm, TerrainRenderer.mapSide, TerrainRenderer.slots, [.shaderRead, .shaderWrite])
        colors = try texture(.rgba8Unorm, TerrainRenderer.colorSide, TerrainRenderer.slots, [.shaderRead, .shaderWrite])
        heights = try texture(.rgba32Float, TerrainRenderer.mapSide + 2, TerrainRenderer.batch, [.shaderRead, .shaderWrite])
        shadows = try texture(.depth32Float, TerrainRenderer.shadowSide, ShadowCascades.count, [.renderTarget, .shaderRead])
        let one = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r16Uint, width: 1, height: 1, mipmapped: false)
        guard let blank = device.makeTexture(descriptor: one) else { throw RendererError.texture("terrain") }
        blankMap = blank
        // Small craters are drawn once into a volume with all its smaller versions.
        let c = MTLTextureDescriptor(); c.textureType = .type3D; c.pixelFormat = .rgba8Snorm; c.width = 128; c.height = 128; c.depth = 128; c.mipmapLevelCount = 8; c.usage = [.shaderRead, .shaderWrite]; c.storageMode = .private
        let dig = try compute("craterMake")
        guard let pit = device.makeTexture(descriptor: c), let commands = device.makeCommandQueue()?.makeCommandBuffer(), let e = commands.makeComputeCommandEncoder() else { throw RendererError.texture("craters") }
        e.setComputePipelineState(dig); e.setTexture(pit, index: 0); e.dispatchThreads(MTLSize(width: 128, height: 128, depth: 128), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 4)); e.endEncoding()
        guard let blit = commands.makeBlitCommandEncoder() else { throw RendererError.texture("craters") }
        blit.generateMipmaps(for: pit); blit.endEncoding(); commands.commit(); commands.waitUntilCompleted()
        pits = pit

        let n = TerrainRenderer.meshSide
        var list: [UInt16] = []
        for j in 0..<(n - 1) { for i in 0..<(n - 1) { let a = j * n + i; list += [a, a + 1, a + n, a + 1, a + n + 1, a + n].map(UInt16.init) } }
        for edge in 0..<4 { for k in 0..<(n - 1) {
            func rim(_ k: Int) -> Int { edge == 0 ? k : edge == 1 ? k * n + n - 1 : edge == 2 ? n * n - 1 - k : (n - 1 - k) * n }
            let a = rim(k), b = rim(k + 1), c = n * n + edge * n + k
            list += [a, c, b, b, c, c + 1].map(UInt16.init)
        } }
        indexCount = list.count
        let vertices = TerrainRenderer.slots * n * n * 24, shape = 4 * TerrainRenderer.batch * TerrainTileData.stride
        guard let i = device.makeBuffer(bytes: list, length: list.count * 2), let m = device.makeBuffer(length: vertices, options: .storageModePrivate), let f = device.makeBuffer(length: TerrainRenderer.slots * 48, options: .storageModePrivate),
              let s = device.makeBuffer(length: shape, options: .storageModeShared) else { throw RendererError.render("no buffer memory") }
        indices = i; mesh = m; frames = f; shaper = s
        bytes = normals.allocatedSize + colors.allocatedSize + heights.allocatedSize + shadows.allocatedSize + vertices + f.length + s.length

        let depth = MTLDepthStencilDescriptor()
        depth.depthCompareFunction = .lessEqual; depth.isDepthWriteEnabled = true
        shadowDepth = device.makeDepthStencilState(descriptor: depth)!
        func shadow(_ name: String) throws -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: name); d.depthAttachmentPixelFormat = .depth32Float; d.inputPrimitiveTopology = .triangle
            return try registry.makeRenderPipeline(descriptor: d)
        }
        shadowPipeline = try shadow("terrainShadowVertex"); rockShadowPipeline = try shadow("groundRockShadowVertex")
    }

    func prewarm(samples: [Int]) throws {
        for s in samples {
            _ = try pipeline(samples: s, solid: true)
            _ = try pipeline(samples: s, solid: false)
        }
    }

    func trimCache() {
        index = [:]
        pool = [Slot](repeating: Slot(), count: TerrainRenderer.slots)
        fields = RockField()
    }

    private func pipeline(samples: Int, solid: Bool) throws -> (ground: MTLRenderPipelineState, rocks: MTLRenderPipelineState) {
        let key = solid ? -samples : samples
        if let p = pipelines[key] { return p }
        func make(_ v: String, _ f: String) throws -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: v); d.fragmentFunction = library.makeFunction(name: f); d.rasterSampleCount = samples; d.depthAttachmentPixelFormat = .depth32Float
            let c = d.colorAttachments[0]!
            c.pixelFormat = .rgba16Float; c.isBlendingEnabled = !solid        // the GPU can drop hidden ground before shading it
            c.sourceRGBBlendFactor = .one; c.sourceAlphaBlendFactor = .one; c.destinationRGBBlendFactor = .oneMinusSourceAlpha; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try registry.makeRenderPipeline(descriptor: d)
        }
        let p = (try make("terrainVertex", "terrainFragment"), try make("groundRockVertex", "groundRockFragment"))
        pipelines[key] = p
        return p
    }

    private func map(_ id: BodyID) -> MTLTexture {
        if let t = maps[id] { return t }
        guard let m = ReliefMap.of(id) else { return blankMap }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r16Uint, width: m.width, height: m.height, mipmapped: false)
        d.storageMode = .shared
        guard let t = device.makeTexture(descriptor: d) else { return blankMap }
        t.replace(region: MTLRegionMake2D(0, 0, m.width, m.height), mipmapLevel: 0, withBytes: m.samples, bytesPerRow: m.width * 2)
        maps[id] = t
        return t
    }

    // MARK: Choosing tiles

    struct Plan { var draws: [TileDrawData] = [], casters: [TileDrawData] = []; var made: [(tile: CubeTile, slot: Int, height: Double)] = []; var rocks: [GroundRockData] = []; var startedAt: UInt64 = DispatchTime.now().uptimeNanoseconds; var isComplete: Bool = false }

    private func claim(_ tile: CubeTile, _ field: HeightField, into plan: inout Plan, limit: Int) -> Int? {
        if let i = index[tile] { pool[i].used = frameNumber; return i }
        guard plan.made.count < limit else { return nil }
        if !plan.isComplete && !plan.made.isEmpty {
            let elapsedMs = Double(DispatchTime.now().uptimeNanoseconds - plan.startedAt) / 1_000_000.0
            if elapsedMs >= streamingBudget.timeBudgetMs { return nil }
        }
        // The slot that has waited longest is used again. Slots of this frame are never taken.
        var best = -1, oldest = frameNumber
        pool.withUnsafeBufferPointer { p in for i in p.indices where p[i].used < oldest { oldest = p[i].used; best = i; if oldest <= 0 { break } } }
        guard best >= 0 else { return nil }
        if let old = pool[best].tile { index[old] = nil }
        let h = field.sample(tile.direction, texel: HeightField.texel(level: tile.level)).metres / 1000
        pool[best] = Slot(tile: tile, used: frameNumber, height: h, direction: tile.direction)
        index[tile] = best
        plan.made.append((tile, best, h))
        return best
    }

    func plan(_ scene: TerrainScene, pose: CameraPose, aspect: Double) -> Plan {
        var plan = Plan()
        guard let field = HeightField.of(scene.anchor.body) else { return plan }
        frameNumber += 1
        if body != scene.anchor.body {
            body = scene.anchor.body
            index = [:]; pool = [Slot](repeating: Slot(), count: TerrainRenderer.slots); frameNumber = 1
            fields = RockField()
            let data = field.landforms.map { LandformData($0, radius: field.body.radius) }
            landforms = data.isEmpty ? device.makeBuffer(length: 64) : device.makeBuffer(bytes: data, length: data.count * MemoryLayout<LandformData>.stride)
        }
        let r = field.body.radius, camera = scene.anchor.camera, q = scene.anchor.orientation.inverse, forward = q.act(pose.forward), right = q.act(pose.right), up = q.act(pose.up)
        let ty = tan(pose.fieldOfView.radians / 2), tx = ty * aspect, sx = sqrt(1 + tx * tx), sy = sqrt(1 + ty * ty)
        let low = r + field.range.lowerBound, away = camera.length, horizon = sqrt(max(away * away - low * low, 0)) + sqrt(max(pow(r + field.range.upperBound, 2) - low * low, 0))
        plan.isComplete = scene.isComplete
        let byteCap = max(1, streamingBudget.byteBudget / 380_000)
        let budgetCap = max(1, min(streamingBudget.maxPatchesPerFrame, byteCap))
        let limit = scene.isComplete ? 1150 : scene.anchor.clearance > 25 || isBusy ? 1 : min(2, budgetCap)

        func visible(_ p: Vec3, _ radius: Double) -> Bool {
            let z = p.dot(forward)
            return z > -radius && abs(p.dot(right)) - z * tx < radius * sx && abs(p.dot(up)) - z * ty < radius * sy
        }
        func visit(_ tile: CubeTile, slot: Int, parent: Int, seen: Bool) {
            let d = pool[slot].direction, size = tile.size * r, height = pool[slot].height, p = d * (r + height) - camera, radius = size * 0.75 + (tile.level < 6 ? field.range.upperBound - field.range.lowerBound : size * 0.4)
            let distance = max(p.length - size * 0.72, 0)
            if p.length - radius > horizon { return }
            let inView = seen && visible(p, radius)
            // Tiles out of view stay coarse. They only cast shadows into the picture.
            let reach = inView ? TerrainRenderer.splitDistance : 0.9
            if tile.level < field.finestLevel, distance < size * reach {
                // Nearest first, so the ground at the camera's feet never waits.
                // Slots of the last frame are tried first, which spares most of the lookups.
                let kids = pool[slot].kids
                func far(_ i: Int) -> (tile: CubeTile, away: Double, slot: Int, place: Int) {
                    let c = CubeTile(face: tile.face, level: tile.level + 1, x: 2 * tile.x + (i & 1), y: 2 * tile.y + (i >> 1)), k = Int(kids[i]), isHere = k >= 0 && pool[k].tile == c
                    return (c, ((isHere ? pool[k].direction : c.direction) * r - camera).lengthSquared, isHere ? k : -1, i)
                }
                func hold(_ c: (tile: CubeTile, away: Double, slot: Int, place: Int)) -> Int? {
                    if c.slot >= 0, pool[c.slot].tile == c.tile { pool[c.slot].used = frameNumber; return c.slot }
                    guard let s = claim(c.tile, field, into: &plan, limit: limit) else { return nil }
                    pool[slot].kids[c.place] = Int32(s)
                    return s
                }
                var a = far(0), b = far(1), c = far(2), e = far(3)
                if b.away < a.away { swap(&a, &b) }; if e.away < c.away { swap(&c, &e) }
                if c.away < a.away { swap(&a, &c) }; if e.away < b.away { swap(&b, &e) }
                if c.away < b.away { swap(&b, &c) }
                if let i = hold(a), let j = hold(b), let k = hold(c), let l = hold(e) {
                    visit(a.tile, slot: i, parent: slot, seen: seen); visit(b.tile, slot: j, parent: slot, seen: seen); visit(c.tile, slot: k, parent: slot, seen: seen); visit(e.tile, slot: l, parent: slot, seen: seen)
                    return
                }
            }
            let start = 2 * size * TerrainRenderer.splitDistance, metres = d * ((r + height) * 1000)
            let wrapped = metres - (metres / 512).rounded(.down) * 512
            let draw = TileDrawData(center: SIMD4(p.float, Float(slot)), up: SIMD4(d.float, tile.level == 0 || !inView ? -1 : Float(parent)), morph: SIMD4(Float(start * 0.72), Float(start * 0.97), Float(tile.x & 1) * 0.5, Float(tile.y & 1) * 0.5),
                                    detail: SIMD4(wrapped.float, Float(size / 256)))
            if inView { plan.draws.append(draw) } else { plan.casters.append(draw) }
        }
        // Stones are looked up at the same time, since they do not depend on the tiles.
        let stones = DispatchGroup(), found = Found(), old = fields
        if scene.rocks, scene.anchor.clearance < 6 { DispatchQueue.global(qos: .userInteractive).async(group: stones) { found.rocks = old.rocks(field, anchor: scene.anchor, ship: scene.ship, forward: forward, complete: scene.isComplete) } }
        for root in CubeTile.roots {
            guard let s = claim(root, field, into: &plan, limit: 1150) else { continue }
            visit(root, slot: s, parent: -1, seen: true)
        }
        // Near tiles first, so hidden ones cost nothing.
        func near(_ a: TileDrawData, _ b: TileDrawData) -> Bool { simd_length_squared(SIMD3(a.center.x, a.center.y, a.center.z)) < simd_length_squared(SIMD3(b.center.x, b.center.y, b.center.z)) }
        plan.draws.sort(by: near)
        plan.casters = plan.casters.filter { $0.center.x * $0.center.x + $0.center.y * $0.center.y + $0.center.z * $0.center.z < 90_000 }
        stones.wait()
        plan.rocks = found.rocks
        tilesDrawn = plan.draws.count; tilesMade = plan.made.count
        return plan
    }

    // MARK: Making tiles

    func make(_ plan: Plan, scene: TerrainScene, noise: MTLTexture, earthDay: MTLTexture, relief maps: [MTLTexture], clock: PassClock?, commands: MTLCommandBuffer) {
        guard !plan.made.isEmpty, let field = HeightField.of(scene.anchor.body), let landforms, let e = PassClock.compute(clock, .tiles, commands) else { return }
        var look = scene.sphere
        look.sun.w = 0
        let relief = map(scene.anchor.body)
        // Stills make hundreds of tiles at once, so they get a buffer of their own.
        let count = plan.made.count, stride = TerrainTileData.stride, live = count <= TerrainRenderer.batch
        guard let shape = live ? shaper : device.makeBuffer(length: count * stride, options: .storageModeShared) else { e.endEncoding(); return }
        let base = live ? (frameNumber % 4) * TerrainRenderer.batch * stride : 0
        for (i, m) in plan.made.enumerated() { TerrainTileData.write(m.tile, field: field, slot: m.slot, centreHeight: m.height, to: shape.contents().advanced(by: base + i * stride)) }
        func run(_ p: MTLComputePipelineState, _ side: Int, _ n: Int) {
            e.setComputePipelineState(p)
            e.dispatchThreads(MTLSize(width: side, height: side, depth: n), threadsPerThreadgroup: MTLSize(width: min(side, 16), height: min(side, max(1, p.maxTotalThreadsPerThreadgroup / 16), 16), depth: 1))
        }
        e.setTextures([relief, heights, normals, colors, noise, earthDay], range: 0..<6)
        e.setTextures(maps, range: 8..<11)
        for start in Swift.stride(from: 0, to: count, by: TerrainRenderer.batch) {
            let n = min(TerrainRenderer.batch, count - start), at = base + start * stride
            e.setBuffer(shape, offset: at, index: 0); e.setBuffer(landforms, offset: 0, index: 1)
            run(heightPipeline, TerrainRenderer.mapSide + 2, n)
            e.setBuffer(mesh, offset: 0, index: 2)
            run(meshPipeline, TerrainRenderer.meshSide, n)
            e.setBuffer(frames, offset: 0, index: 1)
            run(normalPipeline, TerrainRenderer.mapSide, n)
            e.setBuffer(landforms, offset: 0, index: 1)
            e.setBytes(&look, length: MemoryLayout<SphereInstance>.stride, index: 2)
            run(colorPipeline, TerrainRenderer.colorSide, n)
        }
        e.endEncoding()
    }

    /// Heights of one tile in metres as the GPU works them out, row by row with a border. Used to compare with the CPU.
    func heights(of tile: CubeTile, field: HeightField, queue: MTLCommandQueue) throws -> [Float] {
        let side = TerrainRenderer.mapSide + 2, data = field.landforms.map { LandformData($0, radius: field.body.radius) }
        guard let forms = data.isEmpty ? device.makeBuffer(length: 64) : device.makeBuffer(bytes: data, length: data.count * MemoryLayout<LandformData>.stride), let out = device.makeBuffer(length: side * side * 16),
              let commands = queue.makeCommandBuffer(), let e = commands.makeComputeCommandEncoder() else { throw RendererError.render("no buffer memory") }
        let base = field.sample(tile.direction, texel: HeightField.texel(level: tile.level)).metres / 1000
        TerrainTileData.write(tile, field: field, slot: 0, centreHeight: base, to: shaper.contents())
        e.setTextures([map(field.body.id), heights], range: 0..<2); e.setBuffer(shaper, offset: 0, index: 0); e.setBuffer(forms, offset: 0, index: 1); e.setComputePipelineState(heightPipeline)
        e.dispatchThreads(MTLSize(width: side, height: side, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
        e.endEncoding()
        guard let b = commands.makeBlitCommandEncoder() else { throw RendererError.render("no encoder") }
        b.copy(from: heights, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: side, height: side, depth: 1), to: out, destinationOffset: 0, destinationBytesPerRow: side * 16, destinationBytesPerImage: side * side * 16)
        b.endEncoding(); commands.commit(); commands.waitUntilCompleted()
        let p = out.contents().assumingMemoryBound(to: SIMD4<Float>.self)
        return (0..<side * side).map { p[$0].x + Float(base * 1000) }
    }

    // MARK: Drawing

    /// Uniforms for the ground, with shadow maps that move in whole texels so their edges hold still.
    func uniforms(_ scene: TerrainScene, air: AirScene?, frame: FrameUniforms, pose: CameraPose, height: Double) -> TerrainFrameData {
        var f = TerrainFrameData()
        let q = scene.anchor.orientation, x = q.act([1, 0, 0]).float, y = q.act([0, 1, 0]).float, z = q.act([0, 0, 1]).float, look = GroundLook.of(scene.anchor.body)
        f.viewProjection = frame.viewProjection * simd_float4x4(columns: (SIMD4(x, 0), SIMD4(y, 0), SIMD4(z, 0), SIMD4(0, 0, 0, 1)))
        f.bodyX = SIMD4(x, 0); f.bodyY = SIMD4(y, 0); f.bodyZ = SIMD4(z, 0)
        let r = Catalog.body(scene.anchor.body).radius
        f.sun = SIMD4(scene.sun.float, Float(scene.sunlight)); f.camera = SIMD4((scene.anchor.camera / r).float, Float(r))
        f.fade = SIMD4(Float(scene.anchor.opacity), Float(2 * tan(pose.fieldOfView.radians / 2) / height), AtmosphereProfile.of(scene.anchor.body) == nil ? 0 : 1, 0)
        f.sunColor = SIMD4(SIMD3(repeating: 1.08), look.grain); f.sky = SIMD4(look.sky, 1)
        if let air { f.sunColor = SIMD4(air.groundSun, look.grain); f.sky = SIMD4(air.groundSky, 1); f.fade.z = 1 } else { f.fade.z = 0 }
        f.rock = SIMD4(look.rock, look.gloss); f.dust = SIMD4(look.dust, look.waves); f.place = SIMD4(0, 0, 0, frame.sun.w)
        let widths = ShadowCascades.widths(clearance: scene.anchor.clearance, radius: r), s = scene.sun.normalizedOrZero, ahead = q.inverse.act(pose.forward)
        func cascade(_ i: Int) -> simd_float4x4 { ShadowCascades.matrix(half: widths[i], camera: scene.anchor.camera, ahead: ahead, sun: s, side: TerrainRenderer.shadowSide) }
        f.shadows = (cascade(0), cascade(1), cascade(2), cascade(3)); f.reach = SIMD4(widths.map { Float($0) })
        f.fade.w = look.craters
        if scene.ship != nil {
            f.place.x = 1
            f.shipShadow = frame.shadowMatrix * frame.shipMatrix.inverse * simd_float4x4(columns: (SIMD4(x, 0), SIMD4(y, 0), SIMD4(z, 0), SIMD4(0, 0, 0, 1)))
        }
        return f
    }

    func drawShadows(_ plan: Plan, _ f: inout TerrainFrameData, draws: (MTLBuffer, Int), casters: (MTLBuffer, Int)?, rocks: (MTLBuffer, Int)?, camera: Vec3, isComplete: Bool, clock: PassClock?, commands: MTLCommandBuffer) {
        guard f.sun.w > 0, f.reach.x > 0 else { return }
        let sun = SIMD3(f.sun.x, f.sun.y, f.sun.z)
        func matrix(_ i: Int) -> simd_float4x4 { i == 0 ? f.shadows.0 : i == 1 ? f.shadows.1 : i == 2 ? f.shadows.2 : f.shadows.3 }
        for layer in 0..<ShadowCascades.count {
            // The wide maps take turns, so each is at most three frames old. Its place is kept, so its shadows hold still while the camera moves on.
            if !isComplete, !ShadowCascades.isDue(layer, frame: frameNumber), let k = keptShadows[layer], k.frame >= frameNumber - 3, k.body == body, simd_dot(k.sun, sun) > 0.999_999 {
                let moved = simd_float4x4(translation: (camera - k.camera).float)
                if layer == 1 { f.shadows.1 = k.matrix * moved } else if layer == 2 { f.shadows.2 = k.matrix * moved } else { f.shadows.3 = k.matrix * moved }
                f.reach[layer] = k.reach
                continue
            }
            keptShadows[layer] = KeptShadow(frame: frameNumber, body: body, camera: camera, sun: sun, matrix: matrix(layer), reach: f.reach[layer])
            let d = MTLRenderPassDescriptor()
            d.depthAttachment.texture = shadows; d.depthAttachment.slice = layer; d.depthAttachment.clearDepth = 1; d.depthAttachment.loadAction = .clear; d.depthAttachment.storeAction = .store
            d.renderTargetArrayLength = 1
            guard let e = PassClock.render(clock, .shadows, d, commands) else { return }
            e.setDepthStencilState(shadowDepth); e.setDepthBias(2, slopeScale: 2.5, clamp: 0.02); e.setDepthClipMode(.clamp)
            e.setVertexBytes(&f, length: MemoryLayout<TerrainFrameData>.stride, index: 1)
            var l = UInt32(layer)
            e.setVertexBytes(&l, length: 4, index: 4)
            e.setRenderPipelineState(shadowPipeline)
            e.setVertexBuffer(mesh, offset: 0, index: 3)
            for (list, count, first) in [(Optional(draws), plan.draws.count, true), (casters, plan.casters.count, false)] {
                guard let list, count > 0 else { continue }
                e.setVertexBuffer(list.0, offset: list.1, index: 2)
                // Only tiles that reach into this map are drawn, in runs of neighbours.
                let tiles = first ? plan.draws : plan.casters, wide = f.reach[layer], m = matrix(layer)
                var start = -1
                for i in 0...count {
                    var inside = false
                    if i < count { let t = tiles[i], p = m * SIMD4(t.center.x, t.center.y, t.center.z, 1); inside = max(abs(p.x), abs(p.y)) < 1 + t.detail.w * 256 * 1.1 / wide }
                    if inside { if start < 0 { start = i } } else if start >= 0 {
                        e.drawIndexedPrimitives(type: .triangle, indexCount: 32 * 32 * 6, indexType: .uint16, indexBuffer: indices, indexBufferOffset: 0, instanceCount: i - start, baseVertex: 0, baseInstance: start)
                        start = -1
                    }
                }
            }
            if layer < 2, let rocks, !plan.rocks.isEmpty {
                e.setRenderPipelineState(rockShadowPipeline)
                e.setVertexBuffer(rocks.0, offset: rocks.1, index: 2); e.setVertexBuffer(rockMesh, offset: 0, index: 3)
                // Rocks are kept nearest first, so each map draws only the ones that reach into it.
                let wide = f.reach[layer] * (layer == 0 ? 1.4 : 0.7), close = plan.rocks.partitionPoint { simd_length(SIMD3($0.position.x, $0.position.y, $0.position.z)) > wide }
                if close > 0 { e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: rockCount, instanceCount: close) }
            }
            e.endEncoding()
        }
    }

    func draw(_ plan: Plan, _ f: inout TerrainFrameData, scene: TerrainScene, draws: (MTLBuffer, Int), rocks: (MTLBuffer, Int)?, encoder e: MTLRenderCommandEncoder, samples: Int) throws {
        guard !plan.draws.isEmpty else { return }
        let p = try pipeline(samples: samples, solid: f.fade.x > 0.999)
        var body = scene.sphere
        e.setRenderPipelineState(p.ground)
        e.setVertexBytes(&f, length: MemoryLayout<TerrainFrameData>.stride, index: 1); e.setFragmentBytes(&f, length: MemoryLayout<TerrainFrameData>.stride, index: 1)
        e.setVertexBuffer(draws.0, offset: draws.1, index: 2); e.setFragmentBuffer(draws.0, offset: draws.1, index: 2)
        e.setVertexBuffer(mesh, offset: 0, index: 3); e.setFragmentBuffer(frames, offset: 0, index: 3)
        e.setFragmentBytes(&body, length: MemoryLayout<SphereInstance>.stride, index: 4)
        e.setFragmentTextures([normals, colors, shadows, pits], range: 5..<9)
        e.drawIndexedPrimitives(type: .triangle, indexCount: indexCount, indexType: .uint16, indexBuffer: indices, indexBufferOffset: 0, instanceCount: plan.draws.count)
        if let rocks, !plan.rocks.isEmpty {
            e.setRenderPipelineState(p.rocks)
            e.setVertexBuffer(rocks.0, offset: rocks.1, index: 2); e.setVertexBuffer(rockMesh, offset: 0, index: 3)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: rockCount, instanceCount: plan.rocks.count)
        }
    }
}

extension simd_double4x4 {
    var float: simd_float4x4 { simd_float4x4(columns: (SIMD4<Float>(columns.0), SIMD4<Float>(columns.1), SIMD4<Float>(columns.2), SIMD4<Float>(columns.3))) }
}

/// Colours and texture of the ground up close.
struct GroundLook {
    /// Tints of steep and of flat ground.
    var rock = SIMD3<Float>(0.88, 0.88, 0.88), dust = SIMD3<Float>(1, 1, 1)
    var sky = SIMD3<Float>(0.012, 0.013, 0.016)
    /// Strength of the fine texture, shine, and the height of waves.
    var grain: Float = 1, gloss: Float = 0, waves: Float = 1
    /// Strength of craters a few metres across. Rain, ice and lava wipe them away.
    var craters: Float = 0
    var stones = 1.0, stone = SIMD3<Float>(0.30, 0.29, 0.28)

    static func of(_ id: BodyID) -> GroundLook {
        switch id {
        case .earth: GroundLook(rock: [0.86, 0.80, 0.76], sky: [0.16, 0.24, 0.38], stones: 0.7, stone: [0.24, 0.21, 0.18])
        case .mars: GroundLook(rock: [0.62, 0.55, 0.52], dust: [1.02, 1, 0.98], sky: [0.16, 0.115, 0.08], craters: 0.75, stones: 1.3, stone: [0.20, 0.105, 0.075])
        case .venus: GroundLook(rock: [0.7, 0.66, 0.6], sky: [0.46, 0.27, 0.10], stones: 1.4, stone: [0.17, 0.12, 0.085])
        case .titan: GroundLook(rock: [0.8, 0.76, 0.7], sky: [0.20, 0.115, 0.04], waves: 0.12, stones: 1.0, stone: [0.36, 0.26, 0.16])
        case .io: GroundLook(rock: [0.62, 0.55, 0.42], gloss: 0.05, stones: 0.6, stone: [0.34, 0.28, 0.14])
        case .europa, .enceladus, .triton, .pluto, .tethys, .mimas, .dione, .rhea, .ariel, .miranda: GroundLook(rock: [0.86, 0.92, 0.99], sky: [0.016, 0.019, 0.025], grain: 0.85, gloss: 0.22, stones: 0.8, stone: SIMD3(BodyAppearance.of(id).tint * SIMD3(0.70, 0.73, 0.78)))
        case .ganymede, .callisto, .charon: GroundLook(rock: [0.9, 0.94, 1.0], gloss: 0.08, craters: 0.8, stone: SIMD3(BodyAppearance.of(id).tint * 0.55))
        default: GroundLook(craters: 1, stones: 1.1, stone: SIMD3(BodyAppearance.of(id).tint * 0.42))
        }
    }
}

/// Stones around the camera. Each patch of ground always holds the same ones.
final class RockField: @unchecked Sendable {
    private struct Stone { var place: Vec3; var size: Float; var spin: SIMD4<Float>; var tone: Float }
    /// Stones of one square of ground, the largest first, and the circle that holds them all.
    private struct Patch { var stones: [Stone]; var centre = Vec3.zero, radius = 0.0 }
    private var patches: [CubeTile: Patch] = [:]
    private static let most = 9000

    func rocks(_ field: HeightField, anchor: RenderAnchor, ship: Vec3?, forward: Vec3, complete: Bool) -> [GroundRockData] {
        let r = field.body.radius, d = anchor.camera.normalizedOrZero, look = GroundLook.of(anchor.body), clear = anchor.clearance
        var out: [GroundRockData] = [], made = 0
        let u = d.anyPerpendicular, v = d.cross(u)
        // Small stones near the camera and boulders farther out.
        for (width, reach, count, small, large) in [(0.016, 0.10, 44.0, 0.05, 0.40), (0.07, 0.40, 26.0, 0.25, 1.3), (0.35, 2.2, 26.0, 1.0, 5.0), (1.6, 8.0, 12.0, 4.0, 14.0), (5.0, 20.0, 8.0, 10.0, 34.0)] where clear < reach {
            let level = min(max(Int(log2(r * .pi / 2 / width).rounded()), 0), 24), size = r * .pi / 2 / Double(1 << level), steps = Int((reach / size).rounded(.up))
            var seen = Set<CubeTile>()
            for i in -steps...steps { for j in -steps...steps {
                let p = (d + (u * Double(i) + v * Double(j)) * (size / r)).normalizedOrZero
                guard hypot(Double(i), Double(j)) * size < reach else { continue }
                let tile = CubeTile.holding(p, level: level)
                guard seen.insert(tile).inserted else { continue }
                if patches[tile] == nil {
                    guard complete || (made < 4 && (p * r - anchor.camera).dot(forward) > -size * 1.5) else { continue }
                    made += 1
                    let s = RockField.fill(tile, field, count: Int(count * look.stones), small: small, large: large).sorted { $0.size > $1.size }, c = s.isEmpty ? .zero : s.reduce(Vec3.zero) { $0 + $1.place } / Double(s.count)
                    patches[tile] = Patch(stones: s, centre: c, radius: s.map { ($0.place - c).length }.max() ?? 0)
                }
                // Squares behind the camera, or with nothing large enough to see, are passed over whole.
                guard let patch = patches[tile], let largest = patch.stones.first else { continue }
                let middle = patch.centre - anchor.camera, nearest = max(middle.length - patch.radius, 0)
                guard nearest < reach, Double(largest.size) > nearest * 0.0014, middle.dot(forward) > -0.05 - patch.radius else { continue }
                for s in patch.stones {
                    if Double(s.size) <= nearest * 0.0014 { break }
                    let at = s.place - anchor.camera, far = at.length
                    guard out.count < RockField.most, far < reach, Double(s.size) > far * 0.0014, at.dot(forward) > -0.05 else { continue }
                    // The lift engines sweep the landing spot clean.
                    if let ship, s.size > 0.0002, (at - ship).length < 0.032 { continue }
                    let fade = Float(1 - TerrainFade.smooth(0.75, 1, far / reach))
                    out.append(GroundRockData(position: SIMD4(at.float, s.size * fade), spin: s.spin, color: SIMD4(look.stone * s.tone, s.spin.w)))
                }
            } }
        }
        if patches.count > 4000 { patches = [:] }
        // Distance in the upper half and place in the lower half, so whole numbers put the nearest first.
        var order = out.indices.map { i in UInt64(simd_length_squared(SIMD3(out[i].position.x, out[i].position.y, out[i].position.z)).bitPattern) << 32 | UInt64(i) }
        order.sort()
        return order.map { out[Int($0 & 0xFFFF_FFFF)] }
    }

    private static func fill(_ tile: CubeTile, _ field: HeightField, count: Int, small: Double, large: Double) -> [Stone] {
        var random = SeededRandom(seed: UInt64(tile.face) &* 0x9E37_79B9 &+ UInt64(tile.x) &* 0x85EB_CA6B &+ UInt64(tile.y) &* 0xC2B2_AE35 &+ UInt64(tile.level) &* 0x27D4_EB2F)
        // Stones gather in some places and leave others bare.
        let crowd = random.unit(), n = Int(Double(count) * (0.25 + 1.5 * crowd * crowd))
        return (0..<n).compactMap { _ in
            let d = tile.direction(SIMD2(random.range(-1, 1), random.range(-1, 1))), s = field.sample(d), size = small * pow(large / small, pow(random.unit(), 3.2)) / 1000
            let spin = SIMD4(Float(random.range(-1, 1)), Float(random.range(-1, 1)), Float(random.range(0.1, 1)), Float(random.range(0, 6.28))), tone = Float(random.range(0.65, 1.3))
            return s.isSea ? nil : Stone(place: d * (field.body.radius + s.metres / 1000 + size * 0.12), size: Float(size / 2), spin: spin, tone: tone)
        }
    }
}

extension simd_float4x4 {
    init(translation t: SIMD3<Float>) { self = matrix_identity_float4x4; columns.3 = SIMD4(t, 1) }
}

enum TerrainFade { static func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double { let t = min(max((x - a) / (b - a), 0), 1); return t * t * (3 - 2 * t) } }

private extension Array {
    /// Index of the first element that passes. All that pass must follow all that do not.
    func partitionPoint(_ passes: (Element) -> Bool) -> Int {
        var low = 0, high = count
        while low < high { let m = (low + high) / 2; if passes(self[m]) { high = m } else { low = m + 1 } }
        return low
    }
}
