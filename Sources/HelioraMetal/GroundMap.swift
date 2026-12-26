import CoreGraphics
import Foundation
import HelioraCore
import ImageIO
import simd

/// Flat maps of whole worlds for the ground track, with longitude from 0 to 360 degrees left to right and north at the top.
public enum GroundMap {
    public static let width = 1080, height = 540

    public static func image(of id: BodyID) -> CGImage? {
        if id == .earth, let earth = photo() { return earth }
        let body = Catalog.body(id), tint = simd_clamp(BodyAppearance.of(id).tint, .zero, SIMD3(repeating: 1)), field = HeightField.of(id)
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        // Heights over a coarse grid, then light from the north-west so that craters and mountains stand out.
        var heights = [Double](repeating: 0, count: width * height)
        if let field {
            heights.withUnsafeMutableBufferPointer { out in
                nonisolated(unsafe) let out = out
                DispatchQueue.concurrentPerform(iterations: height) { j in
                    let lat = 90 - (Double(j) + 0.5) / Double(height) * 180
                    for i in 0..<width { out[j * width + i] = field.height(Landmark.direction(latitude: lat, longitude: (Double(i) + 0.5) / Double(width) * 360)) }
                }
            }
        }
        let low = heights.min() ?? 0, span = max((heights.max() ?? 1) - low, 1e-6), steep = 260.0 / (body.radius * 2 * .pi / Double(width)) * min(1, 6 / span)
        for j in 0..<height {
            let lat = Double(j) / Double(height)
            for i in 0..<width {
                let k = j * width + i, h = heights[k], left = heights[j * width + (i + width - 1) % width], up = heights[max(0, j - 1) * width + i]
                var shade = field == nil ? 0.62 + 0.10 * sin(lat * 46) + 0.06 * sin(lat * 121 + 1) : (0.42 + 0.30 * (h - low) / span + ((h - left) + (h - up)) * steep * 0.05).clamped(0.10, 1)
                shade *= 0.86
                let c = Vec3(tint) * shade
                bytes[k * 4] = UInt8((c.x * 255).clamped(0, 255)); bytes[k * 4 + 1] = UInt8((c.y * 255).clamped(0, 255)); bytes[k * 4 + 2] = UInt8((c.z * 255).clamped(0, 255))
            }
        }
        return picture(bytes, width: width, height: height)
    }

    /// The Earth's map starts at 180 degrees west, so its halves change places.
    private static func photo() -> CGImage? {
        guard let u = try? Resources.url("Earth/earth_day.jpg"), let s = CGImageSourceCreateWithURL(u as CFURL, nil),
              let full = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 1440] as CFDictionary),
              let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.interpolationQuality = .high
        for x in [-width / 2, width / 2] { c.draw(full, in: CGRect(x: x, y: 0, width: width, height: height)) }
        return c.makeImage()
    }

    public static func picture(_ rgba: [UInt8], width: Int, height: Int) -> CGImage? {
        guard let p = CGDataProvider(data: Data(rgba) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue), provider: p, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
