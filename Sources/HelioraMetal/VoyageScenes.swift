import Foundation
import HelioraCore
import simd

/// Stations, probes, planned burns and voyages in both 3D views.
extension SceneBuilder {
    static let voyageColor: SIMD3<Float> = [0.42, 1.05, 0.62], probeColor: SIMD3<Float> = [1.05, 0.74, 1.25], stationColor: SIMD3<Float> = [0.62, 0.95, 1.25]

    // MARK: Map camera

    /// Looks at the whole orbit from outside. A distance of 100 stands one orbit's size away.
    static func mapPose(_ rig: CameraRig, simulation sim: Simulation) -> CameraPose {
        let center = sim.ephemeris[sim.ship.reference].position, body = Catalog.body(sim.ship.reference), el = sim.orbit, r = sim.ship.local.position.length
        let span = max(el.isBound ? min(el.apoapsis, r * 12) : r * 1.8, body.radius * 1.25)
        let out = Vec3(cos(rig.pitch) * cos(rig.yaw), cos(rig.pitch) * sin(rig.yaw), sin(rig.pitch)), arm = max(span * rig.distance / 100, body.radius * 1.3)
        return CameraPose(position: center + out * arm, forward: -out, up: [0, 0, 1], fieldOfView: rig.fieldOfView, near: max(0.002, body.radius * 1e-4))
    }

    /// A map camera that faces the planned burn, or the ship, with the whole path in view.
    public func mapRig(for sim: Simulation) -> CameraRig {
        var rig = CameraRig.flight(.map)
        let to = sim.node.map { sim.stateAtNode($0).position } ?? sim.ship.local.position, d = to.normalizedOrZero
        rig.yaw = atan2(d.y, d.x) - 0.95
        rig.pitch = (0.45 + asin(d.z.clamped(-1, 1)) * 0.6).clamped(-1.2, 1.2)
        if let f = forecast(for: sim) {
            let el = sim.orbit, span = max(el.isBound ? el.apoapsis : sim.ship.local.position.length * 1.8, Catalog.body(sim.ship.reference).radius * 1.25), far = f.path.map(\.length).max() ?? span
            rig.distance = (290 * (0.5 + 0.5 * far / span)).clamped(290, 900)
        }
        return rig
    }

    // MARK: Planned burns

    /// The burn on the board, flown ahead of time. It is worked out again when the plan or the orbit changes.
    public func forecast(for sim: Simulation) -> NodeForecast? {
        guard let n = sim.node else { lastForecast = nil; return nil }
        let at = sim.stateAtNode(n).position
        if let f = lastForecast, f.node == n, f.after.body == sim.ship.reference, f.perturbations == sim.perturbations, (f.state.position - at).length < at.length * 2e-4, abs(f.propellant - sim.ship.propellant) < 1 { return f.forecast }
        let f = sim.forecast(n)
        lastForecast = KeptForecast(node: n, state: sim.stateAtNode(n), after: f.after, propellant: sim.ship.propellant, perturbations: sim.perturbations, forecast: f)
        return f
    }

    static func handleColor(_ h: NodeHandle) -> SIMD3<Float> {
        switch h {
        case .prograde, .retrograde: [0.95, 0.86, 0.12]
        case .normal, .antinormal: [0.92, 0.25, 1.0]
        case .radialOut, .radialIn: [0.10, 0.78, 1.0]
        case .time: [1.0, 0.62, 0.22]
        }
    }

