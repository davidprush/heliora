import Foundation
import HelioraCore
import Metal
import simd

/// Works out the light in the air around the camera and marches the clouds, before the picture is drawn.
final class AirRenderer {
    private let transmittance, manyScatter, skyView, haze, noiseMaker, weatherMaker, march: MTLComputePipelineState
    let table, many, sky, volume, weather, puffs: MTLTexture
    private var pictures: [(width: Int, height: Int, color: MTLTexture, far: MTLTexture)] = []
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

    init(device: MTLDevice, library: MTLLibrary) throws {
        self.device = device
        func compute(_ n: String) throws -> MTLComputePipelineState {
            guard let f = library.makeFunction(name: n) else { throw RendererError.shader("\(n) is missing") }
            return try device.makeComputePipelineState(function: f)
        }
        transmittance = try compute("airTransmittance"); manyScatter = try compute("airManyScatter"); skyView = try compute("airSkyView"); haze = try compute("airHaze")
        noiseMaker = try compute("cloudNoise"); weatherMaker = try compute("cloudWeather"); march = try compute("cloudMarch")
        table = try AirRenderer.texture(device, .rgba16Float, 256, 64); many = try AirRenderer.texture(device, .rgba16Float, 32, 32); sky = try AirRenderer.texture(device, .rgba16Float, 256, 160)
        volume = try AirRenderer.texture(device, .rgba16Float, 32, 32, 32); weather = try AirRenderer.texture(device, .rg16Float, 512, 512); puffs = try AirRenderer.texture(device, .rgba8Unorm, 128, 128, 128)
    }

    private static func texture(_ device: MTLDevice, _ format: MTLPixelFormat, _ w: Int, _ h: Int, _ deep: Int = 1) throws -> MTLTexture {
        let d = MTLTextureDescriptor()
        d.textureType = deep > 1 ? .type3D : .type2D; d.pixelFormat = format; d.width = w; d.height = h; d.depth = deep; d.usage = [.shaderRead, .shaderWrite]; d.storageMode = .private
        guard let t = device.makeTexture(descriptor: d) else { throw RendererError.texture("sky") }
        return t
    }

    /// Bytes held by the tables and the cloud pictures.
    var bytes: Int { [table, many, sky, volume, weather, puffs].map(\.allocatedSize).reduce(0, +) + pictures.map { $0.color.allocatedSize + $0.far.allocatedSize }.reduce(0, +) }

    private func picture(_ w: Int, _ h: Int) throws -> (color: MTLTexture, far: MTLTexture) {
        if let p = pictures.first(where: { $0.width == w && $0.height == h }) { return (p.color, p.far) }
        let p = (w, h, try AirRenderer.texture(device, .rgba16Float, w, h), try AirRenderer.texture(device, .r16Float, w, h))
        if pictures.count > 1 { pictures.removeFirst() }
        pictures.append(p)
        return (p.2, p.3)
    }

    /// Fills the tables for this frame. Returns the clouds at about three eighths of the size of the picture.
    func prepare(_ a: inout AirFrameData, body: BodyID, frame: inout FrameUniforms, noise: MTLTexture, width: Int, height: Int, commands: MTLCommandBuffer) throws -> (color: MTLTexture, far: MTLTexture)? {
        let cloudy = a.deck.z > 0 || a.puff.y > 0, stale = cloudy && placeWeather(&a, body: body)
        guard let e = commands.makeComputeCommandEncoder() else { throw RendererError.render("no encoder") }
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
        run(skyView, MTLSize(width: 256, height: 160, depth: 1), [sky, table, many]); run(haze, MTLSize(width: 32, height: 32, depth: 1), [volume, table, many])
        guard a.deck.z > 0 || a.puff.y > 0 else { e.endEncoding(); return nil }
        if !hasPuffs { run(noiseMaker, MTLSize(width: 128, height: 128, depth: 128), [puffs, noise]); hasPuffs = true }
        if stale { run(weatherMaker, MTLSize(width: 512, height: 512, depth: 1), [weather, noise]) }
        let part = a.up.w > 25 ? 3 : 8.0 / 3        // clouds far below need less detail
        let p = try picture(max(8, Int(Double(width) / part)), max(8, Int(Double(height) / part)))
        run(march, MTLSize(width: p.color.width, height: p.color.height, depth: 1), [p.color, p.far, table, weather, puffs, volume, noise])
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
