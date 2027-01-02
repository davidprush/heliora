import Foundation
import HelioraCore
import Metal
import simd

/// Works out the light in the air around the camera and marches the clouds, before the picture is drawn.
final class AirRenderer {
    private let transmittance, manyScatter, skyView, haze, noiseMaker, weatherMaker, march, resolve: MTLComputePipelineState
    let table, many, sky, volume, weather, puffs: MTLTexture
    /// A cloud picture at half size with the one before it, and the quarter-size picture of new pixels.
    private struct Picture { let width, height: Int; let color, far: [MTLTexture], fresh, freshFar: MTLTexture; var turn = 0, number = 0, seen = 0; var view: CloudView? }
    private var pictures: [Picture] = [], serial = 0
    private var made: BodyID?, madeShape = SIMD4<Float>.zero, hasPuffs = false
    private let device: MTLDevice
    /// Where the weather map was last made, in body axes. It is made anew only after the camera has moved a little way.
    private struct WeatherAnchor { var body: BodyID; var up, east, side: SIMD3<Float>; var radius, width, time: Float }
    private var anchor: WeatherAnchor?
    private func placeWeather(_ a: inout AirFrameData, body: BodyID) -> Bool {
        func three(_ v: SIMD4<Float>) -> SIMD3<Float> { SIMD3(v.x, v.y, v.z) }
        func fixed(_ v: SIMD4<Float>) -> SIMD3<Float> { SIMD3(simd_dot(three(v), three(a.bodyX)), simd_dot(three(v), three(a.bodyY)), simd_dot(three(v), three(a.bodyZ))) }
        let up = fixed(a.up), east = fixed(a.east), side = fixed(a.side), R = a.shape.x
        if let w = anchor, w.body == body, w.radius == R, abs(w.width / a.puff.z - 1) < 0.12, abs(w.time - a.reach.z) < 30 {
            let x = simd_dot(up, w.east) * R, y = simd_dot(up, w.side) * R
            if simd_dot(up, w.up) > 0, x * x + y * y < 1e-4 * w.width * w.width {
                a.mapX = SIMD4(simd_dot(east, w.east), simd_dot(side, w.east), x, w.width); a.mapY = SIMD4(simd_dot(east, w.side), simd_dot(side, w.side), y, 0)
                return false
            }
        }
        anchor = WeatherAnchor(body: body, up: up, east: east, side: side, radius: R, width: a.puff.z, time: a.reach.z)
        a.mapX = SIMD4(1, 0, 0, a.puff.z); a.mapY = SIMD4(0, 1, 0, 0)
        return true
    }

    init(device: MTLDevice, library: MTLLibrary, registry: PipelineRegistry) throws {
        self.device = device
        func compute(_ n: String) throws -> MTLComputePipelineState {
            guard let f = library.makeFunction(name: n) else { throw RendererError.shader("\(n) is missing") }
            return try registry.makeComputePipeline(function: f)
        }
        transmittance = try compute("airTransmittance"); manyScatter = try compute("airManyScatter"); skyView = try compute("airSkyView"); haze = try compute("airHaze")
        noiseMaker = try compute("cloudNoise"); weatherMaker = try compute("cloudWeather"); march = try compute("cloudMarch"); resolve = try compute("cloudResolve")
        table = try AirRenderer.texture(device, .rgba16Float, 256, 64); many = try AirRenderer.texture(device, .rgba16Float, 32, 32); sky = try AirRenderer.texture(device, .rgba16Float, 192, 108)
        volume = try AirRenderer.texture(device, .rgba16Float, 32, 32, 32); weather = try AirRenderer.texture(device, .rg16Float, 512, 512); puffs = try AirRenderer.texture(device, .rgba8Unorm, 128, 128, 128)
    }

    private static func texture(_ device: MTLDevice, _ format: MTLPixelFormat, _ w: Int, _ h: Int, _ deep: Int = 1) throws -> MTLTexture {
        let d = MTLTextureDescriptor()
        d.textureType = deep > 1 ? .type3D : .type2D; d.pixelFormat = format; d.width = w; d.height = h; d.depth = deep; d.usage = [.shaderRead, .shaderWrite]; d.storageMode = .private
        guard let t = device.makeTexture(descriptor: d) else { throw RendererError.texture("sky") }
        return t
    }

    /// Bytes held by the tables and the cloud pictures.
    var bytes: Int { [table, many, sky, volume, weather, puffs].map(\.allocatedSize).reduce(0, +) + pictures.flatMap { $0.color + $0.far + [$0.fresh, $0.freshFar] }.map(\.allocatedSize).reduce(0, +) }

    private func picture(_ w: Int, _ h: Int) throws -> Int {
        if let i = pictures.firstIndex(where: { $0.width == w && $0.height == h }) { return i }
        func two(_ f: MTLPixelFormat) throws -> [MTLTexture] { try (0..<2).map { _ in try AirRenderer.texture(device, f, w, h) } }
        if pictures.count > 2 { pictures.removeFirst() }
        pictures.append(Picture(width: w, height: h, color: try two(.rgba16Float), far: try two(.r32Float), fresh: try AirRenderer.texture(device, .rgba16Float, (w + 1) / 2, (h + 1) / 2), freshFar: try AirRenderer.texture(device, .r32Float, (w + 1) / 2, (h + 1) / 2)))
        return pictures.count - 1
    }

