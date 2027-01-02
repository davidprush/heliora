import CoreGraphics
import Foundation
import HelioraCore
import ImageIO
import Metal
import simd

public enum RendererError: Error, CustomStringConvertible {
    case noDevice, missingResource(String), shader(String), texture(String), render(String)
    public var description: String {
        switch self {
        case .noDevice: "This Mac has no Metal device."
        case .missingResource(let n): "The app is missing \(n)."
        case .shader(let m): "The shaders did not compile: \(m)"
        case .texture(let n): "Could not read \(n)."
        case .render(let m): "Rendering failed: \(m)"
        }
    }
}

/// Finds bundled files inside the app, or in the source tree when run by SwiftPM.
public enum Resources {
    public static func url(_ path: String) throws -> URL {
        var folders: [URL] = [Bundle.main.resourceURL].compactMap { $0 }
        if let p = ProcessInfo.processInfo.environment["HELIORA_RESOURCES"] { folders.append(URL(fileURLWithPath: p)) }
        for start in [URL(fileURLWithPath: FileManager.default.currentDirectoryPath), Bundle.main.executableURL?.deletingLastPathComponent()].compactMap({ $0 }) {
            var dir = start
            for _ in 0..<8 { folders.append(dir.appendingPathComponent("Resources")); dir.deleteLastPathComponent() }
        }
        for f in folders {
            let u = f.appendingPathComponent(path)
            if FileManager.default.fileExists(atPath: u.path) { return u }
        }
        throw RendererError.missingResource(path)
    }

    /// The shader files form one library. Later files use what earlier ones define.
    public static let shaderFiles = ["TerrainField", "Materials", "Heliora", "Ship", "Exhaust", "Atmosphere", "Rings", "Grains", "Terrain", "Stations", "Cockpit", "Sky", "Finish"]

    /// The compiled library from the app, or one compiled now from the bundled source.
    public static func library(device: MTLDevice) throws -> MTLLibrary {
        if let u = try? url("Heliora.metallib"), let library = try? device.makeLibrary(URL: u) { return library }
        return try compile(device: device)
    }
    public static func compile(device: MTLDevice) throws -> MTLLibrary {
        let source = try shaderFiles.map { try String(contentsOf: url("Shaders/\($0).metal"), encoding: .utf8) }.joined(separator: "\n"), options = MTLCompileOptions()
        options.languageVersion = .version3_2
        do { return try device.makeLibrary(source: source, options: options) } catch { throw RendererError.shader(error.localizedDescription) }
    }
}