    func addBurn(_ sim: Simulation, camera: Vec3, aspect: Double, scale: Float, to scene: inout RenderScene) {
        guard let f = forecast(for: sim) else { return }
        let origin = sim.ephemeris[sim.ship.reference].position - camera, at = origin + f.state.position, pose = scene.pose
        polyline(f.path.map { origin + $0 }, alpha: { _ in 0.95 }, color: f.hits ? [1.35, 0.32, 0.20] : [1.15, 0.72, 0.20], width: 2.2, dash: 110, scale: scale, to: &scene)
        let away = at.dot(pose.forward)
        guard away > pose.near, let node = pose.project(at, aspect: aspect) else { return }
        // The handles keep their size on the screen.
        let size = away * tan(pose.fieldOfView.radians / 2) * 2 * 0.135
        scene.sprites.append(SpriteInstance(position: SIMD4(at.float, 15 * scale), color: SIMD4(SceneBuilder.handleColor(.time) * (activeHandle == .time ? 2.4 : 1.5), 1)))
        scene.screenHandles.append(ScreenHandle(handle: .time, point: node, along: .zero))
        for h in NodeHandle.arrows {
            let d = h.direction(in: f.state), hot = activeHandle == h
            scene.handles.append(HandleInstance(at: SIMD4(at.float, Float(size * (hot ? 1.12 : 1))), along: SIMD4(d.float, Float(size * 0.075)), color: SIMD4(SceneBuilder.handleColor(h), hot ? 1 : 0)))
            guard let tip = pose.project(at + d * size, aspect: aspect), let grip = pose.project(at + d * size * 0.84, aspect: aspect) else { continue }
            scene.screenHandles.append(ScreenHandle(handle: h, point: grip, along: SIMD2((tip.x - node.x) * aspect, tip.y - node.y)))
        }
        guard scene.options.showMarkers else { return }
        scene.labels.append(SceneLabel(id: "node", text: f.node.deltaV > 0 ? "Burn \(Readout.speed(f.node.deltaV))" : "Pull an arrow", point: node, offset: 0.150, style: .node, body: nil))
        if f.hits, let last = f.path.last, let p = pose.project(origin + last, aspect: aspect) { scene.labels.append(SceneLabel(id: "impact", text: "Impact", point: p, offset: 0.014, style: .hostile, body: nil)) }
        for (name, nu, height) in [("New Pe", 0.0, f.after.periapsisAltitude), ("New Ap", Double.pi, f.after.apoapsisAltitude)] where f.node.deltaV > 0 && height.isFinite && height > 0 {
            let p = origin + f.after.elements.position(atTrueAnomaly: nu)
            scene.sprites.append(SpriteInstance(position: SIMD4(p.float, 6 * scale), color: SIMD4(1.2, 0.8, 0.3, 3)))
            // An end of the orbit beside the burn would write over its arrows. The card has its height.
            if !isCovered(p, sim.ephemeris, camera: camera, except: nil), let s = pose.project(p, aspect: aspect), hypot((s.x - node.x) * aspect, s.y - node.y) > 0.16 { scene.labels.append(SceneLabel(id: name, text: "\(name) \(Readout.distance(height))", point: s, offset: -0.014, style: .node, body: nil)) }
        }
    }

    /// The ship and its place on the map, where the hull itself is far too small to see.
    func addMapMarks(_ sim: Simulation, camera: Vec3, aspect: Double, scale: Float, to scene: inout RenderScene) {
        let ship = sim.shipState.position - camera
        scene.sprites.append(SpriteInstance(position: SIMD4(ship.float, 12 * scale), color: SIMD4(0.55, 1.3, 1.9, 1)))
        if scene.options.showMarkers, !isCovered(ship, sim.ephemeris, camera: camera, except: nil), let s = scene.pose.project(ship, aspect: aspect) { scene.labels.append(SceneLabel(id: "ship", text: "ISV Meridian", point: s, offset: 0.016, style: .ship, body: nil)) }
        if groundTrackTurns > 0, sim.ship.reference != .sol { addGroundTrack(sim, camera: camera, scale: scale, to: &scene) }
    }

