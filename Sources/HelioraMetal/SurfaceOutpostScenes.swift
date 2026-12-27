import Foundation
import HelioraCore
import simd

// MARK: - Modular Surface Outpost 3D Metal Meshes (1.12.0 Phase B)

extension StationMesh {
    /// Pressurized Surface Habitat dome/cylinder on landing legs with warm illuminated airlock & viewports, in metres.
    static func outpostHabitat() -> [HullVertex] {
        var k = Kit()
        // Four heavy carbon-titanium landing pads & struts
        for sx: Float in [-1, 1] {
            for sy: Float in [-1, 1] {
                k.tube(P(2.4 * sx, 2.4 * sy, 1.4), P(3.4 * sx, 3.4 * sy, 0.08), 0.22, 0.16, sides: 10, .carbon)
                k.box(P(3.4 * sx, 3.4 * sy, 0.08), P(0.95, 0.95, 0.16), .nozzle)
            }
        }
        // Lower thermal skirt & utility deck
        k.tube(P(0, 0, 1.15), P(0, 0, 2.15), 4.1, 4.3, sides: 24, .carbon)
        // Main pressurized white Whipple habitat hull & warm viewport band
        k.tube(P(0, 0, 2.15), P(0, 0, 4.65), 4.3, 4.1, sides: 24, .armour)
        k.tube(P(0, 0, 3.05), P(0, 0, 3.75), 4.38, 4.38, sides: 24, .trim)
        // Faceted upper dome cap with gold MLI collar
        k.tube(P(0, 0, 4.65), P(0, 0, 5.65), 4.1, 2.5, sides: 24, .armour)
        k.tube(P(0, 0, 5.65), P(0, 0, 6.05), 2.5, 1.4, sides: 20, .drive)
        // Pressurized forward airlock vestibule (+x)
        k.box(P(4.8, 0, 2.35), P(2.4, 2.1, 2.5), .armour)
        k.box(P(6.05, 0, 2.35), P(0.18, 1.35, 1.85), .carbon)
        // Warm amber airlock & perimeter lamps
        k.lamp(P(6.18, 0, 3.42), .amber, 0.34)
        k.lamp(P(0, 0, 6.22), .white, 0.38)
        for j in 0..<4 {
            let a = Float(j) * .pi / 2 + .pi / 4
            k.lamp(P(cos(a) * 4.42, sin(a) * 4.42, 3.4), .amber, 0.28)
        }
        return k.b.vertices
    }

    /// Dual-wing tracking Photovoltaic Solar Power Array for Luna & Mars outposts, in metres.
    static func outpostSolarArray() -> [HullVertex] {
        var k = Kit()
        k.box(P(0, 0, 0.22), P(2.4, 2.4, 0.44), .carbon)
        k.tube(P(0, 0, 0.40), P(0, 0, 3.60), 0.34, 0.26, sides: 14, .nozzle)
        k.box(P(0, 0, 3.65), P(1.2, 1.2, 0.85), .drive)
        // Twin angled photovoltaic solar wings
        for s: Float in [-1, 1] {
            k.tube(P(0, 0.6 * s, 3.65), P(0, 8.8 * s, 3.95), 0.16, 0.12, sides: 10, .carbon)
            k.panel(P(-1.7, 0.9 * s, 3.35), P(3.4, 0, 0.65), P(0, 7.8 * s, 0.3), .radiator, thick: 0.08)
        }
        k.lamp(P(0, 0, 4.25), .green, 0.28)
        return k.b.vertices
    }

    /// High-output Multi-Mission RTG Nuclear Power Tower for hazy Titan & distant Europa outposts, in metres.
    static func outpostRTGArray() -> [HullVertex] {
        var k = Kit()
        k.box(P(0, 0, 0.25), P(2.6, 2.6, 0.50), .carbon)
        // Shielded gold-core isotope cylinder
        k.tube(P(0, 0, 0.50), P(0, 0, 4.40), 0.92, 0.78, sides: 18, .drive)
        k.tube(P(0, 0, 4.40), P(0, 0, 4.85), 0.78, 0.35, sides: 16, .nozzle)
        // Six radial thermal-rejection radiator fins
        for j in 0..<6 {
            let a = Float(j) * .pi / 3
            let ux = cos(a), uy = sin(a)
            k.panel(P(ux * 0.88, uy * 0.88, 0.95), P(0, 0, 3.20), P(ux * 1.45, uy * 1.45, 0), .nozzle, thick: 0.08)
        }
        k.lamp(P(0, 0, 5.05), .amber, 0.34)
        return k.b.vertices
    }

