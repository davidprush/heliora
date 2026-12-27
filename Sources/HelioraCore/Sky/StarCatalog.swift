import Foundation
import simd

/// One star of the bundled catalogue, at its place of J2000.
public struct CatalogStar: Hashable, Sendable {
    /// Right ascension and declination in degrees.
    public var ra: Double, dec: Double
    /// V magnitude and B−V colour.
    public var magnitude: Double, colorIndex: Double
    /// Numbers in the Bright Star and Hipparcos catalogues. Zero means none.
    public var hr: Int, hip: Int
    public var direction: Vec3 { SkyFrame.direction(ra: ra, dec: dec) }
    /// Surface temperature in kelvin from the colour, by the formula of Ballesteros.
    public var temperature: Double { let c = colorIndex.clamped(-0.4, 4); return 4600 * (1 / (0.92 * c + 1.7) + 1 / (0.92 * c + 0.62)) }
    public var name: String? { StarNames.byHR[hr] }
}

/// The bright stars of the sky, to magnitude 7. Brightest first.
public struct StarCatalog: Sendable {
    public let stars: [CatalogStar]
    private let places: [Int: Int]

    public enum Problem: Error { case notACatalog }
    /// Reads the file that scripts/make_sky.py writes.
    public init(data: Data) throws {
        let bytes = [UInt8](data)
        func word(_ i: Int) -> UInt32 { UInt32(bytes[i]) | UInt32(bytes[i + 1]) << 8 | UInt32(bytes[i + 2]) << 16 | UInt32(bytes[i + 3]) << 24 }
        func half(_ i: Int) -> UInt16 { UInt16(bytes[i]) | UInt16(bytes[i + 1]) << 8 }
        guard bytes.count >= 16, Array(bytes[0..<4]) == Array("HSKY".utf8), word(4) == 1, bytes.count == 16 + 20 * Int(word(8)) else { throw Problem.notACatalog }
        stars = (0..<Int(word(8))).map { i in
            let k = 16 + 20 * i
            return CatalogStar(ra: Double(Int32(bitPattern: word(k))) / 1e6, dec: Double(Int32(bitPattern: word(k + 4))) / 1e6, magnitude: Double(Int16(bitPattern: half(k + 8))) / 1000, colorIndex: Double(Int16(bitPattern: half(k + 10))) / 1000, hr: Int(half(k + 12)), hip: Int(word(k + 16)))
        }
        places = Dictionary(stars.enumerated().compactMap { $1.hr > 0 ? ($1.hr, $0) : nil }, uniquingKeysWith: { a, _ in a })
    }
    public func star(hr: Int) -> CatalogStar? { places[hr].map { stars[$0] } }
    public func star(named name: String) -> CatalogStar? { StarNames.byHR.first { $0.value == name }.flatMap { star(hr: $0.key) } }
}

/// A constellation of the International Astronomical Union with a traditional stick figure.
public struct Constellation: Identifiable, Hashable, Sendable {
    public var id: String, name: String
    /// Lines from star to star, by HR number.
    public var chains: [[Int]]
    public var links: [(Int, Int)] { chains.flatMap { zip($0, $0.dropFirst()).map { ($0, $1) } } }

    /// Reads lines of the form "Ori|Orion|1713 1852 1903;…".
    public static func read(_ text: String) -> [Constellation] {
        text.split(separator: "\n").filter { !$0.hasPrefix("#") }.compactMap { line in
            let p = line.split(separator: "|")
            guard p.count == 3 else { return nil }
            return Constellation(id: String(p[0]), name: String(p[1]), chains: p[2].split(separator: ";").map { $0.split(separator: " ").compactMap { Int($0) } })
        }
    }
    /// Middle of the figure.
    public func centre(in stars: StarCatalog) -> Vec3 { Set(chains.joined()).compactMap { stars.star(hr: $0)?.direction }.reduce(.zero, +).normalizedOrZero }
}

/// Proper names approved by the International Astronomical Union, by HR number.
public enum StarNames {
    public static let byHR: [Int: String] = [
        2491: "Sirius", 2326: "Canopus", 5340: "Arcturus", 5459: "Alpha Centauri", 7001: "Vega", 1708: "Capella", 1713: "Rigel", 2943: "Procyon", 2061: "Betelgeuse", 472: "Achernar",
        5267: "Hadar", 7557: "Altair", 4730: "Acrux", 1457: "Aldebaran", 6134: "Antares", 5056: "Spica", 2990: "Pollux", 8728: "Fomalhaut", 7924: "Deneb", 4853: "Mimosa",
        3982: "Regulus", 2618: "Adhara", 2891: "Castor", 6527: "Shaula", 4763: "Gacrux", 1790: "Bellatrix", 1791: "Elnath", 3685: "Miaplacidus", 1903: "Alnilam", 1948: "Alnitak",
        8425: "Alnair", 4905: "Alioth", 4301: "Dubhe", 1017: "Mirfak", 2693: "Wezen", 6879: "Kaus Australis", 5191: "Alkaid", 6553: "Sargas", 3307: "Avior", 2088: "Menkalinan",
        6217: "Atria", 2421: "Alhena", 7790: "Peacock", 3485: "Alsephina", 2294: "Mirzam", 3748: "Alphard", 424: "Polaris", 617: "Hamal", 4057: "Algieba", 188: "Diphda",
        5054: "Mizar", 7121: "Nunki", 5288: "Menkent", 337: "Mirach", 15: "Alpheratz", 6556: "Rasalhague", 5563: "Kochab", 2004: "Saiph", 936: "Algol", 4534: "Denebola",
        603: "Almach", 7796: "Sadr", 5793: "Alphecca", 6705: "Eltanin", 168: "Schedar", 1852: "Mintaka", 264: "Navi", 21: "Caph", 5953: "Dschubba", 4295: "Merak",
        5506: "Izar", 8308: "Enif", 99: "Ankaa", 6580: "Girtab", 8775: "Scheat", 8162: "Alderamin", 8781: "Markab", 911: "Menkar", 6603: "Cebalrai", 6378: "Sabik",
        5685: "Zubeneschamali", 5531: "Zubenelgenubi", 5854: "Unukalhai", 1165: "Alcyone", 7417: "Albireo", 5291: "Thuban", 1666: "Cursa", 4662: "Gienah", 4554: "Phecda", 2845: "Gomeisa"
    ]
}
