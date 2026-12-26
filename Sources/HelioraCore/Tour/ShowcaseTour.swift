import Foundation

/// One slow camera move around one body.
public struct TourLeg: Sendable {
    public var from: ViewShot, to: ViewShot
    /// Seconds of flight to this place, and seconds spent there.
    public var transit: Double, dwell: Double
    /// Simulated seconds in each real second.
    public var rate: Double
    /// Moment when the camera arrives.
    public internal(set) var arrival = SimulationTime.campaignStart
    /// The body whose numbers are on the card.
    public var subject: BodyID
    public var caption: String
    /// ISV Meridian flies beside the camera.
    public var hasShip: Bool
    public var showsOrbits: Bool, showsPoints: Bool
    /// Nil carries on from the leg before.
    var date: SimulationTime?

    public init(_ subject: BodyID, _ caption: String, from: ViewShot, to: ViewShot, transit: Double, dwell: Double, rate: Double, date: SimulationTime? = nil, ship: Bool = false, orbits: Bool = false, points: Bool = false) {
        self.subject = subject; self.caption = caption; self.from = from; self.to = to; self.transit = transit; self.dwell = dwell; self.rate = rate; self.date = date
        hasShip = ship; showsOrbits = orbits; showsPoints = points
    }
    public var seconds: Double { transit + dwell }
    /// The shot at a moment of the stay, 0 to 1.
    public func shot(_ t: Double) -> ViewShot { from.mixed(with: to, Ease.cubic(t)) }
}

public struct TourStop: Sendable, Identifiable {
    public var id: String { title }
    public var title: String
    public var legs: [TourLeg]
    public init(_ title: String, _ legs: [TourLeg]) { self.title = title; self.legs = legs }
    public var seconds: Double { legs.reduce(0) { $0 + $1.seconds } }
}

/// A flight through the Solar System that needs nobody at the controls.
public struct ShowcaseTour: Sendable {
    public let stops: [TourStop]
    /// Every leg in order, the stop it belongs to and the second it starts at.
    public let legs: [TourLeg], stopOfLeg: [Int], starts: [Double]
    public let duration: Double

    public init(stops: [TourStop]) {
        self.stops = stops
        var legs: [TourLeg] = [], owner: [Int] = [], starts: [Double] = [], clock = 0.0
        for (i, s) in stops.enumerated() {
            for var leg in s.legs {
                // Everything sits a little high in the picture, clear of the caption card below.
                leg.from.shift.y += 0.22; leg.to.shift.y += 0.22
                // Without a date of its own the clock just keeps running.
                leg.arrival = leg.date ?? legs.last.map { $0.arrival + $0.rate * $0.dwell + ($0.rate + leg.rate) / 2 * leg.transit } ?? .campaignStart
                legs.append(leg); owner.append(i); starts.append(clock)
                clock += leg.seconds
            }
        }
        self.legs = legs; stopOfLeg = owner; self.starts = starts; duration = clock
    }
    public func firstLeg(ofStop i: Int) -> Int { stopOfLeg.firstIndex(of: i) ?? 0 }
    public func start(ofStop i: Int) -> Double { starts[firstLeg(ofStop: i)] }

