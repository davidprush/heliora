import Foundation

/// Sol, eight planets, Pluto, 21 major moons, Ceres, Vesta and three periodic comets.
///
/// Planet elements are Table 2a and 2b of Standish and Williams, "Approximate Positions of the Planets" (JPL), which is
/// fitted for 3000 BC to 3000 AD and therefore covers 2549. Moon orbits use mean sizes, shapes and periods. A moon's place
/// along its orbit in 2549 is illustrative, because small period errors add up over five centuries. Ceres, Vesta and the comets keep today's published orbits unchanged. Planets, and for
/// comets their own jets, would shift those orbits by 2549, so their places are illustrative too.
public enum Catalog {
    public static let bodies: [Body] = [
        Body(id: .sol, parent: nil, radius: 695_700, mu: Astro.sunMu, poleRA: 286.13, poleDec: 63.87, meridian: 84.176, spin: 14.1844, orbit: .fixed,
             atmosphere: "H / He photosphere and corona", temperature: 5772, ring: nil, note: "G2V star. 99.86% of the mass of the Solar System."),
        planet(.mercury, 2439.7, 22_031.87, (281.01, 61.41), (329.5469, 6.138_502_5),
               PlanetaryElements(a: 0.38709843, aDot: 0, e: 0.20563661, eDot: 0.00002123, i: 7.00559432, iDot: -0.00590158, L: 252.25166724, LDot: 149472.67486623, peri: 77.45771895, periDot: 0.15940013, node: 48.33961819, nodeDot: -0.12214182),
               "Na / O / K exosphere", 440, "Smallest planet. A day from sunrise to sunrise lasts two of its years."),
        planet(.venus, 6051.8, 324_858.59, (92.76, -67.16), (199.8, 1.481_368_8),
               PlanetaryElements(a: 0.72332102, aDot: -0.00000026, e: 0.00676399, eDot: -0.00005107, i: 3.39777545, iDot: 0.00043494, L: 181.97970850, LDot: 58517.81560260, peri: 131.76755713, periDot: 0.05679648, node: 76.67261496, nodeDot: -0.27274174),
               "CO₂ 92 bar, sulphuric acid haze", 737, "Runaway greenhouse. The surface is hidden under golden cloud."),
        planet(.earth, 6371.0, 398_600.44, (0, 90), (190.147, 360.985_623_5),
               PlanetaryElements(a: 1.00000018, aDot: -0.00000003, e: 0.01673163, eDot: -0.00003661, i: -0.00054346, iDot: -0.01337178, L: 100.46691572, LDot: 35999.37306329, peri: 102.93005885, periDot: 0.31795260, node: -5.11260389, nodeDot: -0.24123856),
               "N₂ / O₂ 1.01 bar", 288, "Home port of ISV Meridian."),
        planet(.mars, 3389.5, 42_828.37, (317.68, 52.89), (176.63, 350.891_982_26),
               PlanetaryElements(a: 1.52371243, aDot: 0.00000097, e: 0.09336511, eDot: 0.00009149, i: 1.85181869, iDot: -0.00724757, L: -4.56813164, LDot: 19140.29934243, peri: -23.91744784, periDot: 0.45223625, node: 49.71320984, nodeDot: -0.26852431),
               "CO₂ 0.006 bar, dust", 210, "Dusty and cold, with the largest volcano known."),
        planet(.jupiter, 69_911, 126_686_534, (268.057, 64.495), (284.95, 870.536),
               PlanetaryElements(a: 5.20248019, aDot: -0.00002864, e: 0.04853590, eDot: 0.00018026, i: 1.29861416, iDot: -0.00322699, L: 34.33479152, LDot: 3034.90371757, peri: 14.27495244, periDot: 0.18199196, node: 100.29282654, nodeDot: 0.13024619, b: -0.00012452, c: 0.06064060, s: -0.35635438, f: 38.35125),
               "H₂ / He, ammonia cloud", 165, "Largest planet. The best place for a gravity assist.", ring: RingSystem(inner: 92_000 / 69_911, outer: 226_000 / 69_911, opacity: 0.3, kind: .dust)),
        planet(.saturn, 58_232, 37_931_187, (40.589, 83.537), (38.90, 810.793_902_4),
               PlanetaryElements(a: 9.54149883, aDot: -0.00003065, e: 0.05550825, eDot: -0.00032044, i: 2.49424102, iDot: 0.00451969, L: 50.07571329, LDot: 1222.11494724, peri: 92.86136063, periDot: 0.54179478, node: 113.63998702, nodeDot: -0.25015002, b: 0.00025899, c: -0.13434469, s: 0.87320147, f: 38.35125),
               "H₂ / He, ammonia haze", 134, "Bright rings of water ice, 280,000 km across and tens of metres thick.", ring: RingSystem(inner: 66_900 / 58_232, outer: 140_430 / 58_232, opacity: 1)),
        planet(.uranus, 25_362, 5_793_939, (77.311, 15.175), (156.2, 501.160_092_8),
               PlanetaryElements(a: 19.18797948, aDot: -0.00020455, e: 0.04685740, eDot: -0.00001550, i: 0.77298127, iDot: -0.00180155, L: 314.20276625, LDot: 428.49512595, peri: 172.43404441, periDot: 0.09266985, node: 73.96250215, nodeDot: 0.05739699, b: 0.00058331, c: -0.97731848, s: 0.17689245, f: 7.67025),
               "H₂ / He / CH₄", 76, "Rolls around the Sun on its side.", ring: RingSystem(inner: 1.60, outer: 2.04, opacity: 0.50, kind: .threads)),
        planet(.neptune, 24_622, 6_836_529, (299.36, 43.46), (253.18, 536.312_849_2),
               PlanetaryElements(a: 30.06952752, aDot: 0.00006447, e: 0.00895439, eDot: 0.00000818, i: 1.77005520, iDot: 0.00022400, L: 304.22289287, LDot: 218.46515314, peri: 46.68158724, periDot: 0.01009938, node: 131.78635853, nodeDot: -0.00606302, b: -0.00041348, c: 0.68346318, s: -0.10162547, f: 7.67025),
               "H₂ / He / CH₄, fast winds", 72, "Winds above 2,000 km/h, the fastest of any planet.", ring: RingSystem(inner: 1.69, outer: 2.56, opacity: 0.28, kind: .threads)),
        planet(.pluto, 1188.3, 869.6, (132.993, -6.163), (302.695, 56.362_522_5),
               PlanetaryElements(a: 39.48686035, aDot: 0.00449751, e: 0.24885238, eDot: 0.00006016, i: 17.14104260, iDot: 0.00000501, L: 238.96535011, LDot: 145.18042903, peri: 224.09702598, periDot: -0.00968827, node: 110.30167986, nodeDot: -0.00809981, b: -0.01262724),
               "N₂ / CH₄ / CO, thin blue haze", 44, "Dwarf planet of the Kuiper belt with a nitrogen-ice plain."),

        moon(.moon, .earth, 1737.4, 4902.80, MoonElements(a: 384_400, e: 0.0549, inclination: 5.145, node: 125.08, periapsis: 318.15, meanAnomaly: 135.27, period: 27.321_661, eclipticFrame: true), "None", 250, "Tidally locked. First waypoint out of Earth orbit."),
        moon(.phobos, .mars, 11.27, 7.087e-4, MoonElements(a: 9376, e: 0.0151, inclination: 1.08, node: 208, periapsis: 150, meanAnomaly: 92, period: 0.318_910), "None", 233, "Slowly spiralling in towards Mars."),
        moon(.deimos, .mars, 6.2, 9.62e-5, MoonElements(a: 23_463, e: 0.0003, inclination: 1.79, node: 25, periapsis: 261, meanAnomaly: 297, period: 1.262_441), "None", 233, "Small, dusty outer moon."),
        moon(.io, .jupiter, 1821.6, 5959.92, MoonElements(a: 421_800, e: 0.0041, inclination: 0.05, node: 44, periapsis: 84, meanAnomaly: 342, period: 1.769_138), "Trace SO₂", 110, "Most volcanically active body known."),
        moon(.europa, .jupiter, 1560.8, 3202.74, MoonElements(a: 671_100, e: 0.0094, inclination: 0.47, node: 219, periapsis: 89, meanAnomaly: 171, period: 3.551_181), "Trace O₂", 102, "Salt-water ocean under a cracked ice shell."),
        moon(.ganymede, .jupiter, 2634.1, 9887.83, MoonElements(a: 1_070_400, e: 0.0013, inclination: 0.20, node: 64, periapsis: 192, meanAnomaly: 317, period: 7.154_553), "Trace O₂", 110, "Largest moon, with its own magnetic field."),
        moon(.callisto, .jupiter, 2410.3, 7179.28, MoonElements(a: 1_882_700, e: 0.0074, inclination: 0.19, node: 299, periapsis: 53, meanAnomaly: 181, period: 16.689_017), "Trace CO₂", 134, "Ancient, heavily cratered ice and rock."),
        moon(.mimas, .saturn, 198.2, 2.503, MoonElements(a: 185_539, e: 0.0196, inclination: 1.57, node: 173, periapsis: 333, meanAnomaly: 15, period: 0.942_422), "None", 64, "Carries the great crater Herschel."),
        moon(.enceladus, .saturn, 252.1, 7.210, MoonElements(a: 238_042, e: 0.0047, inclination: 0.01, node: 343, periapsis: 120, meanAnomaly: 86, period: 1.370_218), "Water vapour plumes", 75, "Geysers feed Saturn's E ring."),
        moon(.tethys, .saturn, 531.1, 41.21, MoonElements(a: 294_672, e: 0.0001, inclination: 1.09, node: 260, periapsis: 45, meanAnomaly: 247, period: 1.887_802), "None", 86, "Almost pure water ice."),
        moon(.dione, .saturn, 561.4, 73.116, MoonElements(a: 377_415, e: 0.0022, inclination: 0.03, node: 169, periapsis: 285, meanAnomaly: 65, period: 2.736_916), "None", 87, "Bright ice cliffs on the trailing side."),
        moon(.rhea, .saturn, 763.5, 153.94, MoonElements(a: 527_068, e: 0.0010, inclination: 0.35, node: 311, periapsis: 242, meanAnomaly: 311, period: 4.517_503), "Trace O₂ / CO₂", 76, "Second largest moon of Saturn."),
        moon(.titan, .saturn, 2574.7, 8978.14, MoonElements(a: 1_221_865, e: 0.0288, inclination: 0.35, node: 28, periapsis: 180, meanAnomaly: 163, period: 15.945_448), "N₂ / CH₄ 1.45 bar, tholin haze", 94, "Methane rain, rivers and seas under orange haze."),
        moon(.iapetus, .saturn, 734.5, 120.51, MoonElements(a: 3_560_854, e: 0.0283, inclination: 17.28, node: 139, periapsis: 271, meanAnomaly: 201, period: 79.331_002, eclipticFrame: true), "None", 110, "One dark half and one bright half."),
        moon(.miranda, .uranus, 235.8, 4.4, MoonElements(a: 129_858, e: 0.0013, inclination: 4.34, node: 326, periapsis: 68, meanAnomaly: 311, period: 1.413_479), "None", 60, "Cliffs up to 20 km high."),
        moon(.ariel, .uranus, 578.9, 86.4, MoonElements(a: 190_930, e: 0.0012, inclination: 0.04, node: 22, periapsis: 115, meanAnomaly: 39, period: 2.520_379), "None", 60, "Brightest moon of Uranus."),
        moon(.umbriel, .uranus, 584.7, 81.5, MoonElements(a: 265_980, e: 0.0039, inclination: 0.13, node: 33, periapsis: 84, meanAnomaly: 12, period: 4.144_176), "None", 75, "Darkest moon of Uranus."),
        moon(.titania, .uranus, 788.9, 228.2, MoonElements(a: 436_300, e: 0.0011, inclination: 0.08, node: 99, periapsis: 284, meanAnomaly: 24, period: 8.705_869), "None", 70, "Largest moon of Uranus."),
        moon(.oberon, .uranus, 761.4, 192.4, MoonElements(a: 583_519, e: 0.0014, inclination: 0.07, node: 279, periapsis: 104, meanAnomaly: 283, period: 13.463_237), "None", 75, "Outermost major moon of Uranus."),
        moon(.triton, .neptune, 1353.4, 1428.5, MoonElements(a: 354_759, e: 0.0000, inclination: 156.87, node: 177, periapsis: 66, meanAnomaly: 352, period: 5.876_854), "Trace N₂", 38, "Orbits backwards. Nitrogen geysers."),
        moon(.charon, .pluto, 606.0, 105.88, MoonElements(a: 19_591, e: 0.0002, inclination: 0.08, node: 26, periapsis: 146, meanAnomaly: 131, period: 6.387_221), "None", 53, "Half the width of Pluto. They circle each other."),

        small(.ceres, 469.7, 62.63, (291.42, 66.76), (170.65, 952.1532), SmallBodyElements(a: 2.7671, e: 0.0789, inclination: 10.587, node: 80.255, periapsis: 73.43, meanAnomaly: 60.08, epoch: 2_460_200.5),
              "Trace H₂O", 168, "Largest body in the main belt. Bright salts mark the floor of Occator crater."),
        small(.vesta, 262.7, 17.288, (309.031, 42.235), (285.39, 1617.333), SmallBodyElements(a: 2.3615, e: 0.0894, inclination: 7.142, node: 103.71, periapsis: 151.66, meanAnomaly: 169.4, epoch: 2_460_200.5),
              "None", 170, "Survivor of the first planets, with an iron core and a giant southern impact basin."),
        // Comets: the epoch is a perihelion, so the mean anomaly there is zero.
        small(.halley, 5.5, 1.47e-5, (8, -61), (0, 163.6), SmallBodyElements(a: 17.834, e: 0.96714, inclination: 162.26, node: 58.42, periapsis: 111.33, meanAnomaly: 0, epoch: 2_500_572.5),
              "Coma near the Sun", 90, "Returns about every 75 years, moving against the planets."),
        small(.encke, 2.4, 1.9e-6, (205, 3), (0, 784.7), SmallBodyElements(a: 2.2178, e: 0.8483, inclination: 11.78, node: 334.57, periapsis: 186.54, meanAnomaly: 0, epoch: 2_460_240.0),
              "Coma near the Sun", 160, "Shortest period of any bright comet, 3.3 years."),
        small(.churyumov, 1.72, 6.66e-7, (69.3, 64.1), (114.69, 696.5), SmallBodyElements(a: 3.4628, e: 0.64102, inclination: 7.0402, node: 50.147, periapsis: 12.78, meanAnomaly: 0, epoch: 2_457_247.59),
              "Coma near the Sun", 180, "Two lobes of dust and ice. Rosetta flew beside it from 2014 to 2016.")
    ]

