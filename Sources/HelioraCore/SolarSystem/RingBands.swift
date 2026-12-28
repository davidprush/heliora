import Foundation
import simd

/// Ring systems in kilometres from the planet's centre. Radii follow the Cassini, Voyager and Galileo missions.
public enum RingBands {
    public struct Band: Sendable { public var name: String, inner: Double, outer: Double }
    public struct Gap: Sendable { public var name: String, center: Double, width: Double, depth: Double }

    public static let saturn: [Band] = [
        Band(name: "D", inner: 66_900, outer: 74_510), Band(name: "C", inner: 74_658, outer: 92_000), Band(name: "B", inner: 92_000, outer: 117_580),
        Band(name: "Cassini Division", inner: 117_580, outer: 122_170), Band(name: "A", inner: 122_170, outer: 136_775), Band(name: "F", inner: 139_930, outer: 140_430)
    ]
    public static let saturnGaps: [Gap] = [
        Gap(name: "Colombo Gap", center: 77_870, width: 150, depth: 0.95), Gap(name: "Maxwell Gap", center: 87_500, width: 270, depth: 0.92), Gap(name: "Huygens Gap", center: 117_790, width: 380, depth: 0.96),
        Gap(name: "Encke Gap", center: 133_589, width: 325, depth: 1), Gap(name: "Keeler Gap", center: 136_505, width: 42, depth: 1)
    ]
    public static let jupiter: [Band] = [
        Band(name: "Halo", inner: 92_000, outer: 122_500), Band(name: "Main", inner: 122_500, outer: 129_000),
        Band(name: "Amalthea Gossamer", inner: 129_000, outer: 182_000), Band(name: "Thebe Gossamer", inner: 129_000, outer: 226_000)
    ]
    public static let uranus: [Band] = [
        Band(name: "6 / 5 / 4", inner: 41_837, outer: 42_571), Band(name: "Alpha / Beta", inner: 44_718, outer: 45_661),
        Band(name: "Eta / Gamma / Delta", inner: 47_176, outer: 48_300), Band(name: "Epsilon", inner: 51_149, outer: 51_250)
    ]
    public static let neptune: [Band] = [
        Band(name: "Galle", inner: 41_900, outer: 43_900), Band(name: "Le Verrier", inner: 53_200, outer: 53_313),
        Band(name: "Lassell", inner: 53_200, outer: 57_200), Band(name: "Arago", inner: 57_200, outer: 57_300),
        Band(name: "Adams", inner: 62_932, outer: 62_982)
    ]

    public static func band(_ km: Double) -> Band? { saturn.first { km >= $0.inner && km < $0.outer } }

    /// Normal optical depth of Saturn's rings at a distance, and the colour of the ice there.
    public static func saturn(at km: Double) -> (depth: Double, color: Vec3) {
        guard let band = band(km) else { return (0, Vec3(0.7, 0.65, 0.58)) }
        let x = (km - band.inner) / (band.outer - band.inner)
        // Ringlets: waves of many sizes that never repeat inside a band.
        let wide = wave(km / 1430, 3), mid = wave(km / 370, 11), fine = wave(km / 88, 23), thin = wave(km / 27, 41)
        var depth: Double, color: Vec3
        switch band.name {
        case "D":
            depth = 0.0012 + 0.004 * pow(x, 3) + 0.006 * bump(km, 67_580, 60) + 0.010 * bump(km, 71_710, 90) + 0.012 * bump(km, 73_200, 160)
            color = Vec3(0.50, 0.46, 0.42)
        case "C":
            depth = 0.055 + 0.075 * x + 0.030 * mid + 0.020 * fine
            // Plateaus stand at five to ten times the depth of the ground between them.
            for p in [75_800.0, 77_100, 79_250, 80_990, 82_050, 83_000, 84_800, 85_700, 86_450, 88_400, 89_190, 89_840, 90_460] { depth += 0.30 * plateau(km, p, 95 + 60 * wave(p / 91, 5)) }
            color = Vec3(0.56, 0.50, 0.44)
        case "B":
            // B1 is moderate, B2 is ragged, B3 is nearly opaque and B4 falls off to the Huygens Gap.
            let core = smooth(0.18, 0.42, x) * (1 - 0.35 * smooth(0.90, 1, x)), ragged = max(0, 0.5 + 0.9 * mid + 0.5 * wide)
            depth = 1.05 + 0.35 * wide + 0.30 * fine + core * (1.5 + 1.5 * ragged) + 0.25 * thin
            color = Vec3(0.96, 0.84, 0.66) * (0.92 + 0.10 * mid) + Vec3(-0.03, -0.03, -0.02) * (1 - core)
        case "Cassini Division":
            depth = 0.085 + 0.05 * mid + 0.04 * fine + 0.16 * smooth(0.60, 0.98, x)
            for p in [118_220.0, 118_600, 119_950, 120_300] { depth -= 0.075 * plateau(km, p, 110) }
            color = Vec3(0.60, 0.54, 0.47)
        case "A":
            depth = 0.72 - 0.22 * smooth(0, 0.45, x) + 0.06 * wide + 0.07 * fine + 0.05 * thin + 0.18 * exp(-x * 16)
            // Density waves raised by the small moons grow tighter outwards.
            for (p, s) in [(125_300.0, 210.0), (126_700, 190), (130_700, 260), (132_300, 300), (134_300, 260), (135_700, 220)] where km > p { depth += 0.16 * exp(-(km - p) / s) * sin((km - p) * (km - p) / 2600) }
            color = Vec3(0.84, 0.76, 0.64) * (0.96 + 0.06 * mid)
        default:
            depth = 0.22 * bump(km, 140_180, 42) + 0.05 * bump(km, 140_050, 60) + 0.04 * bump(km, 140_330, 45)
            color = Vec3(0.86, 0.82, 0.76)
        }
        for g in saturnGaps where abs(km - g.center) < g.width / 2 + 4 { depth *= 1 - g.depth * (1 - smooth(g.width / 2 - 4, g.width / 2 + 4, abs(km - g.center))) }
        // Narrow ringlets live inside two of the gaps.
        depth += 0.9 * bump(km, 87_491, 24) + 0.5 * bump(km, 117_815, 12) + 0.05 * bump(km, 133_590, 10)
        return (max(depth, 0), color)
    }

    private static func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double { let t = min(max((x - a) / (b - a), 0), 1); return t * t * (3 - 2 * t) }
    private static func bump(_ x: Double, _ c: Double, _ w: Double) -> Double { exp(-pow((x - c) / w, 2)) }
    private static func plateau(_ x: Double, _ c: Double, _ w: Double) -> Double { 1 - smooth(w * 0.8, w, abs(x - c)) }
    /// Smooth noise between -1 and 1.
    private static func wave(_ x: Double, _ seed: Int) -> Double {
        func value(_ i: Int) -> Double { var h = UInt64(bitPattern: Int64(i &* 73_856_093 ^ seed &* 19_349_663)); h ^= h >> 13; h = h &* 0x9E37_79B9_7F4A_7C15; h ^= h >> 31; return Double(h % 65_536) / 32_768 - 1 }
        let i = Int(x.rounded(.down)), f = x - x.rounded(.down), t = f * f * (3 - 2 * f)
        return value(i) * (1 - t) + value(i + 1) * t
    }
}
