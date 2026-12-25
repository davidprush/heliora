import Foundation
import HelioraCore
import HelioraMetal
import simd

/// Moments near the ground for pictures and timing.
enum SurfaceScenes {
    struct Shot {
        var name: String, body: BodyID, latitude: Double, longitude: Double
        /// Height over the ground in km. Nil stands the ship on its gear.
        var height: Double?
        /// Wanted height of the Sun over the horizon in degrees.
        var sun = 24.0, evening = false
        var heading = 0.0, rig = CameraRig.flight(.surface)
        var gear = false
        /// Keep the exact place instead of the flattest spot near it.
        var exact = false
        init(_ name: String, _ body: BodyID, _ latitude: Double, _ longitude: Double, height: Double? = nil, sun: Double = 24, evening: Bool = false, heading: Double = 0, yaw: Double = 0.75, pitch: Double = 0.10, distance: Double = 74, field: Double = 52, exact: Bool = false) {
            self.name = name; self.body = body; self.latitude = latitude; self.longitude = longitude; self.height = height; self.sun = sun; self.evening = evening; self.heading = heading; self.exact = exact
            rig = CameraRig(preset: .surface, yaw: yaw, pitch: pitch, distance: distance, fieldOfView: field)
        }
        init(_ name: String, _ body: BodyID, _ place: String, height: Double? = nil, sun: Double = 24, evening: Bool = false, heading: Double = 0, yaw: Double = 0.75, pitch: Double = 0.10, distance: Double = 74, field: Double = 52) {
            let l = Landmark.named(place, on: body)!
            self.init(name, body, l.latitude, l.longitude, height: height, sun: sun, evening: evening, heading: heading, yaw: yaw, pitch: pitch, distance: distance, field: field)
        }
    }

    /// The first time after the start when the Sun stands at a height over a place.
    static func time(_ id: BodyID, _ d: Vec3, sun wanted: Double, evening: Bool) -> SimulationTime {
        let body = Catalog.body(id), start = SimulationTime.campaignStart, day = min(body.dayLength, 400 * Astro.day), step = day / 720
        func elevation(_ t: SimulationTime) -> Double { let p = Ephemeris.state(of: id, at: t).position; return 90 - acos(body.orientation(at: t).act(d).dot(-p.normalizedOrZero).clamped(-1, 1)).degrees }
        var best = start, least = Double.infinity, last = elevation(start)
        // Near the poles the wanted Sun may only come in another season.
        for season in 0..<16 where least > 4 {
            let from = start + Double(season) * 1.9 * 365.25 * Astro.day
            last = elevation(from)
            for i in 1...760 {
                let t = from + step * Double(i), e = elevation(t), score = abs(e - wanted) + ((e < last) == evening ? 0 : 30)
                if score < least { least = score; best = t }
                last = e
            }
        }
        return best
    }

    static func simulation(_ s: Shot) -> Simulation { let sim = Simulation(); stage(sim, s); return sim }
    /// Puts a flight into a moment.
    static func stage(_ sim: Simulation, _ s: Shot) {
        var d = Landmark.direction(latitude: s.latitude, longitude: s.longitude)
        sim.setTime(time(s.body, d, sun: s.sun, evening: s.evening))
        if s.height == nil, !s.exact, let g = GroundModel.of(s.body) { d = g.landingSpot(near: d) }
        let point = SurfacePoint(d)
        if let h = s.height { sim.issue(.placeOver(s.body, point, height: h)) } else { sim.issue(.placeOnGround(s.body, point, heading: s.heading)) }
        for _ in 0..<4 { sim.advance(by: 1.0 / 60) }
    }

    /// Entry into the air at orbital speed, and a flight among the ice of Saturn's rings.
    static func entry(_ id: BodyID, altitude: Double) -> Simulation {
        let sim = Simulation()
        sim.place(at: id, altitude: altitude)
        for _ in 0..<4 { sim.advance(by: 1.0 / 60) }
        return sim
    }
    static func rings() -> Simulation {
        let sim = Simulation()
        sim.issue(.placeInRings(.saturn))
        for _ in 0..<4 { sim.advance(by: 1.0 / 60) }
        return sim
    }
    static let flights: [(String, () -> Simulation, CameraRig)] = [
        ("flight-entry-earth", { entry(.earth, altitude: 63) }, CameraRig(preset: .chase, yaw: 0.9, pitch: 0.22, distance: 120)),
        ("flight-entry-mars", { entry(.mars, altitude: 42) }, CameraRig(preset: .chase, yaw: 2.4, pitch: 0.15, distance: 120)),
        ("flight-rings", rings, CameraRig(preset: .chase, yaw: 0.5, pitch: 0.12, distance: 110)),
        ("flight-rings-back", rings, CameraRig(preset: .chase, yaw: 2.3, pitch: -0.06, distance: 110))
    ]

