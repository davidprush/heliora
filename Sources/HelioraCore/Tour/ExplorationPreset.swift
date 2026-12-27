import Foundation

/// The science overlays. All of them start switched off.
public struct ScienceOverlays: Codable, Hashable, Sendable {
    public var points = false, orbit = false, shadow = false, scale = false
    /// The small forces: the bulge of the planet and the push of sunlight.
    public var forces = false
    public init(points: Bool = false, orbit: Bool = false, shadow: Bool = false, scale: Bool = false, forces: Bool = false) { self.points = points; self.orbit = orbit; self.shadow = shadow; self.scale = scale; self.forces = forces }
    private enum CodingKeys: String, CodingKey { case points, orbit, shadow, scale, forces }
    /// Settings from before 1.5.0 do not know the forces.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        points = try c.decode(Bool.self, forKey: .points); orbit = try c.decode(Bool.self, forKey: .orbit); shadow = try c.decode(Bool.self, forKey: .shadow); scale = try c.decode(Bool.self, forKey: .scale)
        forces = try c.decodeIfPresent(Bool.self, forKey: .forces) ?? false
    }
    public static let all = ScienceOverlays(points: true, orbit: true, shadow: true, scale: true, forces: true), none = ScienceOverlays()
    public var isEmpty: Bool { self == .none }
}

/// A famous arrangement of the Solar System, ready to look at with one press.
public enum ExplorationPreset: String, CaseIterable, Identifiable, Sendable {
    case eclipse, saturnRings, galilean, marsWindow, lagrange, himalaya, kraken, sunSynchronous, molniya, solarSail, orion, andromeda, zodiac, ringSkim, cloudDive, canyonPass, transferSweep
    // Added in 1.9.0.
    case entryEarth, entryMars, entryTitan, entryVenus, auroras, volcanoes, cometTails
    public var id: String { rawValue }
    /// Groups for lists.
    public enum Group: CaseIterable, Sendable { case sky, orbits, flights; public var title: String { switch self { case .sky: "Sky"; case .orbits: "Orbits"; case .flights: "Flights" } } }
    public var group: Group { switch self { case .eclipse, .saturnRings, .orion, .andromeda, .zodiac, .auroras, .volcanoes, .cometTails: .sky; case .galilean, .marsWindow, .lagrange, .sunSynchronous, .molniya, .solarSail, .transferSweep: .orbits; default: .flights } }

    /// An orbit is really flown, with the bulge of the planet and sunlight as the preset sets them.
    /// On a skim the ship follows a set path close to a world.
    public enum Stage: Sendable { case observer, orrery, surface, orbit, skim }
    public struct View: Sendable { public var name: String, shot: ViewShot }

