import Foundation
import HelioraCore
import HelioraMetal
import HelioraUI
import simd

/// Moments of voyages, docking and probes for pictures, timing and the self check. Each one is reached by the commands a crew would use.
enum VoyageStages {
    static func settle(_ sim: Simulation, _ seconds: Double = 0.1) { for _ in 0..<max(1, Int(seconds * 60)) { sim.advance(by: 1.0 / 60) } }

    /// The ship near a station's port, in line with it.
    static func station(_ id: StationID, distance: Double) -> Simulation { let sim = Simulation(); approach(sim, id, distance: distance); return sim }
    static func approach(_ sim: Simulation, _ id: StationID, distance: Double = 0.09) {
        // The station stands in daylight, a little after its sunrise.
        let body = Catalog.body(id.station.body)
        var best = (time: sim.time, score: -Double.infinity)
        for i in 0..<240 {
            let t = sim.time + id.station.period * Double(i) / 120, sun = -Ephemeris.state(of: body.id, at: t).position.normalizedOrZero, local = id.station.local(at: t), up = local.position.normalizedOrZero
            let score = up.dot(sun) + 0.35 * local.velocity.normalizedOrZero.dot(sun)
            if up.dot(sun) < 0.75, score > best.score { best = (t, score) }
        }
        sim.setTime(best.time)
        sim.issue(.placeAtStation(id, distance: distance))
        settle(sim)
    }
    static func docked(_ id: StationID) -> Simulation { let sim = Simulation(); dock(sim, id); return sim }
    static func dock(_ sim: Simulation, _ id: StationID) {
        approach(sim, id, distance: 0.06)
        sim.issue(.dock(true))
        for _ in 0..<60 * 600 where sim.docking?.phase != .hard { sim.advance(by: 1.0 / 60) }
    }
    /// A burn on the board that lifts and tilts the orbit.
    static func burn() -> Simulation { let sim = Simulation(); burn(sim); return sim }
    static func burn(_ sim: Simulation) {
        sim.issue(.plan(ManeuverNode(time: sim.time + 1500, prograde: 1.35, normal: 0.9, radial: 0.35)))
        settle(sim)
    }
    /// Two probes out: a slow one near the ship and a fast one ahead.
    static func releaseProbes(_ sim: Simulation) {
        sim.issue(.launchProbe(.prograde, speed: 1.2)); settle(sim, 8)
        sim.issue(.launchProbe(.normal, speed: 0)); settle(sim, 6)
        sim.issue(.selectProbe(2))
    }
    /// The last probe in front, with the ship behind it.
    static func besideProbe(_ sim: Simulation) -> CameraPose {
        let p = sim.fleet!.probes.last!.free.state(in: sim.ephemeris).position, away = (p - sim.shipState.position).normalizedOrZero, up = sim.ship.attitude.act([0, 0, 1]), side = away.cross(sim.ship.attitude.act([1, 0, 0])).normalizedOrZero
        return CameraPose(position: p + away * 0.010 + side * 0.004 + up * 0.002, forward: -away - side * 0.26 - up * 0.15, up: up, fieldOfView: 52, near: 0.001)
    }
    /// Beside a station, in its own axes: x out of the port, y to the left, z away from the planet.
    static func beside(_ sim: Simulation, _ id: StationID, _ out: Vec3, field: Double = 40) -> CameraPose {
        let q = id.station.attitude(at: sim.time), at = sim.ephemeris[id.station.body].position + id.station.local(at: sim.time).position
        return CameraPose(position: at + q.act(out), forward: q.act(Vec3(-0.004, 0, 0) - out), up: q.act([0, 0, 1]), fieldOfView: field, near: 0.002)
    }

    /// Flies a planned trip with the skips a crew would use, until a test says stop or the ship arrives.
    static func fly(_ sim: Simulation, _ plan: VoyagePlan, until stop: (Simulation) -> Bool = { _ in false }) -> Bool {
        guard sim.issue(.fly(plan, skipWait: true)).isApplied else { return false }
        for i in 0..<400_000 {
            if sim.voyage == nil { return sim.lastVoyage?.voyage.plan == plan }
            if stop(sim) { return true }
            if i % 30 == 0, sim.voyage?.isBurning == false { sim.issue(.skipCoast) }
            if sim.requestedWarp < 1000 { sim.issue(.warp(1000)) }
            sim.step(realSeconds: 1.0 / 60)
        }
        return false
    }
    /// On the way to Mercury, with Venus near.
    static func passVenus(_ sim: Simulation) {
        guard let tour = GravityAssist.best(GravityAssist.routes[3], after: sim.time, parking: sim.ship.local.position.length) else { return }
        _ = fly(sim, tour.plan) { $0.ship.reference == .venus && $0.altitude < 60_000 }
        sim.issue(.warp(1)); settle(sim)
    }

