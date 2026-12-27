import Foundation
import HelioraCore
import HelioraMetal
import HelioraUI
import simd

/// Moments that show how the ship, the worlds and the gas around them are lit. Every one is a real flight, set up by commands, or a true view of a world on a date.
enum CinemaStages {
    /// The ship over a world, with the Sun at an angle from the zenith, and a camera beside it.
    struct Shot {
        var name: String, body: BodyID, altitude: Double, sun: Double
        /// Nose against the direction of flight: turn to the left and up, then roll, in degrees.
        var heading = SIMD3<Double>(0, 0, 0)
        /// Camera from the ship: along the flight, to the left and up, then the distance in metres and the field of view.
        var from: SIMD3<Double>, distance = 105.0, field = 40.0
        /// Where the picture is aimed: metres along, left and up from the ship.
        var aim = SIMD3<Double>(0, 0, 0)
        var throttle = 0.0, input = FlightInput()
    }
    static let shots: [Shot] = [
        Shot(name: "ship-earthshine", body: .earth, altitude: 620, sun: 52, heading: [16, 4, -8], from: [-0.46, -0.78, 0.40], distance: 118, aim: [-14, 0, -6], throttle: 1),
        Shot(name: "ship-earthshine-belly", body: .earth, altitude: 520, sun: 36, heading: [-24, 14, 10], from: [0.42, -0.66, -0.62], distance: 92, field: 42),
        Shot(name: "ship-mars-fill", body: .mars, altitude: 420, sun: 58, heading: [24, 6, 14], from: [0.62, -0.70, 0.30], distance: 96, field: 44, aim: [0, 0, -8]),
        Shot(name: "ship-jupiter-glow", body: .jupiter, altitude: 9_000, sun: 60, heading: [-22, 8, 16], from: [0.52, 0.76, 0.24], distance: 98, field: 46, aim: [0, 0, -8]),
        Shot(name: "ship-moonlight", body: .moon, altitude: 130, sun: 63, heading: [30, 4, -12], from: [0.50, 0.80, 0.34], distance: 92, field: 48, aim: [0, 0, -10]),
        Shot(name: "ship-rcs", body: .earth, altitude: 1100, sun: 68, heading: [-28, 8, 12], from: [0.74, 0.58, 0.42], distance: 88, field: 44, input: FlightInput(rotation: [0.9, 0.5, -0.9], translation: [-0.4, 0, 0.5])),
        Shot(name: "ship-plume", body: .earth, altitude: 420, sun: 78, heading: [4, 3, -6], from: [-0.20, 0.96, 0.20], distance: 128, field: 40, aim: [-34, 0, -6], throttle: 1),
        Shot(name: "ship-night-drive", body: .earth, altitude: 480, sun: 128, heading: [-14, 5, 10], from: [-0.74, 0.55, 0.42], distance: 120, field: 46, aim: [-18, 0, -12], throttle: 0.8)
    ]

    /// Flies the shot and returns its camera.
    static func stage(_ sim: Simulation, _ s: Shot) -> CameraPose {
        let sun = -sim.ephemeris[s.body].position.normalizedOrZero, pole = Catalog.body(s.body).pole, along0 = sun.cross(pole).normalizedOrZero * -1, a = s.sun.radians
        let up = (sun * cos(a) + along0 * sin(a)).normalizedOrZero, r = Catalog.body(s.body).radius + s.altitude, along = (pole - up * pole.dot(up)).normalizedOrZero, left = up.cross(along)
        sim.issue(.placeInOrbit(s.body, StateVector(position: up * r, velocity: along * sqrt(Catalog.body(s.body).mu / r))))
        let h = s.heading.x.radians, p = s.heading.y.radians, nose = (along * cos(h) + left * sin(h)) * cos(p) + up * sin(p)
        sim.issue(.hold(.free))
        sim.setAttitude(simd_quatd(angle: s.heading.z.radians, axis: simd_double3(nose.x, nose.y, nose.z)) * simd_quatd.looking(along: nose, up: up))
        sim.issue(.throttle(s.throttle)); sim.issue(.steer(s.input))
        for _ in 0..<4 { sim.advance(by: 1.0 / 60) }
        func turn(_ v: SIMD3<Double>) -> Vec3 { along * v.x + left * v.y + up * v.z }
        let out = turn(s.from).normalizedOrZero, target = sim.shipState.position + turn(s.aim) * 0.001
        return CameraPose(position: target + out * (s.distance / 1000), forward: -out, up: up, fieldOfView: s.field, near: 0.002)
    }