    private static let index: [Int] = BodyID.allCases.map { id in bodies.firstIndex { $0.id == id }! }
    public static func body(_ id: BodyID) -> Body { bodies[index[id.ordinal]] }
    public static func position(of id: BodyID) -> Int { index[id.ordinal] }
    /// The figures that gravity needs, and the place of each parent or -1, in the order of `bodies`. Whole bodies are slow to copy in tight loops.
    static let pulls: [(mu: Double, radius: Double)] = bodies.map { ($0.mu, $0.radius) }
    static let hosts: [Int] = bodies.map { $0.parent.map { position(of: $0) } ?? -1 }
    public static func moons(of id: BodyID) -> [Body] { id == .sol ? [] : bodies.filter { $0.parent == id } }

    /// A body's own planetary system: its planet, that planet's moons, and itself. Bodies that circle the Sun alone have no one else.
    public static func family(of id: BodyID) -> [Body] { families[id]! }
    private static let families: [BodyID: [Body]] = Dictionary(uniqueKeysWithValues: bodies.map { b in
        let host = b.kind == .moon ? b.parent! : b.id
        return (b.id, host == .sol ? [body(.sol)] : [body(host)] + moons(of: host))
    })

    private static func planet(_ id: BodyID, _ radius: Double, _ mu: Double, _ pole: (Double, Double), _ spin: (Double, Double), _ elements: PlanetaryElements,
                               _ atmosphere: String, _ temperature: Double, _ note: String, ring: RingSystem? = nil) -> Body {
        Body(id: id, parent: .sol, radius: radius, mu: mu, poleRA: pole.0, poleDec: pole.1, meridian: spin.0, spin: spin.1, orbit: .planet(elements),
             atmosphere: atmosphere, temperature: temperature, ring: ring, note: note)
    }

