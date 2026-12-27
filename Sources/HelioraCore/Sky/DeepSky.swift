import Foundation
import simd

/// A galaxy, nebula or star cluster far beyond the Solar System. The place is that of J2000, and the size is the real one in the sky.
public struct DeepSkyObject: Identifiable, Hashable, Sendable {
    /// How it is drawn.
    public enum Shape: Int, Sendable { case spiral = 0, edge, elliptical, cloud, globular, open, nebula, planetary, remnant, orion, pleiades }
    /// Numbers for the drawing: strength of spiral arms, weight of the core, dust lanes, share of blue stars, roundness of the disc on the sky, empty middle, and a variant.
    public struct Look: Hashable, Sendable {
        public var arms = 0.0, core = 0.0, lane = 0.0, cool = 0.0, round = 0.0, hole = 0.0, extra = 0.0
        public init(arms: Double = 0, core: Double = 0, lane: Double = 0, cool: Double = 0, round: Double = 0, hole: Double = 0, extra: Double = 0) { self.arms = arms; self.core = core; self.lane = lane; self.cool = cool; self.round = round; self.hole = hole; self.extra = extra }
    }
    public var id: String, title: String, type: String
    /// Degrees.
    public var ra: Double, dec: Double
    public var constellation: String
    /// Total V magnitude.
    public var magnitude: Double
    /// Longest and shortest width in arcminutes, and the angle of the long one from north through east in degrees.
    public var major: Double, minor: Double, angle: Double
    public var lightYears: Double
    public var shape: Shape, look: Look

    public var name: String { title.isEmpty ? id : title }
    public var fullName: String { title.isEmpty ? id : "\(id) · \(title)" }
    public var direction: Vec3 { SkyFrame.direction(ra: ra, dec: dec) }
    /// The long and the short axis on the sky.
    public var axes: (long: Vec3, short: Vec3) {
        let d = direction, east = SkyFrame.celestialPole.cross(d).normalizedOrZero, north = d.cross(east), a = angle.radians
        return (north * cos(a) + east * sin(a), east * cos(a) - north * sin(a))
    }
    /// Magnitude of an average square arcminute.
    public var surfaceBrightness: Double { magnitude + 2.5 * log10(.pi / 4 * major * minor) }
    public var sizeText: String { func t(_ x: Double) -> String { x >= 120 ? String(format: "%.1f°", x / 60) : x >= 10 ? String(format: "%.0f′", x) : String(format: "%.1f′", x) }; return major == minor ? t(major) : "\(t(major)) × \(t(minor))" }
    public var distanceText: String {
        if lightYears >= 1e6 { return String(format: lightYears >= 1e7 ? "%.0f million ly" : "%.2f million ly", lightYears / 1e6) }
        let f = NumberFormatter(); f.numberStyle = .decimal; f.locale = Locale(identifier: "en_US"); return (f.string(from: NSNumber(value: Int(lightYears))) ?? "\(Int(lightYears))") + " ly"
    }

    public static func find(_ id: String) -> DeepSkyObject? { byID[id] }
    private static let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
    private static func make(_ id: String, _ title: String, _ type: String, _ ra: Double, _ dec: Double, _ constellation: String, _ v: Double, _ major: Double, _ minor: Double, _ angle: Double, _ ly: Double, _ shape: Shape, _ look: Look = Look()) -> DeepSkyObject {
        DeepSkyObject(id: id, title: title, type: type, ra: ra, dec: dec, constellation: constellation, magnitude: v, major: major, minor: minor, angle: angle, lightYears: ly, shape: shape, look: look)
    }