    /// Plain views of worlds: a body, the angle between the Sun and the camera, the height over the equator, and the distance.
    static func worlds(_ b: SceneBuilder, size: SIMD2<Float>, options: RenderOptions) -> [(String, (Double) -> RenderScene)] {
        let start = SimulationTime.campaignStart
        func view(_ name: String, _ id: BodyID, _ phase: Double, _ tilt: Double, fill: Double = 0.82, days: Double = 0, hours: Double = 0) -> (String, (Double) -> RenderScene) {
            (name, { b.closeUp(id, at: start + days * 86400 + hours * 3600, phase: phase, tilt: tilt, fill: fill, size: size, options: options, clock: 40 + $0) })
        }
        /// Close over the ground, looking across it towards the horizon.
        func low(_ name: String, _ id: BodyID, _ phase: Double, _ tilt: Double, height: Double, ahead: Double, field: Double = 44, hours: Double = 0) -> (String, (Double) -> RenderScene) {
            (name, { t in
                let time = start + hours * 3600, body = Catalog.body(id), r = body.radius
                // The camera looks at a place on the ground ahead of it, towards the darker side.
                let here = EphemerisSnapshot(time: time)[id].position, sun = (-here).normalizedOrZero, pole = body.orientation(at: time).act([0, 0, 1]), side = pole.cross(sun).normalizedOrZero, high = sun.cross(side)
                func place(_ a: Double, _ c: Double) -> Vec3 { (sun * cos(a.radians) + side * sin(a.radians)) * cos(c.radians) + high * sin(c.radians) }
                return b.closeUp(id, at: time, phase: phase, tilt: tilt, distance: r * (1 + height), aim: place(phase + ahead, tilt + ahead * 0.18) * r, size: size, options: options, clock: 40 + t, fieldOfView: field, level: true)
            })
        }
        return [
            view("world-earth-day", .earth, 38, 14, hours: 9), view("world-earth-terminator", .earth, 96, 18, hours: 3), low("world-earth-glint", .earth, 82, 6, height: 0.16, ahead: -24, hours: 15), low("world-earth-clouds", .earth, 60, -22, height: 0.13, ahead: 12, hours: 13),
            low("world-earth-dusk", .earth, 78, 22, height: 0.10, ahead: 22, hours: 6), view("world-earth-night-aurora", .earth, 152, 34, fill: 0.86, days: 190, hours: 4),
            view("world-saturn", .saturn, 42, 17, fill: 0.88), view("world-saturn-backlit", .saturn, 156, 11, fill: 0.88), view("world-saturn-ring-shadow", .saturn, 40, -32, fill: 1.5), view("world-jupiter-rings", .jupiter, 173, 2.6, fill: 0.62), view("world-jupiter-aurora", .jupiter, 128, 34, fill: 0.86),
            low("world-moon-relief", .moon, 62, -28, height: 0.16, ahead: 18), low("world-mars-relief", .mars, 58, -8, height: 0.12, ahead: 14, hours: 7), low("world-mercury-relief", .mercury, 64, 12, height: 0.14, ahead: 18), low("world-europa-relief", .europa, 60, 10, height: 0.75, ahead: 24), low("world-ganymede-relief", .ganymede, 62, -14, height: 0.14, ahead: 16),
            view("world-mars", .mars, 52, 10), view("world-moon", .moon, 72, -12), view("world-venus", .venus, 80, 8), view("world-titan", .titan, 100, 8)
        ]
    }

    static func entry(_ id: BodyID) -> (Simulation, CameraRig) {
        (SurfaceScenes.entry(id, altitude: id == .mars ? 42 : 63), id == .mars ? CameraRig(preset: .chase, yaw: 2.4, pitch: 0.15, distance: 120) : CameraRig(preset: .chase, yaw: 0.9, pitch: 0.22, distance: 120))
    }

    /// Everything here as moving pictures: the ship flies on and the camera swings a little.
    static func scenes(_ b: SceneBuilder, size: SIMD2<Float>, options: RenderOptions, only: String? = nil) -> [(String, () -> (Double) -> RenderScene)] {
        var o = options
        o.showNavigation = false; o.showMarkers = false; o.showOrbits = false; o.showStations = false; o.showSwarm = false
        let ships = shots.map { s -> (String, () -> (Double) -> RenderScene) in
            (s.name, {
                let sim = Simulation(), first = stage(sim, s), rest = first.position - sim.shipState.position
                var last = 0.0
                return { t in
                    if t > last { sim.issue(.steer(s.input)); sim.step(realSeconds: t - last); last = t }
                    var pose = first
                    let axis = pose.up, q = simd_quatd(angle: 0.12 * sin(t * 0.5), axis: simd_double3(axis.x, axis.y, axis.z))
                    pose.position = sim.shipState.position + q.act(rest); pose = CameraPose(position: pose.position, forward: q.act(first.forward), up: first.up, fieldOfView: s.field, near: 0.002)
                    return b.flight(sim, rig: .flight(.orbit), pose: pose, size: size, options: o, clock: 40 + t)
                }
            })
        }
        let falls = [BodyID.earth, .mars].map { id -> (String, () -> (Double) -> RenderScene) in
            ("entry-\(id.rawValue)", {
                let (sim, rig) = entry(id)
                var last = 0.0
                return { t in
                    if t > last { sim.step(realSeconds: t - last); last = t }
                    return b.flight(sim, rig: rig, size: size, options: o, clock: 40 + t)
                }
            })
        }
        // The whole trail, from far behind and to one side.
        let trail = ("entry-trail", { () -> (Double) -> RenderScene in
            let (sim, _) = entry(.earth)
            var last = 0.0
            return { t in
                if t > last { sim.step(realSeconds: t - last); last = t }
                let up = (sim.shipState.position - sim.ephemeris[.earth].position).normalizedOrZero, on = sim.ship.local.velocity.normalizedOrZero, left = up.cross(on).normalizedOrZero
                let target = sim.shipState.position - on * 0.17, out = (left * 0.80 + up * 0.26 + on * 0.55).normalizedOrZero
                return b.flight(sim, rig: .flight(.orbit), pose: CameraPose(position: target + out * 0.46, forward: -out, up: up, fieldOfView: 46, near: 0.002), size: size, options: o, clock: 40 + t)
            }
        })
        return (ships + falls + [trail] + worlds(b, size: size, options: o).map { w in (w.0, { w.1 }) }).filter { only == nil || ("cinema-" + $0.0).contains(only!) }
    }
}