    public var title: String {
        switch self {
        case .eclipse: "Earth–Moon eclipse"
        case .saturnRings: "Saturn ring shadow"
        case .galilean: "Galilean resonance"
        case .marsWindow: "Mars transfer window"
        case .lagrange: "Earth–Sun Lagrange points"
        case .himalaya: "Himalayan skim"
        case .kraken: "Kraken Mare, Titan"
        case .sunSynchronous: "Sun-synchronous orbit"
        case .molniya: "Molniya orbit"
        case .solarSail: "Solar sail drift"
        case .orion: "Orion & Milky Way"
        case .andromeda: "Andromeda by telescope"
        case .zodiac: "Ecliptic & constellations"
        case .ringSkim: "Saturn ring skim"
        case .cloudDive: "Earth cloud dive"
        case .canyonPass: "Mars canyon low pass"
        case .transferSweep: "Live MLX transfer sweep"
        case .entryEarth: "Earth atmospheric entry"
        case .entryMars: "Mars atmospheric entry"
        case .entryTitan: "Titan atmospheric entry"
        case .entryVenus: "Venus atmospheric entry"
        case .auroras: "Auroras & solar wind"
        case .volcanoes: "Io & Enceladus plumes"
        case .cometTails: "67P coma & tails"
        }
    }
    /// SF Symbol.
    public var symbol: String {
        switch self {
        case .eclipse: "moon.circle.fill"
        case .saturnRings: "circle.dashed"
        case .galilean: "circle.grid.cross.fill"
        case .marsWindow: "point.topleft.down.to.point.bottomright.curvepath"
        case .lagrange: "scope"
        case .himalaya: "mountain.2.fill"
        case .kraken: "water.waves"
        case .sunSynchronous: "sun.max.circle.fill"
        case .molniya: "oval.portrait.fill"
        case .solarSail: "sailboat.fill"
        case .orion: "sparkles"
        case .andromeda: "hurricane"
        case .zodiac: "star.circle.fill"
        case .ringSkim: "circle.hexagongrid.fill"
        case .cloudDive: "cloud.fill"
        case .canyonPass: "arrow.down.forward.and.arrow.up.backward"
        case .transferSweep: "cpu.fill"
        case .entryEarth: "flame.fill"
        case .entryMars: "flame"
        case .entryTitan: "wind"
        case .entryVenus: "thermometer.sun.fill"
        case .auroras: "wand.and.rays"
        case .volcanoes: "triangle.tophalf.filled"
        case .cometTails: "rays"
        }
    }
    public var note: String {
        switch self {
        case .eclipse: "The Moon's umbra touches the Earth. Only people inside the dark spot see totality. The wide penumbra gives a partial eclipse."
        case .saturnRings: "The planet's shadow cuts across the rings, and the rings shade the clouds. The Cassini Division lets sunlight through."
        case .galilean: "For each lap of Ganymede, Europa makes two and Io four. The rhythm keeps Io's volcanoes hot."
        case .marsWindow: "A textbook Hohmann trip leaves with Mars 44° ahead. Real orbits are not round, so the best date shifts. A window comes every 26 months."
        case .lagrange: "Five places where the pulls of the Sun and the Earth balance the turn of the orbit. L4 and L5 are stable."
        case .himalaya: "Low over the highest ground on Earth, with heights from survey data."
        case .kraken: "Titan's largest sea, under orange haze and air denser than the Earth's."
        case .sunSynchronous: "The Earth's bulge turns this orbit once a year, so it keeps its angle to the Sun and passes overhead at the same solar time each day."
        case .molniya: "At 63.4° the bulge cannot turn the ellipse. The high point stays over the far north, where the craft lingers for most of each 12-hour turn."
        case .solarSail: "The probe is a thin sail. Sunlight pushes it off the path of its twin that feels no light. In the Earth's shadow the push stops."
        case .orion: "Deep space, far above the planets. Every star is a real one, at its place, brightness and colour. Rigel burns blue, Betelgeuse glows red."
        case .andromeda: "Through the ship's telescope the galaxy next door spans six Moon widths. Its light left 2.5 million years ago. Four more sights wait beside it."
        case .zodiac: "From Earth orbit the Sun, the Moon and the planets keep to one line, the ecliptic. The constellations along it are the zodiac."
        case .ringSkim: "Twelve thousand lumps of ice, each with its own spin and drift, solved for every frame. The ice moves 60 times faster than in life, so the shear of the ring can be seen."
        case .cloudDive: "A dive through cumulus over the western Pacific. Light is followed into the clouds step by step, so they shade themselves and shine at their edges."
        case .canyonPass: "Low along the floor of Coprates Chasma, with walls kilometres high from survey heights. Craters, boulders and shadows are made as they come into view."
        case .transferSweep: "Every departure date is tried with every arrival date at once, over and over, while the launch window slides. Belt rocks move on orbits solved at the same time."
        case .entryEarth: "Belly first into the air at 24 times the speed of sound. The shocked gas glows, sparks tear off the shield and lift holds the ship up where it is thin."
        case .entryMars: "Thin air, so the ship has to go deep before it bites. Shocked carbon dioxide glows violet and white over the canyons."
        case .entryTitan: "Titan's air reaches 600 km up and pulls hard once the ship is in it. Nitrogen with a little methane glows violet over the orange haze."
        case .entryVenus: "Fast in from a transfer orbit, skimming the top of the thickest air of any rocky world. It takes two kilometres a second away in two minutes."
        case .auroras: "The solar wind turns with the Sun and sends gusts and storms. The ovals brighten, spread and ripple with it, each world in its own light."
        case .volcanoes: "Grains fly from each vent on their own paths under the pull of the moon, solved for every frame and run 60 times faster than in life."
        case .cometTails: "Near the Sun the ice of 67P turns to gas. Dust trails along the orbit in a curve, and the solar wind blows the ions straight away from the Sun."
        }
    }
    public var stage: Stage { switch self { case .marsWindow, .lagrange: .orrery; case .himalaya, .kraken: .surface; case .sunSynchronous, .molniya, .solarSail: .orbit; case .ringSkim, .cloudDive, .canyonPass, .entryEarth, .entryMars, .entryTitan, .entryVenus: .skim; case .transferSweep: .orrery; default: .observer } }
    /// The three presets that look at the stars and not at a world.
    public var isObservatory: Bool { switch self { case .orion, .andromeda, .zodiac: true; default: false } }
    /// Falls through the air of a world, with the readings of the heat shield on the screen.
    public var isEntry: Bool { switch self { case .entryEarth, .entryMars, .entryTitan, .entryVenus: true; default: false } }
    /// Scenes that play out on their own, without overlays: the four that show what the graphics chip does, with its readings on the screen, and the entries.
    public var isShowpiece: Bool { switch self { case .ringSkim, .cloudDive, .canyonPass, .transferSweep: true; default: isEntry } }
    public static let showpieces = allCases.filter(\.isShowpiece)
    /// The path of a skim.
    public var skim: SkimFlight? { switch self { case .ringSkim: .rings(date); case .cloudDive: .clouds; case .canyonPass: .canyon; default: isEntry ? SkimFlight.entry(subject) : nil } }
    /// What is drawn over their sky.
    public var sky: SkyOverlays { switch self { case .orion: SkyOverlays(names: true); case .zodiac: SkyOverlays(constellations: true, ecliptic: true, names: true); default: .none } }
    /// The body whose numbers the overlays show.
    public var subject: BodyID {
        switch self { case .eclipse, .lagrange, .himalaya, .sunSynchronous, .molniya, .solarSail, .orion, .andromeda, .zodiac, .cloudDive, .transferSweep, .entryEarth, .auroras: .earth; case .saturnRings, .ringSkim: .saturn; case .galilean: .jupiter; case .marsWindow, .canyonPass, .entryMars: .mars; case .kraken, .entryTitan: .titan; case .entryVenus: .venus; case .volcanoes: .io; case .cometTails: .churyumov }
    }
    public var target: BodyID { switch self { case .eclipse: .moon; case .galilean: .io; case .lagrange, .marsWindow: subject; case .saturnRings, .ringSkim: .saturn; case .cloudDive: .moon; case .canyonPass: .phobos; case .transferSweep: .mars; case .himalaya: .moon; case .kraken: .saturn; case .sunSynchronous, .molniya, .solarSail, .orion, .andromeda, .zodiac: .moon; case .entryEarth: .moon; case .entryMars: .phobos; case .entryTitan: .saturn; case .entryVenus: .earth; case .auroras: .jupiter; case .volcanoes: .jupiter; case .cometTails: .churyumov } }
    public var overlays: ScienceOverlays {
        switch self {
        case .eclipse, .saturnRings: ScienceOverlays(shadow: true, scale: true)
        case .galilean: ScienceOverlays(orbit: true, shadow: true, scale: true)
        case .marsWindow: ScienceOverlays(orbit: true, scale: true)
        case .lagrange: ScienceOverlays(points: true, scale: true)
        case .himalaya, .kraken: ScienceOverlays(scale: true)
        case .sunSynchronous, .molniya: ScienceOverlays(scale: true, forces: true)
        case .solarSail: ScienceOverlays(shadow: true, forces: true)
        case .auroras, .volcanoes, .cometTails: ScienceOverlays(scale: true)
        case .orion, .andromeda, .zodiac, .ringSkim, .cloudDive, .canyonPass, .transferSweep, .entryEarth, .entryMars, .entryTitan, .entryVenus: .none
        }
    }
    public var warp: Double { switch self { case .eclipse, .saturnRings: 60; case .galilean: 600; case .marsWindow, .lagrange: 10_000; case .himalaya, .kraken: 1; case .sunSynchronous: 600; case .molniya, .solarSail: 1000; case .orion, .andromeda: 1; case .zodiac: 60; case .ringSkim, .cloudDive, .canyonPass, .transferSweep, .entryEarth, .entryMars, .entryTitan, .entryVenus, .volcanoes: 1; case .auroras: 60; case .cometTails: 600 } }