    /// The path of the point under the ship, drawn on the surface. It fades into the past and glows ahead.
    func addGroundTrack(_ sim: Simulation, camera: Vec3, scale: Float, to scene: inout RenderScene) {
        let id = sim.ship.reference, body = Catalog.body(id), origin = sim.ephemeris[id].position - camera, turn = body.orientation(at: sim.time), before = 0.5
        // The path hardly moves in a few seconds, so it is kept until the ship has gone on a little or its orbit has changed.
        let el = sim.orbit, shape = SIMD4(el.semiMajorAxis, el.eccentricity, el.inclination, el.ascendingNode)
        if let k = keptTrack, k.body == id, k.turns == groundTrackTurns, abs(sim.time - k.time) < el.period / 2500, simd_reduce_max(simd_abs(k.shape - shape) / simd_max(simd_abs(shape), SIMD4(repeating: 0.01))) < 1e-5 {} else {
            keptTrack = KeptTrack(body: id, turns: groundTrackTurns, time: sim.time, shape: shape, points: GroundTrack.trace(sim.ship.local, around: id, at: sim.time, turns: groundTrackTurns, before: before, samplesPerTurn: el.eccentricity > 0.3 ? 480 : 150, oblate: sim.perturbations.oblateness))
        }
        let track = keptTrack!.points, n = Double(track.count)
        let now = before / (before + groundTrackTurns) * n
        polyline(track.map { origin + turn.act($0.direction) * body.figure.radius($0.direction) * 1.004 }, alpha: { i in Double(i) < now ? Float(0.12 + 0.35 * Double(i) / now) : Float(0.95 - 0.55 * (Double(i) - now) / (n - now)) }, color: [1.05, 0.90, 0.30], width: 1.9, scale: scale, to: &scene)
        let here = GroundTrack.point(sim.ship.local.position, over: body, at: sim.time).direction, spot = origin + turn.act(here) * body.figure.radius(here) * 1.004
        scene.sprites.append(SpriteInstance(position: SIMD4(spot.float, 9 * scale), color: SIMD4(1.5, 1.25, 0.4, 3)))
        polyline([spot, sim.shipState.position - camera], alpha: { _ in 0.5 }, color: [0.9, 0.8, 0.35], width: 1, scale: scale, to: &scene)
    }

    // MARK: Stations and probes

    static func structure(_ mesh: StructureDraw.Mesh, at p: Vec3, attitude q: simd_quatd, sun: Vec3, share: Double, planet: Vec3, radius: Double, tint: SIMD3<Float>, turn: Double, clock: Double, shadow: Bool) -> StructureDraw {
        let m: Float = 0.001, x = q.act([1, 0, 0]).float, y = q.act([0, 1, 0]).float, z = q.act([0, 0, 1]).float
        var u = StructureUniforms()
        u.matrix = simd_float4x4(columns: (SIMD4(x * m, 0), SIMD4(y * m, 0), SIMD4(z * m, 0), SIMD4(p.float, 1)))
        // Everything within 125 m of a point near the middle of the station fits in the shadow map.
        let f = -simd_normalize(q.inverse.act(sun).float), r = simd_normalize(simd_cross(f, abs(f.z) < 0.9 ? [0, 0, 1] : [1, 0, 0])), up = simd_cross(r, f), k: Float = 1 / 125, c = SIMD3<Float>(-14, 0, -10)
        u.shadow = simd_float4x4(columns: (SIMD4(r.x * k, up.x * k, f.x * k / 2, 0), SIMD4(r.y * k, up.y * k, f.y * k / 2, 0), SIMD4(r.z * k, up.z * k, f.z * k / 2, 0), SIMD4(-simd_dot(r, c) * k, -simd_dot(up, c) * k, 0.5 - simd_dot(f, c) * k / 2, 1)))
        let to = planet.normalizedOrZero
        u.sun = SIMD4(sun.float, Float(share)); u.planetLight = SIMD4(to.float, Float(min(1, pow(radius / max(planet.length, radius), 2))))
        u.planetColor = SIMD4(tint * Float(max(0.06, (1 - to.dot(sun)) / 2)), 0); u.info = SIMD4(Float(turn.truncatingRemainder(dividingBy: 2 * .pi)), Float(clock.truncatingRemainder(dividingBy: 4096)), shadow ? 1 : 0, 1)
        return StructureDraw(mesh: mesh, uniforms: u)
    }

