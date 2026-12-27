import Foundation
import HelioraCore
import simd

// MARK: - Modular PBR Orbital Station & Zero-G EVA Spacesuit Meshes (1.12.0 Phase A)

extension StationMesh {
    /// Builds the interactive modular orbital station from its current assembly graph, in metres.
    /// Station axes: +x forward along orbit, +y port/left, +z zenith away from planet.
    static func buildModular(_ assembly: OrbitalStationAssembly) -> [HullVertex] {
        var k = Kit()

        // Central pressurized core node & docking spine (+x forward)
        k.port(from: 18)
        k.tube(P(-16, 0, 0), P(18, 0, 0), 4.6, 3.8, sides: 24, .armour)
        // Core node radial collars & warm cupola viewport bands
        k.box(P(-2, 0, 0), P(10.5, 9.8, 9.8), .trim)
        k.tube(P(-6, 0, -10), P(-6, 0, 10), 2.8, 2.8, sides: 18, .armour)
        k.tube(P(-8, -10, 0), P(-8, 10, 0), 2.6, 2.6, sides: 18, .nozzle)
        // Gold MLI thermal shielding bands around core bulkhead
        k.tube(P(-16, 0, 0), P(-13, 0, 0), 4.85, 4.85, sides: 24, .drive)
        k.tube(P(11, 0, 0), P(13.5, 0, 0), 4.15, 4.15, sides: 24, .drive)

        // Active Bay 1 forward guide beacons
        let bay1Active = assembly.activeDockingBay?.id == "core-fwd"
        k.lamp(P(18.6, 2.4, 0), bay1Active ? .green : .amber, 0.58)
        k.lamp(P(18.6, -2.4, 0), bay1Active ? .green : .amber, 0.58)
        k.lamp(P(18.6, 0, 2.4), .white, 0.48)
        k.lamp(P(18.6, 0, -2.4), .white, 0.48)

        // Build each installed module along its attachment port axis
        for (idx, module) in assembly.modules.enumerated() {
            let origin = P(Float(module.localPositionMeters.x), Float(module.localPositionMeters.y), Float(module.localPositionMeters.z))
            let dir = simd_normalize(P(Float(module.axis.x), Float(module.axis.y), Float(module.axis.z)))
            let refUp = abs(dir.z) < 0.85 ? P(0, 0, 1) : P(1, 0, 0)
            let side = simd_normalize(simd_cross(dir, refUp))
            let ortho = simd_cross(dir, side)

            switch module.kind {
            case .truss:
                let tip = origin + dir * Float(module.kind.spanMeters)
                k.girder(origin, tip, width: 4.8, bays: 6, rail: 0.24)
                // Central utility conduit + gold propellant spheres
                k.tube(origin, tip, 1.05, 1.05, sides: 14, .nozzle)
                let mid = origin + dir * Float(module.kind.spanMeters * 0.5)
                k.ball(mid + side * 3.1, 2.1, .drive)
                k.ball(mid - side * 3.1, 2.1, .armour)
                // Structural work floodlights
                k.lamp(tip + ortho * 2.6, .white, 0.45)
                k.lamp(mid - ortho * 2.6, .amber, 0.38)

            case .habitat:
                let center = origin + dir * 11.0
                // Pressurized connecting airlock neck
                k.tube(origin, origin + dir * 4.2, 2.5, 3.2, sides: 18, .armour)
                // Primary pressurized habitat cylinder + illuminated viewport core
                k.tube(origin + dir * 3.6, origin + dir * 18.4, 5.2, 5.2, sides: 24, .trim)
                k.tube(origin + dir * 4.4, origin + dir * 7.2, 5.45, 5.45, sides: 24, .armour)
                k.tube(origin + dir * 14.8, origin + dir * 17.6, 5.45, 5.45, sides: 24, .armour)
                // Rotating centrifuge ring on the primary habitat module (turns with station spin)
                if idx <= 2 {
                    k.turns = true
                    k.hoop(x: -10, radius: 22.5, width: 4.8, depth: 3.9, sides: 48, inner: .trim, outer: .armour, side: .drive)
                    for j in 0..<4 {
                        let a = Float(j) * .pi / 2
                        k.tube(P(-10, cos(a) * 4.6, sin(a) * 4.6), P(-10, cos(a) * 20.5, sin(a) * 20.5), 1.15, sides: 12, .carbon)
                        k.lamp(P(-10, cos(a) * 24.8, sin(a) * 24.8), j % 2 == 0 ? .white : .amber, 0.52)
                    }
                    k.turns = false
                }
                // Warm viewport ring lamps around habitat deck
                for j in 0..<6 {
                    let a = Float(j) * .pi / 3
                    let rim = center + (side * cos(a) + ortho * sin(a)) * 5.55
                    k.lamp(rim, .amber, 0.34)
                }

            case .solarRadiator:
                // Articulated rotary beta-gimbal mast
                let mastEnd = origin + dir * 3.8
                k.tube(origin, mastEnd, 1.3, 0.95, sides: 14, .nozzle)
                k.box(mastEnd, P(2.2, 2.2, 2.2), .drive)
                // Twin high-efficiency photovoltaic solar array wings
                let wingLen: Float = 28.0
                let chordDir = abs(dir.x) < 0.7 ? P(1, 0, 0) : ortho
                let panelW: Float = 5.4
                k.tube(mastEnd, mastEnd + dir * wingLen, 0.38, 0.28, sides: 10, .carbon)
                k.panel(mastEnd + dir * 1.6 + chordDir * 0.65, dir * (wingLen - 2.2), chordDir * panelW, .radiator, thick: 0.14)
                k.panel(mastEnd + dir * 1.6 - chordDir * 0.65, dir * (wingLen - 2.2), -chordDir * panelW, .radiator, thick: 0.14)
                // Thermal rejection radiator fin mounted perpendicular to solar wing
                k.panel(mastEnd + dir * 2.2 + ortho * 1.2, dir * 11.5, ortho * 4.4, .armour, thick: 0.12)
                // Tip navigation strobe
                k.lamp(mastEnd + dir * (wingLen + 0.6), dir.y >= 0 ? .red : .green, 0.52)

            case .dockingBay:
                let bayEnd = origin + dir * 14.0
                k.tube(origin, origin + dir * 9.5, 3.6, 3.1, sides: 20, .armour)
                k.tube(origin + dir * 9.5, bayEnd, 3.1, 2.35, sides: 24, .nozzle)
                // Docking capture petals & alignment ring
                for j in 0..<4 {
                    let a = Float(j) * .pi / 2 + .pi / 4
                    let p0 = bayEnd + (side * cos(a) + ortho * sin(a)) * 2.25
                    let p1 = bayEnd + dir * 1.6 + (side * cos(a) + ortho * sin(a)) * 2.75
                    k.tube(p0, p1, 0.22, 0.16, sides: 8, .carbon)
                }
                // Lit docking guide beacons around collar
                for j in 0..<4 {
                    let a = Float(j) * .pi / 2
                    let beaconPos = bayEnd + dir * 0.4 + (side * cos(a) + ortho * sin(a)) * 2.7
                    k.lamp(beaconPos, j % 2 == 0 ? .green : .white, 0.48)
                }
            }
        }

        // Subtle cyan/amber beacon lights on open construction ports
        for port in assembly.openConstructionPorts.prefix(6) {
            let p = P(Float(port.localPositionMeters.x), Float(port.localPositionMeters.y), Float(port.localPositionMeters.z))
            let d = simd_normalize(P(Float(port.axis.x), Float(port.axis.y), Float(port.axis.z)))
            k.lamp(p + d * 0.6, .amber, 0.36)
        }

        return k.b.vertices
    }