    public var landmark: Landmark? { switch self { case .himalaya: Landmark.named("Mount Everest", on: .earth); case .kraken: Landmark.named("Kraken Mare", on: .titan); default: nil } }

    /// The moment when it happens. Searches take a moment, so each is made once.
    public var date: SimulationTime { ExplorationPreset.dates[self]! }
    private static let dates: [ExplorationPreset: SimulationTime] = Dictionary(uniqueKeysWithValues: allCases.map { ($0, $0.find()) })
    private func find() -> SimulationTime {
        let start = SimulationTime.campaignStart
        switch self {
        case .eclipse: return SkyEvents.centralSolarEclipse(after: start)
        case .saturnRings: return RingLight.time(sunHeight: 17, after: start)
        case .galilean: return SkyEvents.eclipse(on: .jupiter, by: .io, after: start)?.time ?? start
        case .marsWindow: return ExplorationPreset.marsPlan?.departure ?? start
        case .lagrange, .sunSynchronous, .molniya, .solarSail, .orion, .andromeda, .ringSkim, .transferSweep: return start
        case .volcanoes:
            // Pele stands on the edge of the disc of its seat, in sunlight, with a crescent of Io beside it.
            func fit(_ h: Double) -> Double { let t = start + h * 3600, sky = EphemerisSnapshot(time: t), q = Catalog.body(.io).orientation(at: t), light = -sky[.io].position.normalizedOrZero; return abs(q.act(Vent.of(.io)[0].direction).dot(light) - 0.66) + 1.2 * abs(q.act(SurfacePoint(latitude: -8, longitude: 104.7 + 84).direction).dot(light) + 0.62) }
            return start + stride(from: 0.0, to: 43, by: 0.25).min { fit($0) < fit($1) }! * 3600
        case .entryEarth, .entryMars, .entryTitan, .entryVenus: return SkimFlight.entry(subject)!.start
        case .auroras:
            // The first winter night of the far north when gusts reach all three worlds at once.
            for h in stride(from: 0.0, to: 24 * 420, by: 3) { let t = start + h * 3600, sky = EphemerisSnapshot(time: t); if Catalog.body(.earth).pole.dot(sky[.earth].position.normalizedOrZero) > 0.3, SolarWind.around(.earth, in: sky).activity > 0.68, SolarWind.around(.jupiter, in: sky).activity > 0.5, SolarWind.around(.saturn, in: sky).activity > 0.5 { return t } }
            return start
        case .cometTails:
            // The next pass closest to the Sun.
            func far(_ d: Double) -> Double { Ephemeris.state(of: .churyumov, at: start + d * Astro.day).position.length }
            for d in stride(from: 4.0, to: 2600, by: 4) where far(d) < far(d - 4) && far(d) < far(d + 4) && far(d) < 1.6 * Astro.au { return start + d * Astro.day }
            return start
        case .cloudDive: return SkimFlight.clouds.start
        case .canyonPass: return SkimFlight.canyon.start
        case .zodiac:
            // The next March equinox: the Sun then stands well to the west of Taurus and Gemini.
            for day in 0..<370 { let t = start + Double(day) * Astro.day, p = EphemerisSnapshot(time: t)[.earth].position; if abs(remainder(atan2(-p.y, -p.x), 2 * .pi)) < 0.6.radians { return t } }
            return start
        case .himalaya, .kraken: return SunClock.time(subject, landmark!.direction, sun: self == .kraken ? 20 : 26, evening: false)
        }
    }
    /// The small forces that an orbit preset flies with. The sail is a probe of 40 m²/kg, like a real solar sail with little else on board.
    public var perturbations: Perturbations {
        switch self {
        case .sunSynchronous, .molniya: Perturbations(oblateness: true)
        case .solarSail: Perturbations(oblateness: true, sunlight: true, probe: CraftSurface(areaToMass: 40, reflectivity: 1.9))
        default: .none
        }
    }
    /// Where an orbit preset starts. Nil for the others.
    public func orbit(at t: SimulationTime) -> StateVector? {
        switch self {
        case .sunSynchronous: DriftOrbit.sunSynchronous(around: .earth, altitude: 720, solarTime: 10.5, at: t, anomaly: 300)
        case .molniya: DriftOrbit.molniya(over: 90, at: t)
        case .solarSail: DriftOrbit.throughShadow(around: .earth, radius: 20_000, tilt: 6, at: t)
        default: nil
        }
    }
    /// The cheapest ballistic trip from the Earth to Mars in the first window.
    public static let marsPlan = TransferPlanner.bestBallistic(from: .earth, to: .mars, after: .campaignStart)