    func addStations(_ sim: Simulation, camera: Vec3, aspect: Double, isMap: Bool, scale: Float, clock: Double, to scene: inout RenderScene) {
        guard scene.options.showStations else { return }
        let eph = sim.ephemeris, home = sim.ship.reference
        for st in Station.table {
            let local = st.local(at: sim.time), at = eph[st.body].position + local.position, p = at - camera, chosen = sim.docking?.station == st.id || sim.voyage?.plan.station == st.id, range = (at - sim.shipState.position).length
            let isNear = p.length < 90
            if isNear {
                let light = Eclipse.sunlight(at: at, in: eph)
                let meshKind: StructureDraw.Mesh
                if st.id == sim.stationAssembly.station {
                    let sig = sim.stationAssembly.meshSignature
                    scene.dynamicMeshes[sig] = StationMesh.buildModular(sim.stationAssembly)
                    meshKind = .modularStation(sig)
                } else {
                    meshKind = .station(st.id)
                }
                scene.structures.append(SceneBuilder.structure(meshKind, at: p, attitude: st.attitude(at: sim.time), sun: (-at).normalizedOrZero, share: light.view.share, planet: -local.position, radius: Catalog.body(st.body).radius, tint: BodyAppearance.of(st.body).tint, turn: clock * st.spinRate, clock: clock, shadow: p.length < 4))
            }
            guard chosen || home == st.body else { continue }
            if isMap || (chosen && home == st.body && !sim.isDocked && range > 40) {
                let x = local.position, y = st.normal.cross(x), o = eph[st.body].position - camera
                polyline((0...160).map { let a = Double($0) / 160 * 2 * .pi; return o + x * cos(a) + y * sin(a) }, alpha: { _ in chosen ? 0.75 : 0.35 }, color: SceneBuilder.stationColor * 0.6, width: chosen ? 1.6 : 1.1, scale: scale, to: &scene)
            }
            guard scene.options.showMarkers, !sim.isDocked, scene.options.showNavigation || isMap, chosen || isMap || range < 3000, !isCovered(p, eph, camera: camera, except: nil) else { continue }
            // Close to the station the crew has the real thing in view.
            if range > 2 || isMap { scene.sprites.append(SpriteInstance(position: SIMD4(p.float, (chosen ? 13 : 8) * scale), color: SIMD4(SceneBuilder.stationColor * (chosen ? 1.35 : 0.8), 1))) }
            if isMap ? chosen || sim.node == nil : range > 0.4, let s = scene.pose.project(p, aspect: aspect) { scene.labels.append(SceneLabel(id: st.id.rawValue, text: isMap ? st.name : "\(st.name) · \(Readout.distance(range))", point: s, offset: range < 6 && !isMap ? -0.05 : 0.014, style: .station, body: nil)) }
        }
        // The ring on the nose comes out for docking.
        scene.showsNoseRing = scene.showsShip && sim.docking != nil
    }

    func addProbes(_ sim: Simulation, camera: Vec3, aspect: Double, isMap: Bool, scale: Float, clock: Double, to scene: inout RenderScene) {
        guard let fleet = sim.fleet else { return }
        let eph = sim.ephemeris
        for probe in fleet.probes where probe.isActive {
            let state = probe.free.state(in: eph), at = state.position, p = at - camera, chosen = fleet.selected == probe.id, range = (at - sim.shipState.position).length, home = probe.free.reference, body = Catalog.body(home)
            if p.length < 4 {
                // The nose points along the flight path, with the dish forward.
                let x = probe.free.local.velocity.normalizedOrZero, y = x.anyPerpendicular, z = x.cross(y), q = simd_quatd(simd_double3x3(columns: (x, y, z)))
                scene.structures.append(SceneBuilder.structure(.probe, at: p, attitude: q, sun: (-at).normalizedOrZero, share: Eclipse.sunlight(at: at, in: eph).view.share, planet: eph[home].position - at, radius: body.radius, tint: BodyAppearance.of(home).tint, turn: 0, clock: clock, shadow: false))
            }
            guard chosen || home == sim.ship.reference || range < 2_000_000 else { continue }
            if chosen, home != .sol {
                let el = OrbitalElements(state: probe.free.local, mu: body.mu), o = eph[home].position - camera, limit = min(Ephemeris.sphereOfInfluence[Catalog.position(of: home)], Astro.au * 60)
                polyline(SceneBuilder.conicPoints(el, limit: limit).map { o + $0 }, alpha: { i in i == 0 ? 0 : 0.75 }, color: SceneBuilder.probeColor * 0.75, width: 1.5, dash: 120, scale: scale, to: &scene)
            }
            guard scene.options.showMarkers, scene.options.showNavigation || isMap, !isCovered(p, eph, camera: camera, except: nil) else { continue }
            if p.length > 0.15 || isMap { scene.sprites.append(SpriteInstance(position: SIMD4(p.float, (chosen ? 11 : 7) * scale), color: SIMD4(SceneBuilder.probeColor * (chosen ? 1.35 : 0.8), 1))) }
            if p.length > 0.05, let s = scene.pose.project(p, aspect: aspect) { scene.labels.append(SceneLabel(id: "probe-\(probe.id)", text: "\(probe.name) · \(Readout.distance(range))", point: s, offset: 0.014, style: .probe, body: nil)) }
        }
    }