    /// Sculpted 3D Zero-G EMU Spacesuit (+x forward, +y left, +z up), in metres (~2.1 m tall for crisp mid-range visibility).
    static func evaAstronaut() -> [HullVertex] {
        var k = Kit()
        // Torso Hard Upper Torso (HUT) white pressure shell + chest display & control module
        k.box(P(0.0, 0, 0.18), P(0.46, 0.62, 0.72), .armour)
        k.box(P(0.28, 0, 0.20), P(0.14, 0.34, 0.28), .carbon)
        k.lamp(P(0.36, 0.08, 0.24), .green, 0.045)
        k.lamp(P(0.36, -0.08, 0.24), .amber, 0.045)

        // Helmet pressure bubble + gold-reflective solar visor + dual LED headlamps
        k.ball(P(0.04, 0, 0.74), 0.28, .armour, sides: 18, rows: 10)
        k.ball(P(0.15, 0, 0.75), 0.23, .drive, sides: 16, rows: 10)
        k.lamp(P(0.12, 0.24, 0.84), .white, 0.065)
        k.lamp(P(0.12, -0.24, 0.84), .white, 0.065)

        // PLSS life-support backpack + SAFER 6-DOF cold-gas thruster module
        k.box(P(-0.38, 0, 0.24), P(0.34, 0.56, 0.82), .armour)
        k.box(P(-0.52, 0, 0.02), P(0.16, 0.62, 0.32), .nozzle)
        // Four corner RCS thruster quad nozzles on backpack
        for sy: Float in [-1, 1] {
            for sz: Float in [-1, 1] {
                k.tube(P(-0.52, 0.29 * sy, 0.24 + 0.32 * sz), P(-0.62, 0.34 * sy, 0.24 + 0.36 * sz), 0.055, 0.04, sides: 8, .carbon)
            }
        }
        // Communications antenna whip
        k.tube(P(-0.36, 0.22, 0.64), P(-0.36, 0.22, 1.18), 0.018, 0.012, sides: 6, .nozzle)

        // Articulated arms (slightly forward in zero-G inspection posture)
        for s: Float in [-1, 1] {
            k.tube(P(0.0, 0.34 * s, 0.44), P(0.18, 0.52 * s, 0.14), 0.12, 0.10, sides: 12, .armour)
            k.tube(P(0.18, 0.52 * s, 0.14), P(0.46, 0.42 * s, 0.16), 0.10, 0.085, sides: 12, .armour)
            k.ball(P(0.50, 0.40 * s, 0.16), 0.085, .carbon, sides: 10, rows: 6)
        }

        // Waist tether harness ring (gold)
        k.tube(P(0, 0, -0.20), P(0, 0, -0.14), 0.30, 0.30, sides: 16, .drive)

        // Articulated legs + magnetic-lock boots
        for s: Float in [-1, 1] {
            k.tube(P(0.0, 0.17 * s, -0.18), P(0.10, 0.20 * s, -0.66), 0.14, 0.12, sides: 12, .armour)
            k.tube(P(0.10, 0.20 * s, -0.66), P(-0.02, 0.20 * s, -1.12), 0.12, 0.105, sides: 12, .armour)
            k.box(P(0.06, 0.20 * s, -1.18), P(0.30, 0.16, 0.13), .carbon)
        }
        return k.b.vertices
    }
}

