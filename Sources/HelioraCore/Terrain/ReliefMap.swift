import CoreGraphics
import Foundation
import ImageIO

/// Finds bundled files inside the app, or in the source tree when run by SwiftPM.
public enum ResourceFolder {
    public static func find(_ path: String) -> URL? {
        var folders: [URL] = [Bundle.main.resourceURL].compactMap { $0 }
        if let p = ProcessInfo.processInfo.environment["HELIORA_RESOURCES"] { folders.append(URL(fileURLWithPath: p)) }
        for start in [URL(fileURLWithPath: FileManager.default.currentDirectoryPath), Bundle.main.executableURL?.deletingLastPathComponent()].compactMap({ $0 }) {
            var dir = start
            for _ in 0..<8 { folders.append(dir.appendingPathComponent("Resources")); dir.deleteLastPathComponent() }
        }
        return folders.map { $0.appendingPathComponent(path) }.first { FileManager.default.fileExists(atPath: $0.path) }
    }
}

/// Measured elevation of a whole body on a latitude and longitude grid: metres, row 0 at the north pole, column 0 at 180 W.
public final class ReliefMap: Sendable {
    public let width, height: Int
    /// Metres plus 32768, as stored.
    public let samples: [UInt16]

    init(width: Int, height: Int, samples: [UInt16]) { self.width = width; self.height = height; self.samples = samples }

    public static let earth = load("earth"), mars = load("mars"), moon = load("moon")
    public static func of(_ id: BodyID) -> ReliefMap? { switch id { case .earth: earth; case .mars: mars; case .moon: moon; default: nil } }

    private static func load(_ name: String) -> ReliefMap? {
        guard let url = ResourceFolder.find("Relief/\(name).png"), let source = CGImageSourceCreateWithURL(url as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.bitsPerComponent == 16, image.bitsPerPixel == 16, let data = image.dataProvider?.data as Data? else { return nil }
        let w = image.width, h = image.height, row = image.bytesPerRow
        // Little-endian images say so. PNG itself is big-endian.
        let little = image.byteOrderInfo == .order16Little
        var out = [UInt16](repeating: 0, count: w * h)
        data.withUnsafeBytes { raw in
            for y in 0..<h { for x in 0..<w {
                let a = UInt16(raw[y * row + x * 2]), b = UInt16(raw[y * row + x * 2 + 1])
                out[y * w + x] = little ? b << 8 | a : a << 8 | b
            } }
        }
        return ReliefMap(width: w, height: h, samples: out)
    }

    private func value(_ x: Int, _ y: Int) -> Double {
        // Past a pole the grid goes on along the opposite meridian.
        var x = x, y = y
        if y < 0 { y = -1 - y; x += width / 2 } else if y >= height { y = 2 * height - 1 - y; x += width / 2 }
        x = ((x % width) + width) % width
        return Double(samples[y * width + x]) - 32768
    }

    /// Smooth height in metres and its slope in metres per grid step, from a cubic B-spline. x and y count grid cells.
    func sample(_ x: Double, _ y: Double) -> (height: Double, slope: SIMD2<Double>) {
        let px = x - 0.5, py = y - 0.5, ix = px.rounded(.down), iy = py.rounded(.down), fx = px - ix, fy = py - iy
        func weights(_ f: Double) -> (SIMD4<Double>, SIMD4<Double>) {
            let g = 1 - f, f2 = f * f, f3 = f2 * f
            return (SIMD4(g * g * g, 3 * f3 - 6 * f2 + 4, -3 * f3 + 3 * f2 + 3 * f + 1, f3) / 6, SIMD4(-g * g, 3 * f2 - 4 * f, -3 * f2 + 2 * f + 1, f2) / 2)
        }
        let (wx, dx) = weights(fx), (wy, dy) = weights(fy)
        var h = 0.0, sx = 0.0, sy = 0.0
        for j in 0..<4 {
            var r = SIMD4<Double>.zero
            for i in 0..<4 { r[i] = value(Int(ix) + i - 1, Int(iy) + j - 1) }
            h += wy[j] * (r * wx).sum(); sx += wy[j] * (r * dx).sum(); sy += dy[j] * (r * wx).sum()
        }
        return (h, SIMD2(sx, sy))
    }
}