    // MARK: Voyages

    /// The arcs of a voyage around the Sun, in the ship's view.
    func addVoyage(_ sim: Simulation, camera: Vec3, scale: Float, to scene: inout RenderScene) {
        guard let v = sim.voyage, v.plan.kind != .rendezvous else { return }
        for i in v.leg..<(v.plan.bodies.count - 1) {
            guard let leg = v.plan.leg(i) else { continue }
            polyline(leg.path(200).map { $0 - camera }, alpha: { _ in i == v.leg ? 0.62 : 0.32 }, color: SceneBuilder.voyageColor * 0.8, width: 1.5, dash: 60, scale: scale, to: &scene)
        }
    }

    /// Trips that cost nearly as little as the best one, as a faint corridor around it.
    func addNearby(_ plans: [VoyagePlan], camera: Vec3, scale: Float, to scene: inout RenderScene) {
        guard !plans.isEmpty else { return }
        var key: [Double] = [Double(plans.count)]
        key.reserveCapacity(plans.count * 2 + 1)
        for p in plans {
            key.append(p.times.first?.seconds ?? 0)
            key.append(p.times.last?.seconds ?? 0)
        }
        if key != nearbyCacheKey {
            var legs: [(legIndex: Int, points: [Vec3])] = []
            for p in plans {
                for i in 0..<(p.bodies.count - 1) {
                    guard let l = p.leg(i) else { continue }
                    legs.append((i, l.path(72).map { SceneBuilder.orreryPoint($0) }))
                }
            }
            nearbyCacheKey = key
            nearbyCacheLegs = legs
        }
        for entry in nearbyCacheLegs {
            polyline(entry.points.map { $0 - camera }, alpha: { _ in 0.17 }, color: entry.legIndex % 2 == 0 ? SceneBuilder.voyageColor : [1.15, 0.80, 0.30], width: 1.2, scale: scale, to: &scene)
        }
    }

    /// The arcs of a trip in the orrery, with the date at each body on the way.
    func addVoyagePlan(_ plan: VoyagePlan, flown leg: Int?, eph: EphemerisSnapshot, camera: Vec3, aspect: Double, scale: Float, to scene: inout RenderScene) {
        guard plan.kind != .rendezvous else { return }
        let last = plan.bodies.count - 1
        for i in 0..<last {
            guard let l = plan.leg(i) else { continue }
            let done = leg.map { i < $0 } ?? false, tint: SIMD3<Float> = i % 2 == 0 ? SceneBuilder.voyageColor : [1.15, 0.80, 0.30]
            polyline(l.path(180).map { SceneBuilder.orreryPoint($0) - camera }, alpha: { _ in done ? 0.30 : 0.98 }, color: tint, width: 2.4, dash: done ? 0 : 38, scale: scale, to: &scene)
        }
        for (i, id) in plan.bodies.enumerated() {
            let p = SceneBuilder.orreryPoint(Ephemeris.state(of: id, at: plan.times[i]).position) - camera
            scene.sprites.append(SpriteInstance(position: SIMD4(p.float, 13 * scale), color: SIMD4(i == 0 ? [0.5, 1.5, 1.6] : i == last ? [1.6, 1.0, 0.35] : [1.4, 0.8, 1.6], 1)))
            let name = i == 0 ? "Depart \(id.name)" : i == last ? "Arrive \(id.name)" : "Pass \(id.name)"
            if let s = scene.pose.project(p, aspect: aspect) { scene.labels.append(SceneLabel(id: "voyage-\(i)", text: "\(name) · \(Readout.date(plan.times[i]))", point: s, offset: i == 0 ? -0.045 : 0.014, style: .node, body: nil)) }
        }
    }
}

