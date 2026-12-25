import Foundation
import simd

/// A real place on a body, with the coordinates of the IAU Gazetteer of Planetary Nomenclature.
public struct Landmark: Sendable, Identifiable, Hashable {
    public enum Kind: String, Sendable, CaseIterable { case crater = "Crater", mountain = "Mountain", volcano = "Volcano", canyon = "Canyon", basin = "Basin", plain = "Plain", ridge = "Ridge", sea = "Sea", ice = "Ice", chaos = "Broken ice", site = "Landing site", region = "Region" }
    public let body: BodyID
    public let name: String
    public let latitude: Double
    /// Degrees east, from 0 to 360.
    public let longitude: Double
    /// Width in km.
    public let size: Double
    public let kind: Kind
    public let note: String
    public var id: String { "\(body)/\(name)" }

    /// Unit vector in body-fixed axes. Longitude 0 is +x, and on moons locked to their planet it faces the planet.
    public static func direction(latitude: Double, longitude: Double) -> Vec3 {
        let a = latitude.radians, o = longitude.radians
        return Vec3(cos(a) * cos(o), cos(a) * sin(o), sin(a))
    }
    public var direction: Vec3 { Landmark.direction(latitude: latitude, longitude: longitude) }
    public static func latitudeLongitude(_ d: Vec3) -> (latitude: Double, longitude: Double) {
        let u = d.normalizedOrZero, o = atan2(u.y, u.x).degrees
        return (asin(u.z.clamped(-1, 1)).degrees, o < 0 ? o + 360 : o)
    }
    public var coordinates: String { Landmark.coordinates(latitude: latitude, longitude: longitude) }
    public static func coordinates(latitude: Double, longitude: Double) -> String {
        String(format: "%.1f° %@, %.1f° E", abs(latitude), latitude < 0 ? "S" : "N", longitude)
    }

    public static func on(_ id: BodyID) -> [Landmark] { byBody[id] ?? [] }
    public static func named(_ name: String, on id: BodyID) -> Landmark? { on(id).first { $0.name == name } }
    private static let byBody = Dictionary(grouping: all, by: \.body)

    private static func at(_ b: BodyID, _ n: String, _ la: Double, _ lo: Double, _ size: Double, _ k: Kind, _ note: String) -> Landmark {
        Landmark(body: b, name: n, latitude: la, longitude: lo, size: size, kind: k, note: note)
    }

