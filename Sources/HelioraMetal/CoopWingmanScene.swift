import Foundation
import HelioraCore
import simd

// MARK: - Multi-Mac LAN Co-Op Allied Wingman Formation Rendering (1.13.0 Phase B, Non-Combat)

extension SceneBuilder {
    /// Renders an allied ISV Meridian wingman in echelon formation with D-He3 fusion torch plume,
    /// navigation strobes, and subtle cyan formation-link telemetry when LAN Co-Op wingman mode is active.
    func addCoopWingmanFormation(_ sim: Simulation, camera: Vec3, aspect: Double, scale: Float, clock: Double, to scene: inout RenderScene) {
        let coop = sim.coopDeck
        guard coop.wingmanFormation, scene.showsShip else { return }
        let shipWorld = sim.shipState.position
        let att = sim.ship.attitude
        let offsetKm = att.act(coop.wingmanOffsetMeters / 1000.0)
        let wingmanWorld = shipWorld + offsetKm
        let wingmanRel = wingmanWorld - camera
        guard wingmanRel.length < 4.0 else { return }

        let light = Eclipse.sunlight(at: wingmanWorld, in: sim.ephemeris)
        let ref = sim.ship.reference
        scene.structures.append(SceneBuilder.structure(
            .wingmanMeridian,
            at: wingmanRel,
            attitude: att,
            sun: (-wingmanWorld).normalizedOrZero,
            share: max(light.view.share, 0.72),
            planet: sim.ephemeris[ref].position - wingmanWorld,
            radius: Catalog.body(ref).radius,
            tint: BodyAppearance.of(ref).tint,
            turn: 0,
            clock: clock,
            shadow: false
        ))

        // Allied wingman blue-white D-He3 torch plume matching lead throttle (minimum cruise glow 0.35)
        let axes = (att.act([1, 0, 0]).float, att.act([0, 1, 0]).float, att.act([0, 0, 1]).float)
        let wingThrottle = Float(max(sim.driveThrottle, 0.38))
        SceneBuilder.torch(wingThrottle, air: 0, origin: wingmanRel.float, axes: axes, to: &scene)

        // Subtle green & cyan formation navigation strobes on wingtips
        let pulse: Float = 0.75 + 0.25 * sin(Float(clock) * 4.5)
        let portTip = wingmanRel + att.act(Vec3(-0.012, 0.015, 0.002))
        let stbdTip = wingmanRel + att.act(Vec3(-0.012, -0.015, 0.002))
        scene.sprites.append(SpriteInstance(position: SIMD4(portTip.float, 8.5 * scale), color: SIMD4(0.24 * pulse, 1.15 * pulse, 0.62 * pulse, 0.95)))
        scene.sprites.append(SpriteInstance(position: SIMD4(stbdTip.float, 8.5 * scale), color: SIMD4(0.24 * pulse, 0.88 * pulse, 1.25 * pulse, 0.95)))

        // Translucent cyan formation-sync vector between lead and wingman
        let leadRel = shipWorld - camera
        polyline([leadRel, wingmanRel], alpha: { _ in 0.32 }, color: [0.22, 0.86, 1.0], width: 1.2, scale: scale, to: &scene)

        if scene.options.showMarkers, let s = scene.pose.project(wingmanRel + att.act(Vec3(0, 0, 0.012)), aspect: aspect) {
            let rangeM = Int(coop.wingmanOffsetMeters.length.rounded())
            scene.labels.append(SceneLabel(id: "coop-wingman-horizon", text: "ISV Horizon · Wingman · \(rangeM) m", point: s, offset: -0.016, style: .ship, body: nil))
        }
    }
}