/// A ground track with what it was made from.
struct KeptTrack { var body: BodyID; var turns: Double; var time: SimulationTime; var shape: SIMD4<Double>; var points: [GroundTrack.Point] }
/// A forecast with what it was made from. The state is the plain two-body one at the node, which is quick to compare.
struct KeptForecast { var node: ManeuverNode; var state: StateVector; var after: OrbitReport; var propellant: Double; var perturbations: Perturbations; var forecast: NodeForecast }

extension SceneBuilder {
    // MARK: Civilian Traffic, Surface Rover & Science Beacons (1.10.0)

    func addCivilianTraffic(_ sim: Simulation, camera: Vec3, aspect: Double, isMap: Bool, scale: Float, clock: Double, to scene: inout RenderScene) {
        let eph = sim.ephemeris
        for c in Traffic.civilian {
            let state = c.state(at: sim.time)
            let at = state.position, p = at - camera
            let range = (at - sim.shipState.position).length
            guard c.reference == sim.ship.reference || isMap || range < 350_000 else { continue }
            if p.length < 28, !isMap {
                let fwd = state.velocity.normalizedOrZero
                let up = (at - eph[c.reference].position).normalizedOrZero
                let q = simd_quatd.looking(along: fwd, up: up)
                let light = Eclipse.sunlight(at: at, in: eph)
                scene.structures.append(SceneBuilder.structure(.freighter, at: p, attitude: q, sun: (-at).normalizedOrZero, share: light.view.share, planet: eph[c.reference].position - at, radius: Catalog.body(c.reference).radius, tint: BodyAppearance.of(c.reference).tint, turn: 0, clock: clock, shadow: false))
                let tail = p - fwd * 0.036
                scene.sprites.append(SpriteInstance(position: SIMD4(tail.float, 14 * scale), color: SIMD4(0.32, 0.85, 1.85, 1.0)))
            } else if p.length < 900_000 {
                scene.sprites.append(SpriteInstance(position: SIMD4(p.float, (isMap ? 7 : 6) * scale), color: SIMD4(0.36, 0.82, 1.35, 1)))
            }
            if scene.options.showTrafficTransponders, scene.options.showMarkers, !isCovered(p, eph, camera: camera, except: nil), (isMap || range < 65_000), let s = scene.pose.project(p, aspect: aspect) {
                scene.labels.append(SceneLabel(id: "civ-\(c.id.uuidString)", text: isMap ? c.name : "\(c.name) · \(Readout.distance(range))", point: s, offset: 0.014, style: .probe, body: nil))
            }
        }
    }