    /// High-Gain Deep-Space Comms & Telemetry Relay Dish, in metres.
    static func outpostCommsRelay() -> [HullVertex] {
        var k = Kit()
        // Tripod lattice base
        for j in 0..<3 {
            let a = Float(j) * 2 * .pi / 3
            k.tube(P(cos(a) * 1.85, sin(a) * 1.85, 0.06), P(0, 0, 3.1), 0.16, 0.14, sides: 10, .carbon)
        }
        k.box(P(0, 0, 1.1), P(1.2, 1.2, 1.3), .armour)
        k.tube(P(0, 0, 3.1), P(0, 0, 4.6), 0.28, 0.24, sides: 14, .nozzle)
        // Elevated parabolic dish tilted toward sky/orbit
        k.tube(P(0, 0, 4.6), P(0.95, 0, 5.35), 0.55, 2.75, sides: 28, .armour)
        k.tube(P(0.35, 0, 4.88), P(2.25, 0, 6.25), 0.10, 0.08, sides: 10, .nozzle)
        k.ball(P(2.35, 0, 6.32), 0.28, .drive, sides: 12, rows: 8)
        k.lamp(P(0, 0, 6.85), .green, 0.36)
        return k.b.vertices
    }
}

// MARK: - Surface Outposts, Europa Cryo-Vents & MLX Safe Route Rendering (1.12.0 Phase B)