    /// Coordinates come from the USGS and IAU gazetteer files. docs/LANDMARKS.md lists each source.
    public static let all: [Landmark] = [
        at(.mercury, "Caloris Planitia", 31.65, 161.98, 1500, .basin, "One of the largest impact basins in the Solar System."),
        at(.mercury, "Discovery Rupes", -54.70, 322.76, 412, .ridge, "A cliff made when the planet shrank as it cooled."),
        at(.mercury, "Hokusai", 57.84, 16.65, 114, .crater, "Its bright rays cross most of the planet."),
        at(.mercury, "Rembrandt", -32.89, 87.87, 716, .basin, "A basin cut by one of the longest scarps on Mercury."),
        at(.venus, "Maxwell Montes", 65.20, 3.30, 797, .mountain, "The highest mountains on Venus, about 11 km tall."),
        at(.venus, "Maat Mons", 0.50, 194.60, 395, .volcano, "A shield volcano 8 km high."),
        at(.venus, "Mead", 12.50, 57.20, 270, .crater, "The largest crater on Venus."),
        at(.venus, "Alpha Regio", -25.50, 0.30, 1897, .region, "Old ground folded into ridges in every direction."),
        at(.earth, "Mount Everest", 27.988, 86.925, 40, .mountain, "8,849 m, the highest point on Earth."),
        at(.earth, "Grand Canyon", 36.10, 247.90, 446, .canyon, "Up to 1.8 km deep, cut by the Colorado River."),
        at(.earth, "Mauna Kea", 19.82, 204.53, 60, .volcano, "4,207 m above the sea and over 10 km from its base."),
        at(.earth, "Sahara", 23.40, 13.00, 4800, .region, "The largest hot desert."),
        at(.earth, "Amazon Basin", -3.50, 297.00, 3000, .region, "The largest rainforest and river system."),
        at(.moon, "Tranquility Base", 0.67, 23.47, 1, .site, "Apollo 11 landed here on July 20, 1969."),
        at(.moon, "Tycho", -43.30, 348.78, 85, .crater, "A young crater with a central peak and rays across the near side."),
        at(.moon, "Copernicus", 9.62, 339.92, 96, .crater, "A bright crater with terraced walls."),
        at(.moon, "Shackleton", -89.67, 129.78, 21, .crater, "Its floor at the south pole never sees the Sun."),
        at(.moon, "Montes Apenninus", 19.87, 0.03, 600, .mountain, "The rim of Mare Imbrium, up to 5 km high."),
        at(.mars, "Olympus Mons", 18.65, 226.20, 610, .volcano, "The tallest volcano known, 21.9 km high."),
        at(.mars, "Valles Marineris", -10.52, 287.46, 3761, .canyon, "A canyon system 7 km deep. The marker is in Melas Chasma."),
        at(.mars, "Gale", -5.37, 137.81, 154, .crater, "Curiosity landed beside its central mountain in 2012."),
        at(.mars, "Hellas Planitia", -42.43, 70.50, 2299, .basin, "The deepest basin on Mars, 7 km below the datum."),
        at(.mars, "Planum Boreum", 87.32, 54.96, 1100, .ice, "The north polar cap of water ice."),
        at(.pluto, "Sputnik Planitia", 19.51, 178.69, 1492, .plain, "A sea of nitrogen ice that slowly churns."),
        at(.pluto, "Tenzing Montes", -15.61, 177.38, 283, .mountain, "Mountains of water ice up to 6 km high."),
        at(.pluto, "Wright Mons", -21.36, 173.24, 165, .volcano, "A likely ice volcano."),
        at(.ceres, "Occator", 19.82, 239.34, 92, .crater, "Bright salt left by brine from below."),
        at(.ceres, "Ahuna Mons", -10.48, 316.20, 20, .mountain, "A lone ice volcano 4 km high."),
        at(.vesta, "Rheasilvia", -71.95, 86.30, 450, .basin, "Its central peak rivals Olympus Mons in height."),
        at(.vesta, "Marcia", 8.98, 339.55, 68, .crater, "The top of a chain of three craters called the Snowman."),

        at(.phobos, "Stickney", 1.0, 311.0, 9, .crater, "The impact nearly broke the moon apart."),
        at(.deimos, "Swift", 12.5, 1.8, 1, .crater, "One of the first two craters named on Deimos."),
        at(.io, "Loki Patera", 13.01, 51.21, 227, .volcano, "The strongest volcano in the Solar System, a lake of lava."),
        at(.io, "Pele", -18.71, 104.72, 30, .volcano, "Its red ring of sulfur is 1,200 km across."),
        at(.io, "Tvashtar Paterae", 62.76, 236.47, 305, .volcano, "Lava curtains and a plume 400 km high."),
        at(.io, "Boösaule Montes", -3.75, 90.89, 540, .mountain, "The highest mountain on Io, about 17 km."),
        at(.europa, "Conamara Chaos", 9.70, 87.30, 144, .chaos, "Rafts of ice that broke, drifted and froze again."),
        at(.europa, "Pwyll", -25.20, 88.60, 45, .crater, "A young crater with white rays."),
        at(.europa, "Agenor Linea", -43.80, 146.50, 1496, .ridge, "A bright band across the southern ice."),
        at(.ganymede, "Galileo Regio", 45.0, 233.0, 4439, .region, "The largest patch of old dark ground."),
        at(.ganymede, "Osiris", -38.0, 193.69, 107, .crater, "The brightest ray crater on Ganymede."),
        at(.callisto, "Valhalla", 14.70, 304.0, 3000, .basin, "The largest multi-ring basin known."),
        at(.callisto, "Asgard", 32.20, 220.10, 1400, .basin, "The second set of rings on Callisto."),
        at(.mimas, "Herschel", -1.38, 248.24, 139, .crater, "A third as wide as the whole moon."),
        at(.enceladus, "Baghdad Sulcus", -86.91, 129.46, 176, .ice, "The warmest tiger stripe. Water jets rise from it."),
        at(.enceladus, "Damascus Sulcus", -80.59, 74.13, 125, .ice, "A tiger stripe with the strongest jets."),
        at(.enceladus, "Cairo Sulcus", -81.62, 205.52, 165, .ice, "A tiger stripe near the south pole."),
        at(.enceladus, "Alexandria Sulcus", -75.63, 222.44, 111, .ice, "The outermost of the four main tiger stripes."),
        at(.tethys, "Odysseus", 32.82, 231.11, 445, .crater, "Two-fifths as wide as the moon itself."),
        at(.tethys, "Ithaca Chasma", -14.0, 353.90, 1219, .canyon, "A trench 100 km wide and 3 km deep."),
        at(.dione, "Padua Chasmata", 17.70, 112.83, 1025, .canyon, "Bright ice cliffs that look like wisps from afar."),
        at(.dione, "Evander", -57.0, 215.0, 350, .basin, "The largest basin on Dione."),
        at(.rhea, "Inktomi", -14.10, 247.90, 47, .crater, "A young crater with a splash of bright rays."),
        at(.rhea, "Tirawa", 34.20, 208.30, 360, .basin, "An old basin with an elongated peak."),
        at(.titan, "Kraken Mare", 68.0, 50.0, 1170, .sea, "The largest sea of methane and ethane."),
        at(.titan, "Ligeia Mare", 79.70, 112.10, 500, .sea, "A sea of nearly pure methane."),
        at(.titan, "Punga Mare", 85.10, 20.30, 380, .sea, "The sea nearest the north pole."),
        at(.titan, "Shangri-La", -10.0, 195.0, 2000, .region, "Dark dune fields. Huygens landed at their western edge."),
        at(.titan, "Xanadu", -15.0, 260.0, 3400, .region, "Bright, rugged highlands of water ice."),
        at(.iapetus, "Toledo Montes", 0.0, 224.0, 1100, .ridge, "Part of the equatorial ridge, up to 20 km high."),
        at(.iapetus, "Cassini Regio", -28.10, 267.40, 1400, .region, "The dark half of the moon."),
        at(.miranda, "Verona Rupes", -18.30, 347.80, 116, .ridge, "The tallest cliff known, up to 20 km."),
        at(.miranda, "Inverness Corona", -66.90, 325.70, 234, .region, "Grooves in the shape of a chevron."),
        at(.ariel, "Kachina Chasmata", -33.70, 246.0, 622, .canyon, "The longest canyon on Ariel."),
        at(.ariel, "Domovoy", -71.50, 339.70, 71, .crater, "One of its larger craters."),
        at(.umbriel, "Wunda", -7.90, 273.60, 131, .crater, "A bright ring on the darkest moon of Uranus."),
        at(.titania, "Messina Chasmata", -33.30, 335.0, 1492, .canyon, "A rift from the equator to the south pole."),
        at(.titania, "Gertrude", -15.80, 287.10, 326, .crater, "The largest crater on Titania."),
        at(.oberon, "Hamlet", -46.10, 44.40, 206, .crater, "A dark floor, perhaps frozen carbon-rich water."),
        at(.oberon, "Mommur Chasma", -16.30, 323.50, 537, .canyon, "The largest canyon seen on Oberon."),
        at(.triton, "Hili", -57.0, 35.0, 90, .ice, "A plume of nitrogen gas and dust, 8 km high."),
        at(.triton, "Bubembe Regio", 18.0, 335.0, 900, .region, "Dimpled ground known as cantaloupe terrain."),
        at(.charon, "Mordor Macula", 82.0, 350.0, 450, .region, "The red north pole."),
        at(.charon, "Serenity Chasma", 24.0, 10.0, 700, .canyon, "Part of a belt of canyons around the middle.")
    ]
}