    /// Fills the tables for this frame. Returns the clouds at half the size of the picture. Each frame works out a quarter of them and takes the rest from the last one.
    func prepare(_ a: inout AirFrameData, scene: AirScene, frame: inout FrameUniforms, noise: MTLTexture, width: Int, height: Int, settles: Bool, clock: PassClock?, commands: MTLCommandBuffer) throws -> (color: MTLTexture, far: MTLTexture)? {
        let body = scene.body, cloudy = a.deck.z > 0 || a.puff.y > 0, stale = cloudy && placeWeather(&a, body: body)
        guard let e = PassClock.compute(clock, .clouds, commands) else { throw RendererError.render("no encoder") }
        e.setBytes(&a, length: MemoryLayout<AirFrameData>.stride, index: 0); e.setBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 1)
        func run(_ p: MTLComputePipelineState, _ size: MTLSize, _ textures: [MTLTexture]) {
            e.setComputePipelineState(p); e.setTextures(textures, range: 0..<textures.count)
            e.dispatchThreads(size, threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: size.depth > 1 ? 4 : 1))
        }
        if made != body || madeShape != a.shape {
            // These two only depend on the body and the height of its ground.
            run(transmittance, MTLSize(width: 256, height: 64, depth: 1), [table]); run(manyScatter, MTLSize(width: 32, height: 32, depth: 1), [many, table])
            made = body; madeShape = a.shape
        }
        run(skyView, MTLSize(width: 192, height: 108, depth: 1), [sky, table, many]); run(haze, MTLSize(width: 32, height: 32, depth: 1), [volume, table, many])
        guard a.deck.z > 0 || a.puff.y > 0 else { e.endEncoding(); return nil }
        if !hasPuffs { run(noiseMaker, MTLSize(width: 128, height: 128, depth: 128), [puffs, noise]); hasPuffs = true }
        if stale { run(weatherMaker, MTLSize(width: 512, height: 512, depth: 1), [weather, noise]) }
        serial += 1
        let k = try picture(max(8, width / 2), max(8, height / 2)), now = CloudView(body: body, place: scene.place, turn: scene.turn, lens: frame.viewProjection)
        // The last picture counts only when it is from one of the last frames. The telescope is drawn every other frame.
        var old = settles || serial - pictures[k].seen > 3 ? nil : pictures[k].view
        for i in 0..<(settles ? CloudStepData.settled : 1) {
            let p = pictures[k]
            var step = CloudStepData(number: settles ? i : p.number, back: old.flatMap { CloudView.back(from: now, to: $0) }, width: p.width, height: p.height, settles: settles)
            e.setBytes(&step, length: MemoryLayout<CloudStepData>.stride, index: 2)
            run(march, MTLSize(width: p.fresh.width, height: p.fresh.height, depth: 1), [p.fresh, p.freshFar, table, weather, puffs, volume, noise])
            run(resolve, MTLSize(width: p.width, height: p.height, depth: 1), [p.color[1 - p.turn], p.far[1 - p.turn], p.fresh, p.freshFar, p.color[p.turn], p.far[p.turn]])
            pictures[k].turn = 1 - p.turn; pictures[k].number += 1; old = now
        }
        pictures[k].view = now; pictures[k].seen = serial
        let p = (color: pictures[k].color[pictures[k].turn], far: pictures[k].far[pictures[k].turn])
        e.endEncoding()
        return p
    }
}

/// Saturn's rings as a table from the inner to the outer edge: colour and normal optical depth.
enum RingTable {
    static let width = 8192
    static func texture(device: MTLDevice, queue: MTLCommandQueue) throws -> MTLTexture {
        let inner = RingBands.saturn.first!.inner, outer = RingBands.saturn.last!.outer
        var values: [Float16] = []
        values.reserveCapacity(width * 4)
        for i in 0..<width {
            // Several samples for each texel, so narrow ringlets keep their light.
            var depth = 0.0, color = Vec3.zero
            for k in 0..<4 { let b = RingBands.saturn(at: inner + (Double(i) + (Double(k) + 0.5) / 4) / Double(width) * (outer - inner)); depth += b.depth / 4; color += b.color / 4 }
            values += [Float16(color.x), Float16(color.y), Float16(color.z), Float16(depth)]
        }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: width, height: 1, mipmapped: true)
        d.usage = .shaderRead; d.storageMode = .shared
        guard let t = device.makeTexture(descriptor: d), let c = queue.makeCommandBuffer(), let e = c.makeBlitCommandEncoder() else { throw RendererError.texture("rings") }
        t.replace(region: MTLRegionMake2D(0, 0, width, 1), mipmapLevel: 0, withBytes: values, bytesPerRow: width * 8)
        e.generateMipmaps(for: t); e.endEncoding(); c.commit()
        return t
    }
}