extension SceneBuilder {
    func addSurfaceOutpostAndPath(_ sim: Simulation, camera: Vec3, aspect: Double, scale: Float, clock: Double, to scene: inout RenderScene) {
        guard sim.surface.isLanded else { return }
        let id = sim.ship.reference
        guard let activeWorld = RoverWorld.allCases.first(where: { $0.body == id }) else { return }
        let eph = sim.ephemeris
        let body = Catalog.body(id)
        let bodyPos = eph[id].position
        guard let rest = sim.surface.rest else { return }
        let d0 = rest.normalizedOrZero
        let pole = Vec3(0, 0, 1)
        let flat = pole - d0 * pole.dot(d0)
        let north0 = flat.length > 1e-6 ? flat.normalizedOrZero : d0.anyPerpendicular
        let east0 = north0.cross(d0).normalizedOrZero
        let ground = GroundModel.of(id)
        let qBody = body.orientation(at: sim.time)

        func surfacePoint(eastMeters: Double, northMeters: Double, liftMeters: Double = 0) -> (world: Vec3, up: Vec3, east: Vec3, north: Vec3) {
            let invR = 1.0 / max(body.radius, 1.0)
            let dE = east0 * (eastMeters * 0.001 * invR)
            let dN = north0 * (northMeters * 0.001 * invR)
            let d = (d0 + dE + dN).normalizedOrZero
            let h = ground?.height(d) ?? 0
            let localPos = d * (body.radius + h + liftMeters / 1000.0)
            let worldPos = bodyPos + qBody.act(localPos)
            let worldUp = qBody.act(d).normalizedOrZero
            let worldNorth = qBody.act(north0).normalizedOrZero
            let worldEast = qBody.act(east0).normalizedOrZero
            return (worldPos, worldUp, worldEast, worldNorth)
        }

        // 1. Render all modular surface outpost units on the ground
        if sim.surfaceOutpost.world == activeWorld {
            for mod in sim.surfaceOutpost.modules {
                let pt = surfacePoint(eastMeters: mod.eastMeters, northMeters: mod.northMeters)
                let fwdFlat = (pt.north * cos(mod.heading) + pt.east * sin(mod.heading))
                let fwd = (fwdFlat - pt.up * fwdFlat.dot(pt.up)).normalizedOrZero
                let att = simd_quatd.looking(along: fwd, up: pt.up)
                let p = pt.world - camera
                let sun = (-pt.world).normalizedOrZero
                let light = Eclipse.sunlight(at: pt.world, in: eph)
                let meshKind: StructureDraw.Mesh
                switch mod.kind {
                case .habitat: meshKind = .outpostHab
                case .powerArray: meshKind = mod.usesRTG ? .outpostRTG : .outpostSolar
                case .commsRelay: meshKind = .outpostComms
                }
                scene.structures.append(SceneBuilder.structure(
                    meshKind,
                    at: p,
                    attitude: att,
                    sun: sun,
                    share: max(light.view.share, 0.55),
                    planet: bodyPos - pt.world,
                    radius: body.radius,
                    tint: BodyAppearance.of(id).tint,
                    turn: 0,
                    clock: clock,
                    shadow: false
                ))
                if scene.options.showMarkers, let s = scene.pose.project(p + pt.up * 0.0068, aspect: aspect) {
                    scene.labels.append(SceneLabel(id: "outpost-\(mod.id.uuidString)", text: mod.label, point: s, offset: -0.016, style: .landmark, body: nil))
                }
            }
        }

        // 2. Render glowing MLX Terrain-Aware Safe Route ribbon & target science waypoint beacon
        if let sol = sim.terrainPathSolution, sol.request.world == activeWorld, sol.waypoints.count >= 2 {
            let pts: [Vec3] = sol.waypoints.map { wp in
                surfacePoint(eastMeters: wp.eastMeters, northMeters: wp.northMeters, liftMeters: 0.75).world - camera
            }
            let ribbonColor: SIMD3<Float> = activeWorld == .europa ? [0.35, 1.45, 1.65] : (activeWorld == .titan ? [1.55, 1.15, 0.35] : [0.32, 1.48, 0.98])
            polyline(pts, alpha: { _ in 0.92 }, color: ribbonColor, width: 2.6, dash: 18, scale: scale, to: &scene)

            if let goal = pts.last {
                let pulse = Float(0.85 + 0.15 * sin(clock * 4.0))
                scene.sprites.append(SpriteInstance(position: SIMD4(goal.float, 15 * scale * pulse), color: SIMD4(ribbonColor * 1.15, 0.98)))
                if scene.options.showMarkers, let s = scene.pose.project(goal, aspect: aspect) {
                    scene.labels.append(SceneLabel(
                        id: "mlx-route-goal",
                        text: String(format: "MLX Safe Route · %.0f m", sol.totalDistanceMeters),
                        point: s,
                        offset: -0.020,
                        style: .node,
                        body: nil
                    ))
                }
            }
        }

        // 3. On Europa, render luminous backlit cryovolcanic water-ice plumes erupting from Conamara Chaos fissures
        if activeWorld == .europa {
            let ventSites: [(Double, Double, Double)] = [
                (-28.0, -48.0, 1.15),
                (-48.0, -32.0, 0.95),
                (12.0, -56.0, 1.05)
            ]
            for (vi, (ve, vn, strength)) in ventSites.enumerated() {
                let basePt = surfacePoint(eastMeters: ve, northMeters: vn, liftMeters: 0.5)
                let p0 = basePt.world - camera
                for k in 0..<8 {
                    let frac = Double(k) / 7.0
                    let drift = sin(clock * 1.4 + Double(vi) * 1.9 + frac * 3.0) * 1.2 * frac
                    let jetPos = p0 + basePt.up * (0.002 + frac * 0.024 * strength) + basePt.east * (drift / 1000.0)
                    let size = Float((16.0 + frac * 44.0) * strength) * scale
                    let alpha = Float((1.0 - frac * 0.72) * 0.55)
                    scene.sprites.append(SpriteInstance(position: SIMD4(jetPos.float, size), color: SIMD4(0.68, 0.92, 1.25, alpha)))
                }
            }
        }
    }
}