// MARK: - EVA Camera, Tether & MLX Rendezvous Trajectory Rendering (1.12.0 Phase A)

extension SceneBuilder {
    /// Camera pose for Zero-G EVA Suit mode (Chase or Helmet Visor).
    static func evaCameraPose(_ rig: CameraRig, simulation sim: Simulation) -> CameraPose {
        let st = sim.eva.station.station
        let local = st.local(at: sim.time)
        let stPos = sim.ephemeris[st.body].position + local.position
        let stAtt = st.attitude(at: sim.time)
        let suitWorld = stPos + stAtt.act(sim.eva.positionMeters / 1000.0)
        let suitAtt = (stAtt * sim.eva.attitude).normalized

        if sim.eva.cameraMode == .visor {
            let eye = suitWorld + suitAtt.act(Vec3(0.00038, 0, 0.00075))
            let fwd = suitAtt.act(Vec3(1, 0, 0))
            let up = suitAtt.act(Vec3(0, 0, 1))
            return CameraPose(position: eye, forward: fwd, up: up, fieldOfView: 64, near: 0.0002)
        } else {
            // Hero 3/4 EVA chase camera showing astronaut, tether, and modular orbital station behind
            let fwd = suitAtt.act(Vec3(1, 0, 0))
            let right = suitAtt.act(Vec3(0, -1, 0))
            let up = suitAtt.act(Vec3(0, 0, 1))
            let distKm = max(rig.distance, 6.5) / 1000.0
            let camPos = suitWorld - fwd * (distKm * 0.78) + right * (distKm * 0.62) + up * (distKm * 0.26)
            let focus = suitWorld + fwd * (distKm * 0.35)
            return CameraPose(position: camPos, forward: (focus - camPos).normalizedOrZero, up: up, fieldOfView: 52, near: 0.0004)
        }
    }