    private static func small(_ id: BodyID, _ radius: Double, _ mu: Double, _ pole: (Double, Double), _ spin: (Double, Double), _ elements: SmallBodyElements,
                              _ atmosphere: String, _ temperature: Double, _ note: String) -> Body {
        Body(id: id, parent: .sol, radius: radius, mu: mu, poleRA: pole.0, poleDec: pole.1, meridian: spin.0, spin: spin.1, orbit: .small(elements),
             atmosphere: atmosphere, temperature: temperature, ring: nil, note: note)
    }

    /// Major moons keep one face towards their planet, so their spin equals their orbital rate.
    private static func moon(_ id: BodyID, _ parent: BodyID, _ radius: Double, _ mu: Double, _ e: MoonElements, _ atmosphere: String, _ temperature: Double, _ note: String) -> Body {
        let poles: [BodyID: (Double, Double)] = [.earth: (270, 66.54), .mars: (317.68, 52.89), .jupiter: (268.057, 64.495), .saturn: (40.589, 83.537), .uranus: (77.311, 15.175), .neptune: (299.36, 43.46), .pluto: (132.993, -6.163)]
        let pole = poles[parent]!, sense: Double = e.inclination > 90 ? -1 : 1
        // These two orbits are measured from another node than the planet's equator, so the near side is set by hand.
        let trim: Double = id == .iapetus ? -126.5 : id == .triton ? -116 : 0
        return Body(id: id, parent: parent, radius: radius, mu: mu, poleRA: pole.0, poleDec: pole.1, meridian: (e.node + e.periapsis + e.meanAnomaly) + 180 + trim, spin: sense * 360 / e.period,
                    orbit: .moon(e), atmosphere: atmosphere, temperature: temperature, ring: nil, note: note)
    }
}