enum Textures {
    private static func pixels(_ path: String, components: Int) throws -> (data: [UInt8], width: Int, height: Int) {
        let url = try Resources.url(path)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw RendererError.texture(path) }
        let w = image.width, h = image.height
        var data = [UInt8](repeating: 255, count: w * h * components)
        // Drawing into the image's own colour space keeps the stored values unchanged.
        let space = components == 1 ? (image.colorSpace?.model == .monochrome ? image.colorSpace! : CGColorSpaceCreateDeviceGray()) : (image.colorSpace ?? CGColorSpaceCreateDeviceRGB())
        let info = components == 1 ? CGImageAlphaInfo.none.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue
        let drawn = data.withUnsafeMutableBytes { raw -> Bool in
            guard let c = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * components, space: space, bitmapInfo: info) else { return false }
            c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { throw RendererError.texture(path) }
        return (data, w, h)
    }

    /// Joins one or two grey maps into a texture, or loads one colour map.
    static func map(_ paths: [String], format: MTLPixelFormat, device: MTLDevice, queue: MTLCommandQueue) throws -> MTLTexture {
        let colour = format == .rgba8Unorm_srgb, parts = try paths.map { try pixels($0, components: colour ? 4 : 1) }
        let w = parts[0].width, h = parts[0].height, bytes = colour ? 4 : parts.count
        guard parts.allSatisfy({ $0.width == w && $0.height == h }) else { throw RendererError.texture(paths.joined(separator: ", ")) }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: true)
        d.usage = .shaderRead
        d.storageMode = .shared
        guard let t = device.makeTexture(descriptor: d) else { throw RendererError.texture(paths[0]) }
        var data = parts[0].data
        if parts.count == 2 {
            let a = parts[0].data, b = parts[1].data
            data = [UInt8](unsafeUninitializedCapacity: w * h * 2) { out, count in
                for i in 0..<(w * h) { out[i * 2] = a[i]; out[i * 2 + 1] = b[i] }
                count = w * h * 2
            }
        }
        t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: data, bytesPerRow: w * bytes)
        guard let c = queue.makeCommandBuffer(), let blit = c.makeBlitCommandEncoder() else { throw RendererError.texture(paths[0]) }
        blit.generateMipmaps(for: t)
        blit.endEncoding()
        c.commit()
        return t
    }

    /// Heights of a measured world in km.
    static func relief(_ id: BodyID, device: MTLDevice, queue: MTLCommandQueue) throws -> MTLTexture {
        guard let m = ReliefMap.of(id) else { throw RendererError.missingResource("Relief/\(id.rawValue).png") }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r16Float, width: m.width, height: m.height, mipmapped: true)
        d.usage = .shaderRead; d.storageMode = .shared
        guard let t = device.makeTexture(descriptor: d) else { throw RendererError.texture("relief") }
        let data = m.samples.map { Float16((Float($0) - 32768) / 1000) }
        t.replace(region: MTLRegionMake2D(0, 0, m.width, m.height), mipmapLevel: 0, withBytes: data, bytesPerRow: m.width * 2)
        guard let c = queue.makeCommandBuffer(), let blit = c.makeBlitCommandEncoder() else { throw RendererError.texture("relief") }
        blit.generateMipmaps(for: t)
        blit.endEncoding()
        c.commit()
        return t
    }

    /// A tiling 64³ volume of gradient noise. rgb holds the slope and a the value.
    /// The Milky Way behind the stars: 1,024 pixels for each quarter turn, more than its finest cloud needs.
    static func sky(device: MTLDevice, library: MTLLibrary, queue: MTLCommandQueue, noise: MTLTexture, registry: PipelineRegistry) throws -> MTLTexture {
        let side = 1024, d = MTLTextureDescriptor.textureCubeDescriptor(pixelFormat: .rgba16Float, size: side, mipmapped: false)
        d.usage = [.shaderRead, .shaderWrite]; d.storageMode = .private
        guard let f = library.makeFunction(name: "skyFaces"), let t = device.makeTexture(descriptor: d), let c = queue.makeCommandBuffer(), let e = c.makeComputeCommandEncoder() else { throw RendererError.texture("sky") }
        e.setComputePipelineState(try registry.makeComputePipeline(function: f)); e.setTextures([t, noise], range: 0..<2)
        var axes = [SkyFrame.galacticCentre, SkyFrame.galacticEast, SkyFrame.galacticPole].map { SIMD4($0.float, 0) }
        e.setBytes(&axes, length: 48, index: 0)
        e.dispatchThreads(MTLSize(width: side, height: side, depth: 6), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
        e.endEncoding(); c.commit()
        return t
    }
    static func noise(device: MTLDevice, queue: MTLCommandQueue) throws -> MTLTexture {
        let n = 64, cells = 8, f = Float(cells) / Float(n)
        var seed: UInt64 = 0x51_7C_C1_B7
        func random() -> Float { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Float((seed >> 33) & 0xFFFFFF) / Float(0xFFFFFF) * 2 - 1 }
        let gradients: [SIMD3<Float>] = (0..<cells * cells * cells).map { _ in
            var g = SIMD3<Float>(2, 2, 2)
            while simd_length_squared(g) > 1 || simd_length_squared(g) < 0.05 { g = SIMD3(random(), random(), random()) }
            return simd_normalize(g)
        }
        func value(_ p: SIMD3<Float>) -> Float {
            let i = floor(p), u = p - i, s = u * u * u * (u * (u * 6 - 15) + 10)
            var v: Float = 0
            for k in 0..<8 {
                let o = SIMD3<Float>(Float(k & 1), Float((k >> 1) & 1), Float(k >> 2)), c = i + o
                let x = (Int(c.x) + cells) % cells, y = (Int(c.y) + cells) % cells, z = (Int(c.z) + cells) % cells
                let w = (o.x == 1 ? s.x : 1 - s.x) * (o.y == 1 ? s.y : 1 - s.y) * (o.z == 1 ? s.z : 1 - s.z)
                v += w * simd_dot(gradients[(z * cells + y) * cells + x], u - o)
            }
            return v * 1.25
        }
        var texels = [SIMD4<Float16>](repeating: .zero, count: n * n * n)
        let e: Float = 0.02
        for z in 0..<n { for y in 0..<n { for x in 0..<n {
            let p = (SIMD3<Float>(Float(x), Float(y), Float(z)) + 0.5) * f
            let g = SIMD3(value(p + [e, 0, 0]) - value(p - [e, 0, 0]), value(p + [0, e, 0]) - value(p - [0, e, 0]), value(p + [0, 0, e]) - value(p - [0, 0, e])) / (2 * e)
            texels[(z * n + y) * n + x] = SIMD4(Float16(g.x), Float16(g.y), Float16(g.z), Float16(value(p)))
        } } }
        let d = MTLTextureDescriptor()
        d.textureType = .type3D; d.pixelFormat = .rgba16Float; d.width = n; d.height = n; d.depth = n; d.mipmapLevelCount = 6
        d.usage = .shaderRead
        d.storageMode = .shared
        guard let t = device.makeTexture(descriptor: d) else { throw RendererError.texture("noise") }
        t.replace(region: MTLRegionMake3D(0, 0, 0, n, n, n), mipmapLevel: 0, slice: 0, withBytes: texels, bytesPerRow: n * 8, bytesPerImage: n * n * 8)
        guard let c = queue.makeCommandBuffer(), let blit = c.makeBlitCommandEncoder() else { throw RendererError.texture("noise") }
        blit.generateMipmaps(for: t)
        blit.endEncoding()
        c.commit()
        return t
    }
}