    /// The objects of the telescope preset, in the order of its seats.
    public static let sights = ["M31", "M42", "M45", "M51", "NGC 5139"].compactMap(DeepSkyObject.find)
    private func deepSpace(_ aim: ViewShot.Aim, field: Double) -> ViewShot { ViewShot(.sol, .sunward(phase: self == .orion ? 176 : 90, tilt: self == .orion ? 14 : 0), distance: 45 * Astro.au, aim: aim, field: field) }

    /// Good seats, best first. Empty for the orrery and the surface.
    public var views: [View] {
        switch self {
        case .eclipse:
            [View(name: "Shadow spot", shot: ViewShot(.earth, .sunward(phase: 26, tilt: 8), radii: 3.7)), View(name: "Shadow cone", shot: ViewShot(.earth, .sunward(phase: 64, tilt: 16), radii: 9)),
             View(name: "From the Moon", shot: ViewShot(.moon, .beyond(.earth, angle: 17, turn: 90), radii: 6, aim: .body(.earth), shift: [-0.35, 0.1], field: 40))]
        case .saturnRings:
            [View(name: "Ring shadow", shot: ViewShot(.saturn, .sunward(phase: 52, tilt: -4), radii: 5.6, field: 40)), View(name: "Cassini view", shot: ViewShot(.saturn, .sunward(phase: 134, tilt: 42), radii: 5.6)),
             View(name: "Backlit", shot: ViewShot(.saturn, .sunward(phase: 166, tilt: -6), radii: 9.5, field: 34))]
        case .galilean:
            [View(name: "Io's shadow", shot: ViewShot(.jupiter, .sunward(phase: 18, tilt: 5), radii: 6.0)), View(name: "Moon system", shot: ViewShot(.jupiter, .sunward(phase: 24, tilt: 34), radii: 40)),
             View(name: "Backlit rings", shot: ViewShot(.jupiter, .sunward(phase: 172, tilt: 3.2), radii: 9.7, field: 24))]
        case .orion:
            // Far out and to one side, so the Sun stays out of every picture.
            [View(name: "Orion", shot: deepSpace(.sky(ra: 88, dec: 1), field: 58)), View(name: "Orion Nebula", shot: deepSpace(.sky(ra: 83.82, dec: -5.45), field: 2.6)), View(name: "Heart of the Milky Way", shot: deepSpace(.sky(ra: 268, dec: -24), field: 74))]
        case .andromeda: ExplorationPreset.sights.map { o in View(name: o.id == "NGC 5139" ? "ω Cen" : o.id, shot: deepSpace(.sky(ra: o.ra, dec: o.dec), field: o.major / 60 * (o.shape == .globular ? 1.5 : 1.25))) }
        case .zodiac:
            [View(name: "Winter zodiac", shot: ViewShot(.earth, .under(.zodiac(longitude: 72, latitude: 4), angle: 54), radii: 1.62, aim: .zodiac(longitude: 72, latitude: 4), field: 62)), View(name: "Summer zodiac", shot: ViewShot(.earth, .under(.zodiac(longitude: 262, latitude: 2), angle: 56), radii: 1.62, aim: .zodiac(longitude: 262, latitude: 2), field: 62)),
             View(name: "Wide view", shot: ViewShot(.earth, .under(.zodiac(longitude: 95, latitude: 10), angle: 70), radii: 1.62, aim: .zodiac(longitude: 95, latitude: 10), field: 92))]
        case .auroras:
            [View(name: "Earth", shot: ViewShot(.earth, .sunward(phase: 158, tilt: 62), radii: 2.0, field: 46)), View(name: "Jupiter", shot: ViewShot(.jupiter, .sunward(phase: 140, tilt: 78), radii: 2.2, field: 46)),
             View(name: "Saturn", shot: ViewShot(.saturn, .sunward(phase: 134, tilt: -62), radii: 2.2, field: 46))]
        case .volcanoes:
            [View(name: "Io", shot: ViewShot(.io, .sunward(phase: 96, tilt: 8), radii: 3.3, field: 42)), View(name: "Pele", shot: ViewShot(.io, .ground(latitude: -8, longitude: 104.7 + 84), radii: 2.5, field: 44)),
             View(name: "Enceladus", shot: ViewShot(.enceladus, .sunward(phase: 146, tilt: -10), radii: 6.2, shift: [0, 0.34], field: 40))]
        case .cometTails:
            [View(name: "Tails", shot: ViewShot(.churyumov, .sunward(phase: 78, tilt: 24), distance: 21_000_000, aim: .tail(0.42), shift: [0.10, 0.30], field: 46)), View(name: "Coma", shot: ViewShot(.churyumov, .sunward(phase: 70, tilt: 20), distance: 2_600_000, field: 13)),
             View(name: "Nucleus", shot: ViewShot(.churyumov, .sunward(phase: 96, tilt: 12), radii: 7, field: 42))]
        default: []
        }
    }
}