    /// Renders the 3D EVA astronaut, illuminated safety tether, and cold-gas backpack RCS puffs.
    func addEVASuitAndTether(_ sim: Simulation, camera: Vec3, aspect: Double, scale: Float, clock: Double, to scene: inout RenderScene) {
        guard sim.eva.isActive else { return }
        let st = sim.eva.station.station
        let local = st.local(at: sim.time)
        let stPos = sim.ephemeris[st.body].position + local.position
        let stAtt = st.attitude(at: sim.time)

        let suitWorld = stPos + stAtt.act(sim.eva.positionMeters / 1000.0)
        let suitRel = suitWorld - camera
        guard suitRel.length < 2.0 else { return }

        let suitAtt = (stAtt * sim.eva.attitude).normalized
        let light = Eclipse.sunlight(at: suitWorld, in: sim.ephemeris)
        scene.structures.append(SceneBuilder.structure(
            .evaSuit,
            at: suitRel,
            attitude: suitAtt,
            sun: (-suitWorld).normalizedOrZero,
            share: max(light.view.share, 0.55),
            planet: sim.ephemeris[st.body].position - suitWorld,
            radius: Catalog.body(st.body).radius,
            tint: BodyAppearance.of(st.body).tint,
            turn: 0,
            clock: clock,
            shadow: false
        ))

        // Illuminated safety tether from station truss airlock to suit waist harness
        if sim.eva.tetherAttached {
            let anchorWorld = stPos + stAtt.act(sim.eva.tether.localPositionMeters / 1000.0)
            let harnessWorld = suitWorld + suitAtt.act(Vec3(0, 0, -0.00018))
            let aRel = anchorWorld - camera
            let bRel = harnessWorld - camera
            let sagDir = stAtt.act(Vec3(0, 0, -1))
            let sagMeters = sim.eva.isTetherTaut ? 0.05 : min(1.4, sim.eva.tetherSlackMeters * 0.03)
            let pts: [Vec3] = (0...24).map { i in
                let u = Double(i) / 24.0
                let base = aRel * (1.0 - u) + bRel * u
                let arch = sin(u * .pi) * (sagMeters / 1000.0)
                return base + sagDir * arch
            }
            let tetherColor: SIMD3<Float> = sim.eva.isTetherTaut ? [1.65, 1.10, 0.35] : [0.45, 1.35, 1.65]
            polyline(pts, alpha: { _ in 0.92 }, color: tetherColor, width: 2.1, scale: scale, to: &scene)
            scene.sprites.append(SpriteInstance(position: SIMD4(aRel.float, 8.5 * scale), color: SIMD4(1.2, 0.9, 0.35, 0.95)))
        }

        // Cold-gas N2 backpack RCS thruster puffs
        let burstMag = simd_length(sim.eva.rcsBurst)
        if burstMag > 0.05 {
            let jetPos = suitRel + suitAtt.act(Vec3(-0.00068, 0.00032, 0.00048))
            let jetPos2 = suitRel + suitAtt.act(Vec3(-0.00068, -0.00032, 0.00048))
            let glow = Float(min(1.0, burstMag))
            scene.sprites.append(SpriteInstance(position: SIMD4(jetPos.float, 14 * scale * glow), color: SIMD4(0.65, 0.92, 1.35, 0.85 * glow)))
            scene.sprites.append(SpriteInstance(position: SIMD4(jetPos2.float, 12 * scale * glow), color: SIMD4(0.65, 0.92, 1.35, 0.78 * glow)))
        }

        if scene.options.showMarkers, sim.eva.cameraMode == .thirdPerson,
           let s = scene.pose.project(suitRel + suitAtt.act(Vec3(0, 0, 0.0014)), aspect: aspect) {
            scene.labels.append(SceneLabel(
                id: "eva-suit",
                text: String(format: "EVA-1 · Tether %.1f m", sim.eva.distanceToAnchorMeters),
                point: s,
                offset: -0.022,
                style: .probe,
                body: nil
            ))
        }
    }