    /// Places come from Wikidata (CC0). Sizes, angles and distances are rounded values from the literature.
    public static let all: [DeepSkyObject] = [
        make("M31", "Andromeda Galaxy", "Spiral galaxy", 10.68471, 41.26875, "Andromeda", 3.44, 190, 60, 35, 2.5e6, .spiral, Look(arms: 0.18, core: 0.55, lane: 0.75, cool: 0.55)),
        make("M32", "", "Dwarf elliptical galaxy", 10.67427, 40.86517, "Andromeda", 8.08, 8.7, 6.5, 170, 2.49e6, .elliptical, Look(core: 0.9)),
        make("M110", "", "Dwarf elliptical galaxy", 10.09189, 41.68542, "Andromeda", 8.07, 21.9, 11, 170, 2.69e6, .elliptical, Look(core: 0.35)),
        make("M33", "Triangulum Galaxy", "Spiral galaxy", 23.46207, 30.66018, "Triangulum", 5.72, 70.8, 41.7, 23, 2.73e6, .spiral, Look(arms: 0.75, core: 0.16, lane: 0.25, cool: 0.9)),
        make("M42", "Orion Nebula", "Star-forming nebula", 83.82208, -5.39111, "Orion", 4, 85, 60, 0, 1344, .orion),
        make("M45", "Pleiades", "Open star cluster", 56.75, 24.1167, "Taurus", 1.6, 110, 110, 0, 444, .pleiades),
        make("M13", "Hercules Cluster", "Globular star cluster", 250.42347, 36.46132, "Hercules", 5.8, 20, 20, 0, 23150, .globular, Look(core: 0.5)),
        make("M51", "Whirlpool Galaxy", "Spiral galaxy with companion", 202.46957, 47.19526, "Canes Venatici", 8.36, 11.2, 6.9, 163, 23e6, .spiral, Look(arms: 1.0, core: 0.35, lane: 0.6, cool: 0.8, round: 0.80, extra: 1)),
        make("M8", "Lagoon Nebula", "Star-forming nebula", 270.9042, -24.3867, "Sagittarius", 6, 90, 40, 95, 4100, .nebula, Look(core: 0.8, lane: 0.8, hole: 0)),
        make("M1", "Crab Nebula", "Supernova remnant", 83.63308, 22.0145, "Taurus", 8.4, 7, 5, 125, 6500, .remnant),
        make("M81", "Bode's Galaxy", "Spiral galaxy", 148.88822, 69.0653, "Ursa Major", 6.94, 26.9, 14.1, 157, 12e6, .spiral, Look(arms: 0.7, core: 0.6, lane: 0.35, cool: 0.6)),
        make("M82", "Cigar Galaxy", "Starburst galaxy", 148.96846, 69.6797, "Ursa Major", 8.41, 11.2, 4.3, 65, 12e6, .edge, Look(core: 0.3, lane: 0.6, cool: 0.4, extra: 1)),
        make("M101", "Pinwheel Galaxy", "Spiral galaxy", 210.80243, 54.34875, "Ursa Major", 7.86, 28.8, 26.9, 39, 21e6, .spiral, Look(arms: 0.95, core: 0.14, lane: 0.3, cool: 0.95)),
        make("M104", "Sombrero Galaxy", "Spiral galaxy, edge on", 189.99763, -11.62305, "Virgo", 8, 8.7, 3.5, 90, 31e6, .edge, Look(core: 1.0, lane: 0.95, cool: 0.1)),
        make("M57", "Ring Nebula", "Planetary nebula", 283.39624, 33.02913, "Lyra", 8.8, 1.5, 1.1, 60, 2570, .planetary, Look(hole: 0.55, extra: 0)),
        make("M27", "Dumbbell Nebula", "Planetary nebula", 299.90151, 22.7212, "Vulpecula", 7.4, 8, 5.7, 125, 1270, .planetary, Look(hole: 0, extra: 1)),
        make("M16", "Eagle Nebula", "Nebula with star cluster", 274.7, -13.8067, "Serpens", 6, 35, 28, 30, 5700, .nebula, Look(core: 0.45, lane: 0.9, hole: 0, extra: 1)),
        make("M17", "Omega Nebula", "Star-forming nebula", 275.1958, -16.1717, "Sagittarius", 6, 20, 15, 110, 5500, .nebula, Look(core: 0.9, lane: 0.6, hole: 0, extra: 2)),
        make("M20", "Trifid Nebula", "Nebula in three colours", 270.675, -22.9717, "Sagittarius", 6.3, 28, 28, 0, 4100, .nebula, Look(core: 0.6, lane: 0.5, hole: 0, extra: 3)),
        make("M22", "Sagittarius Cluster", "Globular star cluster", 279.09975, -23.90475, "Sagittarius", 5.1, 32, 32, 0, 10600, .globular, Look(core: 0.3)),
        make("M44", "Beehive Cluster", "Open star cluster", 130.1, 19.6667, "Cancer", 3.1, 95, 95, 0, 610, .open, Look(core: 0.35, cool: 0.35)),
        make("M7", "Ptolemy Cluster", "Open star cluster", 268.4625, -34.7933, "Scorpius", 3.3, 80, 80, 0, 980, .open, Look(core: 0.5, cool: 0.7)),
        make("M6", "Butterfly Cluster", "Open star cluster", 265.0833, -32.2533, "Scorpius", 4.2, 25, 25, 0, 1590, .open, Look(core: 0.8, cool: 0.9)),
        make("M4", "", "Globular star cluster", 245.89675, -26.52575, "Scorpius", 5.6, 36, 36, 0, 6000, .globular, Look(core: 0.2)),
        make("M3", "", "Globular star cluster", 205.54842, 28.37728, "Canes Venatici", 6.2, 18, 18, 0, 33900, .globular, Look(core: 0.6)),
        make("M5", "", "Globular star cluster", 229.63842, 2.08103, "Serpens", 5.95, 23, 23, 0, 24500, .globular, Look(core: 0.6)),
        make("M11", "Wild Duck Cluster", "Open star cluster", 282.7708, -6.27, "Scutum", 5.8, 14, 14, 0, 6120, .open, Look(core: 1.6, cool: 0.6)),
        make("M87", "Virgo A", "Giant elliptical galaxy", 187.70593, 12.39112, "Virgo", 8.63, 8.3, 6.6, 155, 53.5e6, .elliptical, Look(core: 0.7, extra: 1)),
        make("M64", "Black Eye Galaxy", "Spiral galaxy", 194.18207, 21.68266, "Coma Berenices", 8.52, 10, 5.4, 115, 17e6, .spiral, Look(arms: 0.12, core: 0.7, lane: 0.3, cool: 0.25, extra: 2)),
        make("M35", "", "Open star cluster", 92.225, 24.3333, "Gemini", 5.1, 28, 28, 0, 2800, .open, Look(core: 0.7, cool: 0.8)),
        make("NGC 5139", "Omega Centauri", "Globular star cluster", 201.697, -47.47947, "Centaurus", 3.9, 36, 33, 100, 17000, .globular, Look(core: 0.12)),
        make("NGC 104", "47 Tucanae", "Globular star cluster", 6.02233, -72.08144, "Tucana", 4.09, 31, 31, 0, 14700, .globular, Look(core: 0.9)),
        make("NGC 3372", "Carina Nebula", "Star-forming nebula", 161.07917, -59.88917, "Carina", 3, 120, 120, 0, 7500, .nebula, Look(core: 0.6, lane: 0.8, hole: 0, extra: 4)),
        make("NGC 7293", "Helix Nebula", "Planetary nebula", 337.41061, -20.83715, "Aquarius", 7.3, 25, 20, 120, 655, .planetary, Look(hole: 0.62, extra: 2)),
        make("NGC 253", "Sculptor Galaxy", "Spiral galaxy", 11.88806, -25.2888, "Sculptor", 7.3, 27.5, 6.8, 52, 11.4e6, .spiral, Look(arms: 0.6, core: 0.2, lane: 0.7, cool: 0.5)),
        make("NGC 5128", "Centaurus A", "Galaxy with a dust belt", 201.36506, -43.01911, "Centaurus", 6.84, 25.7, 20, 35, 12e6, .elliptical, Look(core: 0.3, extra: 2)),
        make("NGC 869", "Double Cluster", "Twin open star clusters", 35.125, 57.133, "Perseus", 3, 60, 30, 90, 7500, .open, Look(core: 1.1, cool: 0.85, extra: 1)),
        make("NGC 2070", "Tarantula Nebula", "Star-forming nebula", 84.65, -69.08639, "Dorado", 8, 40, 25, 60, 160000, .nebula, Look(core: 1.0, lane: 0.3, hole: 0)),
        make("NGC 7000", "North America Nebula", "Emission nebula", 314.6958, 44.33, "Cygnus", 4, 120, 100, 0, 2600, .nebula, Look(core: 0.05, lane: 0.6, hole: 0, extra: 5)),
        make("NGC 4755", "Jewel Box", "Open star cluster", 193.4125, -60.3617, "Crux", 4.2, 10, 10, 0, 6400, .open, Look(core: 1.0, cool: 0.9)),
        make("NGC 2237", "Rosette Nebula", "Emission nebula around a cluster", 97.9167, 4.9633, "Monoceros", 9, 80, 60, 140, 5200, .nebula, Look(core: 0.0, lane: 0.35, hole: 0.34)),
        make("LMC", "Large Magellanic Cloud", "Satellite galaxy of the Milky Way", 80.89417, -69.75611, "Dorado", 0.4, 645, 550, 170, 163000, .cloud, Look(extra: 0)),
        make("SMC", "Small Magellanic Cloud", "Satellite galaxy of the Milky Way", 13.15833, -72.80028, "Tucana", 2.2, 320, 185, 45, 200000, .cloud, Look(extra: 1))
    ]
}