    /// Flights for timing: over hills and through clouds, on the ground, in the rings and on entry.
    static func timed(_ builder: SceneBuilder, size: SIMD2<Float>, options: RenderOptions) -> [(String, (Int) -> RenderScene)] {
        func parked(_ name: String) -> (Int) -> RenderScene {
            let shot = shots.first { $0.name == name }!, sim = simulation(shot)
            return { i in sim.step(realSeconds: 1 / 60); var rig = shot.rig; rig.yaw += Double(i) * 0.003; return builder.flight(sim, rig: rig, size: size, options: options, clock: Double(i) / 60) }
        }
        /// Skims over the ground at a steady speed, so new ground is made in every frame.
        func skim(_ id: BodyID, _ latitude: Double, _ longitude: Double, height: Double, speed: Double) -> (Int) -> RenderScene {
            let sim = Simulation(time: time(id, Landmark.direction(latitude: latitude, longitude: longitude), sun: 24, evening: false)), step = (speed / 60 / Catalog.body(id).radius).degrees
            return { i in
                sim.issue(.placeOver(id, SurfacePoint(latitude: latitude + Double(i) * step, longitude: longitude), height: height)); sim.advance(by: 1.0 / 60)
                return builder.flight(sim, rig: CameraRig(preset: .surface, yaw: 3.0, pitch: 0.10, distance: 90, fieldOfView: 52), size: size, options: options, clock: Double(i) / 60)
            }
        }
        let ringed = rings(), falling = entry(.earth, altitude: 63)
        return [
            ("Landed on the Moon", parked("moon-tranquillity")), ("Landed on Mars", parked("mars-landed")), ("Hovering over the Himalayas", parked("earth-himalaya")), ("Over the clouds of Earth", parked("earth-clouds")),
            ("Under the clouds of Earth", parked("earth-canyon")), ("Over the deck of Jupiter", parked("jupiter-deck")), ("Over Kraken Mare", parked("titan-kraken")),
            ("Low flight over the Moon, 2 km/s", skim(.moon, -48, 348, height: 1.5, speed: 2)), ("Low flight over Mars, 1 km/s", skim(.mars, -16, 292, height: 1.5, speed: 1)), ("Low flight through clouds, 0.5 km/s", skim(.earth, 14, 262, height: 4.6, speed: 0.5)),
            ("Entry over Earth", { i in falling.step(realSeconds: 1 / 60); return builder.flight(falling, rig: CameraRig(preset: .chase, yaw: 0.9 + Double(i) * 0.002, pitch: 0.22, distance: 120), size: size, options: options, clock: Double(i) / 60) }),
            ("Among the ice of Saturn's rings", { i in ringed.step(realSeconds: 1 / 60); return builder.flight(ringed, rig: CameraRig(preset: .chase, yaw: 0.5 + Double(i) * 0.003, pitch: 0.12, distance: 110), size: size, options: options, clock: Double(i) / 60) })
        ]
    }

    static let shots: [Shot] = [
        Shot("moon-tranquillity", .moon, "Tranquility Base", sun: 14, yaw: 2.4),
        Shot("moon-tycho", .moon, -43.31, 348.78, height: 8, sun: 22, yaw: 3.0, pitch: 0.16, distance: 110),
        Shot("mars-valles", .mars, "Valles Marineris", height: 3, sun: 20, yaw: 1.4, pitch: 0.12, distance: 90),
        Shot("mars-landed", .mars, -9.5, 292, sun: 18, evening: true, yaw: 0.9),
        Shot("earth-himalaya", .earth, 27.7, 86.72, height: 1.6, sun: 26, yaw: 2.6, distance: 90),
        Shot("earth-canyon", .earth, 36.2, 247.9, height: 0.45, sun: 25, yaw: 2.0, pitch: 0.2, distance: 90),
        Shot("earth-clouds", .earth, 14, 262, height: 9, sun: 20, yaw: 2.6, pitch: 0.16, distance: 95),
        Shot("earth-sunset", .earth, 24.5, 278, height: 3.0, sun: 3, evening: true, yaw: -1.25, pitch: 0.05, distance: 95),
        Shot("earth-night", .earth, 30.2, 31.2, height: 14, sun: -22, evening: true, yaw: 0.4, pitch: 0.32, distance: 100),
        Shot("mars-sunset", .mars, -5.2, 137.6, sun: 3.0, evening: true, yaw: -1.35),
        Shot("mars-walls", .mars, -13.0, 296.5, height: 1.5, sun: 24, yaw: 3.4, pitch: 0.06, distance: 95),
        Shot("mars-walls2", .mars, -10.9, 288.5, height: 2.0, sun: 24, yaw: 0.2, pitch: 0.06, distance: 95),
        Shot("mars-olympus", .mars, 21.8, 225.0, height: 2.5, sun: 26, yaw: 2.9, pitch: 0.06, distance: 95),
        Shot("venus", .venus, 65, 3, height: 2, sun: 40, yaw: 1.0),
        Shot("jupiter-deck", .jupiter, 9, 40, height: 62, sun: 18, yaw: 2.6, pitch: 0.10, distance: 100),
        Shot("saturn-deck", .saturn, 28, 40, height: 105, sun: 20, yaw: 2.4, pitch: 0.02, distance: 100),
        Shot("neptune-deck", .neptune, -10, 40, height: 40, sun: 25, yaw: 2.6, distance: 100),
        Shot("titan-kraken", .titan, "Kraken Mare", height: 1, sun: 20, yaw: 1.0),
        Shot("europa-landed", .europa, 10, 90, sun: 16, yaw: 1.0),
        Shot("enceladus", .enceladus, -80, 30, height: 4, sun: 12, yaw: 0.4, distance: 90)
    ]
}