    func addSurfaceRoverAndBeacons(_ sim: Simulation, camera: Vec3, aspect: Double, scale: Float, clock: Double, to scene: inout RenderScene) {
        guard sim.surface.isLanded else { return }
        let id = sim.ship.reference, body = Catalog.body(id), eph = sim.ephemeris
        let bodyPos = eph[id].position
        if let rp = sim.roverPlacement() {
            let worldPos = bodyPos + rp.bodyRelativeKm
            let p = worldPos - camera
            let sun = (-worldPos).normalizedOrZero
            let light = Eclipse.sunlight(at: worldPos, in: eph)
            scene.structures.append(SceneBuilder.structure(.rover, at: p, attitude: rp.attitude, sun: sun, share: light.view.share, planet: -rp.bodyRelativeKm, radius: body.radius, tint: BodyAppearance.of(id).tint, turn: 0, clock: clock, shadow: false))
            if sim.rover.headlightsOn {
                let fwd = rp.attitude.act([1, 0, 0]), right = rp.attitude.act([0, -1, 0]), up = rp.attitude.act([0, 0, 1])
                for s: Double in [-0.85, 0.85] {
                    let lamp = p + fwd * 0.0024 + right * (s * 0.001) + up * 0.0014
                    scene.sprites.append(SpriteInstance(position: SIMD4(lamp.float, 11 * scale), color: SIMD4(1.9, 1.8, 1.45, 0.95)))
                    let beam = p + fwd * 0.0075 + right * (s * 0.0018) + up * 0.0008
                    scene.sprites.append(SpriteInstance(position: SIMD4(beam.float, 24 * scale), color: SIMD4(1.15, 1.08, 0.85, 0.35)))
                }
            }
            let dust = max(sim.rover.dustIntensity, abs(sim.rover.speed) > 0.2 ? 0.35 : 0.0)
            if dust > 0.05 {
                let fwd = rp.attitude.act([1, 0, 0]), right = rp.attitude.act([0, -1, 0]), up = rp.attitude.act([0, 0, 1])
                let tint = BodyAppearance.of(id).tint
                for k in 0..<6 {
                    let phase = (clock * 3.2 + Double(k) * 0.37).truncatingRemainder(dividingBy: 1)
                    let side: Double = k % 2 == 0 ? 1.55 : -1.55
                    let puff = p - fwd * (0.0022 + phase * 0.0055) + right * (side * 0.001) + up * (0.0005 + phase * 0.0018)
                    let fade = Float((1 - phase) * dust)
                    scene.sprites.append(SpriteInstance(position: SIMD4(puff.float, Float(14 + phase * 18) * scale), color: SIMD4(tint.x * 1.1, tint.y * 0.95, tint.z * 0.85, fade * 0.45)))
                }
            }
            if scene.options.showMarkers, sim.rover.cameraMode == .thirdPersonChase, let s = scene.pose.project(p + rp.attitude.act([0, 0, 0.0042]), aspect: aspect) {
                scene.labels.append(SceneLabel(id: "surface-rover", text: String(format: "Surface Rover · %.1f m/s", abs(sim.rover.speed)), point: s, offset: -0.018, style: .probe, body: nil))
            }
        }
        guard let rest = sim.surface.rest else { return }
        let d0 = rest.normalizedOrZero
        let north0 = (Vec3(0, 0, 1) - d0 * d0.z).normalizedOrZero
        let east0 = north0.cross(d0).normalizedOrZero
        let ground = GroundModel.of(id)
        let qBody = body.orientation(at: sim.time)
        for beacon in sim.beacons where beacon.body == id {
            let d = (d0 + (east0 * (beacon.eastMeters / 1000) + north0 * (beacon.northMeters / 1000)) / max(body.radius, 1)).normalizedOrZero
            let h = ground?.height(d) ?? 0
            let localPos = d * (body.radius + h)
            let worldPos = bodyPos + qBody.act(localPos)
            let worldUp = qBody.act(d).normalizedOrZero
            let worldFwd = qBody.act(north0).normalizedOrZero
            let qBeacon = simd_quatd.looking(along: (worldFwd - worldUp * worldFwd.dot(worldUp)).normalizedOrZero, up: worldUp)
            let p = worldPos - camera
            let sun = (-worldPos).normalizedOrZero
            let light = Eclipse.sunlight(at: worldPos, in: eph)
            scene.structures.append(SceneBuilder.structure(.beacon, at: p, attitude: qBeacon, sun: sun, share: light.view.share, planet: -qBody.act(localPos), radius: body.radius, tint: BodyAppearance.of(id).tint, turn: 0, clock: clock, shadow: false))
            let pulse = Float(0.55 + 0.45 * sin(clock * 4.5))
            let top = p + worldUp * 0.0039
            scene.sprites.append(SpriteInstance(position: SIMD4(top.float, 10 * scale), color: SIMD4(0.28, 1.55, 1.25, pulse)))
            if scene.options.showMarkers, let s = scene.pose.project(top, aspect: aspect) {
                scene.labels.append(SceneLabel(id: "beacon-\(beacon.id.uuidString)", text: beacon.label, point: s, offset: -0.016, style: .landmark, body: nil))
            }
        }
    }

    /// Renders instanced tumbling belt asteroids with sunlit specular glints and survey waypoints near Ceres & Vesta.
    private static let beltCluster = LocalAsteroidCluster(count: 96, spreadKm: 185, seed: 254911)

