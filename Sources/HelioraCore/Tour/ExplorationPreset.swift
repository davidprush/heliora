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
    case eclipse, saturnRings, galilean, marsWindow, lagrange, himalaya, kraken, sunSynchronous, molniya, solarSail
    public var id: String { rawValue }

    /// An orbit is really flown, with the bulge of the planet and sunlight as the preset sets them.
    public enum Stage: Sendable { case observer, orrery, surface, orbit }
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
        }
    }
    public var stage: Stage { switch self { case .marsWindow, .lagrange: .orrery; case .himalaya, .kraken: .surface; case .sunSynchronous, .molniya, .solarSail: .orbit; default: .observer } }
    /// The body whose numbers the overlays show.
    public var subject: BodyID {
        switch self { case .eclipse, .lagrange, .himalaya, .sunSynchronous, .molniya, .solarSail: .earth; case .saturnRings: .saturn; case .galilean: .jupiter; case .marsWindow: .mars; case .kraken: .titan }
    }
    public var target: BodyID { switch self { case .eclipse: .moon; case .galilean: .io; case .lagrange, .marsWindow: subject; case .saturnRings: .saturn; case .himalaya: .moon; case .kraken: .saturn; case .sunSynchronous, .molniya, .solarSail: .moon } }
    public var overlays: ScienceOverlays {
        switch self {
        case .eclipse, .saturnRings: ScienceOverlays(shadow: true, scale: true)
        case .galilean: ScienceOverlays(orbit: true, shadow: true, scale: true)
        case .marsWindow: ScienceOverlays(orbit: true, scale: true)
        case .lagrange: ScienceOverlays(points: true, scale: true)
        case .himalaya, .kraken: ScienceOverlays(scale: true)
        case .sunSynchronous, .molniya: ScienceOverlays(scale: true, forces: true)
        case .solarSail: ScienceOverlays(shadow: true, forces: true)
        }
    }
    public var warp: Double { switch self { case .eclipse, .saturnRings: 60; case .galilean: 600; case .marsWindow, .lagrange: 10_000; case .himalaya, .kraken: 1; case .sunSynchronous: 600; case .molniya, .solarSail: 1000 } }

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
        case .lagrange, .sunSynchronous, .molniya, .solarSail: return start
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
        default: []
        }
    }
}