    /// Nine stops in a little over eleven minutes.
    public static let standard: ShowcaseTour = {
        let start = SimulationTime.campaignStart, day = Astro.day, hour = 3600.0
        let marsNoon = SunClock.time(.mars, Landmark.direction(latitude: -4, longitude: 262), sun: 66, evening: false)
        let ioShadow = SkyEvents.eclipse(on: .jupiter, by: .io, after: start)?.time ?? start
        let halley = SkyEvents.perihelion(of: .halley, after: start)?.time ?? start
        let earthrise = SunClock.elongation(of: .moon, 62, after: start)
        return ShowcaseTour(stops: [
            TourStop("Sol and the inner worlds", [
                TourLeg(.sol, "A G2 star holds 99.86% of the Solar System's mass. Mercury, Venus, Earth and Mars circle close in.",
                        from: ViewShot(.sol, .sunward(phase: 200, tilt: 8), radii: 5.2), to: ViewShot(.sol, .sunward(phase: 262, tilt: 38), distance: 2.7 * Astro.au),
                        transit: 14, dwell: 54, rate: 1.2 * day, date: start, orbits: true)
            ]),
            TourStop("Earth and the Moon", [
                TourLeg(.earth, "City lights fade as the Sun comes up. The blue line on the edge is nearly all the air there is.",
                        from: ViewShot(.earth, .sunward(phase: 132, tilt: 14), radii: 2.3, shift: [0.25, -0.25]), to: ViewShot(.earth, .sunward(phase: 58, tilt: 20), radii: 2.7, shift: [0.30, 0]),
                        transit: 14, dwell: 34, rate: 60, date: start + 2 * day, ship: true),
                TourLeg(.moon, "Earthrise over the Moon's far side. Light needs 1.3 seconds to cross the gap.",
                        from: ViewShot(.moon, .beyond(.earth, angle: 50, turn: 325), radii: 1.30, aim: .body(.earth), shift: [0.14, 0.17], field: 24), to: ViewShot(.moon, .beyond(.earth, angle: 60, turn: 325), radii: 1.30, aim: .body(.earth), shift: [0.14, 0.17], field: 24),
                        transit: 14, dwell: 26, rate: 30, date: earthrise)
            ]),
            TourStop("Mars, canyon to volcano", [
                TourLeg(.mars, "Valles Marineris is 7 km deep and as long as a continent. Olympus Mons, to the west, stands 21.9 km high.",
                        from: ViewShot(.mars, .ground(latitude: -9, longitude: 300), radii: 2.4, shift: [0, -0.10]), to: ViewShot(.mars, .ground(latitude: 15, longitude: 230), radii: 2.2, shift: [0.10, 0]),
                        transit: 14, dwell: 54, rate: 30, date: marsNoon)
            ]),
            TourStop("Asteroid belt and Lagrange points", [
                TourLeg(.earth, "At L1 and L2, 1.5 million km from Earth, a ship can keep pace with the planet almost for free.",
                        from: ViewShot(.earth, .sunward(phase: 74, tilt: 14), distance: 1.6e6), to: ViewShot(.earth, .sunward(phase: 100, tilt: 24), distance: 4.4e6),
                        transit: 14, dwell: 24, rate: 2 * hour, orbits: true, points: true),
                TourLeg(.sol, "L3, L4 and L5 share the Earth's orbit. Beyond Mars, the asteroid belt runs from 2.1 to 3.3 AU.",
                        from: ViewShot(.sol, .sunward(phase: 250, tilt: 52), distance: 3.4 * Astro.au), to: ViewShot(.sol, .sunward(phase: 292, tilt: 40), distance: 5.0 * Astro.au),
                        transit: 14, dwell: 28, rate: 1.0 * day, orbits: true, points: true)
            ]),
            TourStop("Jupiter, its rings and moons", [
                TourLeg(.jupiter, "Io's shadow crosses the clouds. Io, Europa and Ganymede keep time: four laps, two laps, one.",
                        from: ViewShot(.jupiter, .sunward(phase: 14, tilt: 4), radii: 6.4), to: ViewShot(.jupiter, .sunward(phase: 46, tilt: 8), radii: 4.2, shift: [0.18, 0]),
                        transit: 14, dwell: 32, rate: 120, date: ioShadow, ship: true),
                TourLeg(.jupiter, "Seen from the night side, sunlight picks out rings of fine dust knocked off the small moons.",
                        from: ViewShot(.jupiter, .sunward(phase: 160, tilt: 5), radii: 8.6, field: 30), to: ViewShot(.jupiter, .sunward(phase: 174, tilt: 2.6), radii: 9.6, field: 24),
                        transit: 10, dwell: 24, rate: 120)
            ]),
            TourStop("Saturn and its rings", [
                TourLeg(.saturn, "The rings are 280,000 km across and mostly some ten metres thick. Planet and rings shade each other.",
                        from: ViewShot(.saturn, .sunward(phase: 34, tilt: 9), radii: 9.5, field: 34), to: ViewShot(.saturn, .sunward(phase: 62, tilt: 24), radii: 6.6, field: 40),
                        transit: 14, dwell: 28, rate: 120, ship: true),
                TourLeg(.saturn, "The dark band is the Cassini Division, 4,800 km wide. From behind, light shines through the ice.",
                        from: ViewShot(.saturn, .sunward(phase: 112, tilt: 13), radii: 3.7, shift: [0.25, 0.1]), to: ViewShot(.saturn, .sunward(phase: 150, tilt: 18), radii: 4.4),
                        transit: 10, dwell: 26, rate: 120)
            ]),
            TourStop("Enceladus and Titan", [
                TourLeg(.enceladus, "Jets of ice spray from an ocean under the south pole. They feed Saturn's E ring.",
                        from: ViewShot(.enceladus, .sunward(phase: 92, tilt: -14), radii: 8.0, shift: [0, 0.05], field: 30), to: ViewShot(.enceladus, .sunward(phase: 132, tilt: -6), radii: 12, shift: [0, 0.05], field: 24),
                        transit: 10, dwell: 22, rate: 30),
                TourLeg(.titan, "Titan has thicker air than Earth. Kraken Mare, in the north, is a sea of methane and ethane.",
                        from: ViewShot(.titan, .sunward(phase: 76, tilt: 44), radii: 2.2, shift: [0.2, -0.25]), to: ViewShot(.titan, .sunward(phase: 40, tilt: 34), radii: 3.2),
                        transit: 10, dwell: 22, rate: 60)
            ]),
            TourStop("The ice giants", [
                TourLeg(.uranus, "Uranus lies on its side. Each pole gets 42 years of light, then 42 years of dark.",
                        from: ViewShot(.uranus, .sunward(phase: 62, tilt: 14), radii: 5.0), to: ViewShot(.uranus, .sunward(phase: 34, tilt: 6), radii: 3.7),
                        transit: 14, dwell: 20, rate: 60, ship: true),
                TourLeg(.neptune, "Neptune has the fastest winds known, up to 2,000 km/h. Sunlight here is 900 times weaker than at Earth.",
                        from: ViewShot(.neptune, .sunward(phase: 40, tilt: 8), radii: 4.8), to: ViewShot(.neptune, .sunward(phase: 72, tilt: 16), radii: 3.5, shift: [0.2, 0]),
                        transit: 14, dwell: 20, rate: 60, ship: true)
            ]),
            TourStop("The outer frontier", [
                TourLeg(.pluto, "Pluto and Charon always show each other the same face. They circle a point between them.",
                        from: ViewShot(.pluto, .sunward(phase: 34, tilt: 10), radii: 5.6), to: ViewShot(.pluto, .sunward(phase: 66, tilt: 4), radii: 3.8, shift: [-0.2, 0]),
                        transit: 14, dwell: 20, rate: 600),
                TourLeg(.halley, "The clock runs on to Halley's next visit. Its blue ion tail points straight away from the Sun.",
                        from: ViewShot(.halley, .sunward(phase: 62, tilt: 24), distance: 3.2e6, aim: .tail(0.02), field: 40), to: ViewShot(.halley, .sunward(phase: 98, tilt: 48), distance: 7.0e7, aim: .tail(0.40), field: 36),
                        transit: 14, dwell: 34, rate: 0.05 * day, date: halley + 18 * day)
            ])
        ])
    }()
}