    /// The 1.4.0 views in motion, for timing.
    static func timed(_ b: SceneBuilder, size: SIMD2<Float>, options o: RenderOptions) -> [(String, () -> (Int) -> RenderScene)] {
        func fly(_ make: @escaping () -> Simulation, _ rig: CameraRig, turns: Double = 0) -> () -> (Int) -> RenderScene {
            { let sim = make(); return { i in
                sim.step(realSeconds: 1 / 60)
                var r = rig; r.yaw += Double(i) * 0.004
                b.groundTrackTurns = turns; defer { b.groundTrackTurns = 0 }
                return b.flight(sim, rig: r, size: size, options: o, clock: Double(i) / 60)
            } }
        }
        func near(_ id: StationID) -> () -> (Int) -> RenderScene {
            { let sim = station(id, distance: 0.09); sim.issue(.dock(true)); return { i in
                sim.step(realSeconds: 1 / 60)
                return b.flight(sim, rig: .flight(.chase), pose: beside(sim, id, [0.11 + 0.02 * sin(Double(i) * 0.01), 0.10, 0.045], field: 46), size: size, options: o, clock: Double(i) / 60)
            } }
        }
        let sky = Simulation(), orrery = CameraRig(preset: .orbit, yaw: -1.9, pitch: 1.02, distance: 70, fieldOfView: 24)
        return [
            ("Burn handles, pulled in every frame", {
                let sim = burn(), rig = b.mapRig(for: sim), n = sim.node!
                return { i in sim.issue(.plan(NodeHandle.prograde.pull(n, by: 0.5 * sin(Double(i) * 0.05)))); sim.step(realSeconds: 1 / 60); return b.flight(sim, rig: rig, size: size, options: o, clock: Double(i) / 60) }
            }),
            ("Orbit map with a 12-turn ground track", fly({ Simulation() }, CameraRig(preset: .map, yaw: -0.9, pitch: 0.45, distance: 230), turns: 12)),
            ("Porkchop transfer in the orrery", {
                let plan = Porkchop.window(from: .earth, to: .mars, after: sky.time).bestPlan!
                return { i in var r = orrery; r.yaw += Double(i) * 0.002; return b.orrery(sky, rig: r, focus: .sol, voyage: plan, size: size, options: o, clock: Double(i) / 60) }
            }),
            ("Gravity assist in the orrery", {
                let plan = GravityAssist.best(GravityAssist.routes[3], after: sky.time)!.plan
                return { i in var r = orrery; r.yaw += Double(i) * 0.002; return b.orrery(sky, rig: r, focus: .sol, voyage: plan, size: size, options: o, clock: Double(i) / 60) }
            }),
            ("Passing Venus on an assist", fly({ let s = Simulation(); passVenus(s); return s }, .flight(.planet))),
            ("Docking at Meridian Orbital Dock", near(.meridianDock)), ("Docking at Selene Gateway", near(.seleneGateway)), ("Docking at Ares Spire", near(.aresSpire)),
            ("Eight probes out", fly({ let s = Simulation(); for _ in 0..<8 { s.issue(.launchProbe(.normal, speed: 0.001)); settle(s, 0.5) }; return s }, .flight(.chase)))
        ]
    }

    static func scenes(_ b: SceneBuilder, size: SIMD2<Float>, options o: RenderOptions, only: String?) -> [(String, () -> (Double) -> RenderScene)] {
        func flight(_ make: @escaping () -> Simulation, _ rig: CameraRig, pose: ((Simulation) -> CameraPose)? = nil, track: Double = 0) -> () -> (Double) -> RenderScene {
            { let sim = make(); return { t in
                sim.step(realSeconds: 1 / 60)
                var r = rig; r.yaw += t * 0.05
                b.groundTrackTurns = track; defer { b.groundTrackTurns = 0 }
                return b.flight(sim, rig: r, pose: pose?(sim), size: size, options: o, clock: 40 + t)
            } }
        }
        func beside(_ id: StationID, _ out: Vec3) -> (Simulation) -> CameraPose { { VoyageStages.beside($0, id, out) } }
        return [
            ("astro-dock-earth", flight({ station(.meridianDock, distance: 0.14) }, .flight(.chase), pose: beside(.meridianDock, [0.16, 0.13, 0.07]))),
            ("astro-dock-moon", flight({ station(.seleneGateway, distance: 0.10) }, .flight(.chase), pose: beside(.seleneGateway, [0.13, 0.12, 0.06]))),
            ("astro-dock-mars", flight({ station(.aresSpire, distance: 0.12) }, .flight(.chase), pose: beside(.aresSpire, [0.16, 0.19, 0.05]))),
            ("astro-docked", flight({ docked(.meridianDock) }, .flight(.chase), pose: beside(.meridianDock, [0.075, 0.075, 0.035]))),
            ("astro-dock-chase", flight({ station(.meridianDock, distance: 0.10) }, .flight(.chase))),
            ("astro-dock-cockpit", flight({ station(.meridianDock, distance: 0.10) }, .flight(.cockpit))),
            ("astro-map-burn", flight(burn, b.mapRig(for: burn()))),
            ("astro-map-track", flight({ let s = Simulation(); settle(s); return s }, CameraRig(preset: .map, yaw: -0.9, pitch: 0.45, distance: 230), track: 3)),
            ("astro-probe", flight({ let s = Simulation(); releaseProbes(s); return s }, .flight(.chase), pose: besideProbe))
        ].filter { only == nil || $0.0.contains(only!) }
    }
}