    /// Renders the 3D MLX Orbital Rendezvous approach trajectory arc & Burn 1 / Burn 2 nodes.
    func addRendezvousCorridor(_ sim: Simulation, camera: Vec3, aspect: Double, scale: Float, clock: Double, to scene: inout RenderScene) {
        guard let sol = sim.rendezvousSolution, sol.waypoints.count >= 4 else { return }
        let st = sol.request.station.station
        let local = st.local(at: sim.time)
        let stPos = sim.ephemeris[st.body].position + local.position
        let stAtt = st.attitude(at: sim.time)
        let bayLocalM = sim.stationAssembly.activeDockingBay?.localPositionMeters ?? SIMD3(18, 0, 0)
        let dockWorld = stPos + stAtt.act((bayLocalM + SIMD3(6, 0, 0)) / 1000.0)

        let shipPos = sim.shipState.position
        let distToDock = (dockWorld - shipPos).length
        guard distToDock < 600 else { return }

        // Map the CW/Hohmann LVLH corridor smoothly from ISV Meridian into the active docking bay
        let radialDir = local.position.normalizedOrZero
        let alongDir = local.velocity.normalizedOrZero
        let crossDir = radialDir.cross(alongDir).normalizedOrZero
        let chord = dockWorld - shipPos
        let arcBow = max(distToDock * 0.24, 0.018)

        let worldPts: [Vec3] = sol.waypoints.map { wp in
            let u = wp.fraction
            let linear = shipPos + chord * u
            let bow = sin(u * .pi)
            let radialWave = (wp.radialOffsetKm / max(abs(sol.waypoints.first?.radialOffsetKm ?? 1.0), 1.0))
            let crossWave = sin(u * .pi) * 0.28
            let world = linear + radialDir * (bow * arcBow * (0.45 + 0.55 * abs(radialWave))) + crossDir * (crossWave * arcBow)
            return world - camera
        }

        // Vivid glowing cyan-emerald approach corridor arc
        polyline(worldPts, alpha: { i in
            let u = Float(i) / Float(max(worldPts.count - 1, 1))
            return 0.55 + 0.45 * u
        }, color: [0.28, 1.38, 1.18], width: 2.6, dash: 24, scale: scale, to: &scene)

        // Burn 1 (phasing injection) & Burn 2 (capture/station-keeping) glowing nodes
        if let p1 = worldPts.first, let p2 = worldPts.last {
            let pulse = Float(1.0 + 0.12 * sin(clock * 3.5))
            scene.sprites.append(SpriteInstance(position: SIMD4(p1.float, 15 * scale * pulse), color: SIMD4(1.55, 0.95, 0.28, 1.0)))
            scene.sprites.append(SpriteInstance(position: SIMD4(p2.float, 17 * scale * pulse), color: SIMD4(0.32, 1.55, 0.88, 1.0)))
            if scene.options.showMarkers {
                if let s1 = scene.pose.project(p1, aspect: aspect) {
                    scene.labels.append(SceneLabel(
                        id: "rdv-burn1",
                        text: String(format: "Burn 1 · %.1f m/s", sol.burn1DeltaVMPS),
                        point: s1,
                        offset: -0.024,
                        style: .node,
                        body: nil
                    ))
                }
                if let s2 = scene.pose.project(p2, aspect: aspect) {
                    scene.labels.append(SceneLabel(
                        id: "rdv-burn2",
                        text: String(format: "Burn 2 · %.1f m/s", sol.burn2DeltaVMPS),
                        point: s2,
                        offset: -0.024,
                        style: .station,
                        body: nil
                    ))
                }
            }
        }
    }
}