    func addLocalAsteroidCluster(_ sim: Simulation, camera: Vec3, aspect: Double, scale: Float, clock: Double, to scene: inout RenderScene) {
        let ref = sim.ship.reference
        guard ref == .ceres || ref == .vesta else { return }
        let eph = sim.ephemeris
        let anchor = sim.shipState.position
        let sun = (-anchor).normalizedOrZero
        for rock in SceneBuilder.beltCluster.rocks {
            let worldPos = anchor + Vec3(Double(rock.offsetKm.x), Double(rock.offsetKm.y), Double(rock.offsetKm.z))
            let p = worldPos - camera
            let dist = p.length
            guard dist > 0.5, dist < 320 else { continue }
            let phase = sin(clock * Double(rock.spinRate) + Double(rock.seed))
            let glint = Float(0.35 + 0.65 * max(0, phase)) * rock.glint
            let px = Float((Double(rock.radiusKm) * 42.0 / max(dist, 2.0)).clamped(2.2, 16.0)) * scale
            let tone = SIMD3<Float>(0.78, 0.75, 0.70) * (0.45 + 0.95 * glint) + SIMD3<Float>(0.95, 0.92, 0.85) * (glint * glint * 0.6)
            scene.sprites.append(SpriteInstance(position: SIMD4(p.float, px), color: SIMD4(tone, 0.92)))
        }
        if scene.options.showMarkers {
            for wp in BeltSurveyWaypoint.all where wp.body == ref {
                let bPos = eph[ref].position
                let dir = (anchor - bPos).normalizedOrZero
                let wpPos = bPos + dir * (Catalog.body(ref).radius + wp.altitudeKm)
                let rel = wpPos - camera
                if let s = scene.pose.project(rel, aspect: aspect) {
                    scene.labels.append(SceneLabel(id: "wp-\(wp.id)", text: wp.title, point: s, offset: -0.015, style: .landmark, body: nil))
                }
            }
        }
        _ = sun
    }

    /// Renders Comet C/2549 Heliora with its luminous coma, straight anti-solar cyan ion tail, and curved golden-white dust tail.
    func addActiveCometHeliora(_ sim: Simulation, camera: Vec3, aspect: Double, scale: Float, to scene: inout RenderScene) {
        let comet = ActiveComet.heliora2549
        let cState = comet.state(at: sim.time)
        let head = cState.position - camera
        let dist = head.length
        guard dist < 45_000_000 else { return }
        let tails = comet.tails(at: sim.time)
        let h = head.float
        let coma = Float(tails.coma)
        let power: Float = 1.65

        func makeTail(_ axis: Vec3, _ bend: Vec3, kind: Float, color: SIMD3<Float>, brightness: Float) -> CometInstance {
            let middle = axis * 0.5 + bend * 0.25
            let half = max(middle.length, (axis + bend - middle).length) * 1.25 + Double(coma) * 1.6
            return CometInstance(bounds: SIMD4((head + middle).float, Float(half)), head: SIMD4(h, coma), axis: SIMD4(axis.float, kind), bend: SIMD4(bend.float, 49.3), color: SIMD4(color, brightness))
        }

        // Golden-white curved dust tail, vivid cyan-blue straight anti-solar ion tail, and bright coma core.
        scene.comets.append(makeTail(tails.dust, tails.dustBend, kind: 0, color: [1.15, 0.88, 0.54], brightness: 1.35 * power))
        scene.comets.append(makeTail(tails.ion, .zero, kind: 1, color: [0.16, 0.78, 1.55], brightness: 1.55 * power))
        scene.comets.append(CometInstance(bounds: SIMD4(h, coma * 5.5), head: SIMD4(h, coma), axis: SIMD4(0, 0, 0, 2), bend: .zero, color: SIMD4(0.88, 0.96, 1.15, 1.45 * power)))
        // Radiant nucleus glint sprite
        scene.sprites.append(SpriteInstance(position: SIMD4(h, 24 * scale), color: SIMD4(0.95, 0.98, 1.35, 1.0)))

        if scene.options.showMarkers, let s = scene.pose.project(head, aspect: aspect) {
            scene.labels.append(SceneLabel(id: "comet-heliora-2549", text: "Comet C/2549 Heliora · \(Readout.distance(dist))", point: s, offset: -0.020, style: .landmark, body: nil))
        }
    }
}
