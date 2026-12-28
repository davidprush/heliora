import Foundation
import HelioraCore
import simd

// MARK: - 1.13.0 Phase A Metal Rendering: Orbit-to-Surface Plasma/Retro, Interstellar Comet & 3D Flight-Path Replay

extension SceneBuilder {
    /// Renders glowing atmospheric entry plasma sheath, thermal ablation wake, powered descent retro-torch plume,
    /// ground-effect dust/ice kickup, and outpost landing pad beacon when Orbit-to-Surface descent is active.
    func addOrbitToSurfaceEffects(_ sim: Simulation, camera: Vec3, aspect: Double, scale: Float, clock: Double, to scene: inout RenderScene) {
        let engine = sim.orbitToSurface
        guard engine.isActive else { return }
        let t = engine.telemetry
        let ship = sim.shipState.position - camera
        let forward = sim.ship.attitude.act(Vec3(1, 0, 0)).normalizedOrZero
        let up = sim.ship.attitude.act(Vec3(0, 0, 1)).normalizedOrZero
        let right = sim.ship.attitude.act(Vec3(0, 1, 0)).normalizedOrZero

        // 1. Glowing shock-cone plasma sheath & thermal ablation trail during atmospheric entry / aerobraking.
        if t.plasmaSheathIntensity > 0.02 {
            let p = Float(t.plasmaSheathIntensity)
            let isMars = t.world == .mars
            let coreColor: SIMD3<Float> = isMars ? [1.65, 0.72, 0.24] : [1.45, 0.88, 0.36]
            let ionColor: SIMD3<Float> = isMars ? [1.25, 0.42, 0.88] : [0.55, 0.92, 1.45]

            // Nose stagnation bow shock cap & glowing plasma envelope wrapping the hull
            let noseOrigin = (ship + forward * 0.026).float
            scene.plumes.append(PlumeInstance(
                origin: SIMD4(noseOrigin, 0.26 * (0.65 + 0.55 * p)),
                axis: SIMD4((-forward).float, 0.036 * (0.75 + 0.45 * p)),
                color: SIMD4(coreColor, 1.35 * p),
                shape: SIMD4(4, 3.8, 3.4, p)
            ))
            // Outer ionized shock cone
            scene.plumes.append(PlumeInstance(
                origin: SIMD4((ship + forward * 0.032).float, 0.42 * (0.7 + 0.5 * p)),
                axis: SIMD4((-forward).float, 0.056 * (0.8 + 0.4 * p)),
                color: SIMD4(ionColor, 0.88 * p),
                shape: SIMD4(4, 6.2, 4.1, p)
            ))
            // Luminous thermal ablation wake trailing aft
            let wakeOrigin = (ship - forward * 0.014).float
            scene.plumes.append(PlumeInstance(
                origin: SIMD4(wakeOrigin, 0.85 * (0.5 + 0.6 * p)),
                axis: SIMD4((-forward).float, 0.024),
                color: SIMD4([1.55, 0.58, 0.18], 1.15 * p),
                shape: SIMD4(3, 8.5, 0, p)
            ))
            // Heat shimmer distortion behind the hull
            scene.hotGas.append(HotGas(
                from: wakeOrigin,
                to: wakeOrigin - forward.float * 0.34,
                near: 0.020,
                far: 0.044,
                strength: min(1.0, p * 1.15),
                seed: 19.0
            ))
            // Incandescent ablation sparks streaming aft
            for i in 0..<14 {
                let f = Double(i) / 14.0
                let phase = (f + clock * 0.45).truncatingRemainder(dividingBy: 1.0)
                let back = 0.018 + phase * 0.32
                let spread = 0.008 + phase * 0.032
                let ang = Double(i) * 2.39996
                let sparkPos = ship - forward * back + (right * cos(ang) + up * sin(ang)) * spread
                let heat = Float(1.0 - phase) * p
                scene.sprites.append(SpriteInstance(
                    position: SIMD4(sparkPos.float, (5.5 + 6.0 * (1.0 - Float(phase))) * scale),
                    color: SIMD4(1.4 * heat, 0.72 * heat, 0.25 * heat, 0.9 * heat)
                ))
            }
        }

        // 2. Powered descent retro-torch plume & ground-effect regolith / ice kickup.
        if t.retroThrottle > 0.02 {
            let thr = Float(t.retroThrottle)
            let nozzle = (ship - forward * 0.016).float
            scene.plumes.append(PlumeInstance(
                origin: SIMD4(nozzle, 0.14 * (0.5 + 0.6 * thr)),
                axis: SIMD4((-forward).float, 0.008),
                color: SIMD4(0.18, 0.56, 1.48, 1.45 * thr),
                shape: SIMD4(0, 2.3, Float(min(1, t.airDensityKgM3 * 12)), thr)
            ))
            if t.groundEffectDust > 0.05 {
                let dust = Float(t.groundEffectDust)
                let dustTint: SIMD3<Float> = t.world == .mars ? [0.92, 0.52, 0.30]
                    : t.world == .titan ? [0.95, 0.72, 0.34]
                    : t.world == .europa ? [0.76, 0.92, 1.15]
                    : [0.76, 0.76, 0.78]
                let groundPt = ship - up * 0.025
                for i in 0..<6 {
                    let ang = Double(i) * (.pi / 3.0) + clock * 0.2
                    let radial = (right * cos(ang) + forward * sin(ang)).normalizedOrZero
                    scene.plumes.append(PlumeInstance(
                        origin: SIMD4((groundPt + radial * 0.006).float, 0.065 * dust),
                        axis: SIMD4((radial * 0.85 + up * 0.35).normalizedOrZero.float, 0.018),
                        color: SIMD4(dustTint, 0.85 * dust),
                        shape: SIMD4(2, Float(i) * 1.9, 0, 0)
                    ))
                }
            }
        }
    }

    /// Renders hyperbolic interstellar visitor 2I/2549 Borealis (e = 1.62) with bright cyan-teal coma,
    /// straight anti-solar ion tail, curved golden-white dust tail, and hyperbolic trajectory arc.
    func addInterstellarCometBorealis(_ sim: Simulation, camera: Vec3, aspect: Double, scale: Float, to scene: inout RenderScene) {
        let comet = InterstellarComet.borealis2549
        let cState = comet.state(at: sim.time)
        let head = cState.position - camera
        let dist = head.length
        guard dist < 60_000_000 else { return }

        let tails = comet.tails(at: sim.time)
        let h = head.float
        let coma = Float(tails.coma)
        let power: Float = 1.75

        func makeTail(_ axis: Vec3, _ bend: Vec3, kind: Float, color: SIMD3<Float>, brightness: Float) -> CometInstance {
            let middle = axis * 0.5 + bend * 0.25
            let half = max(middle.length, (axis + bend - middle).length) * 1.25 + Double(coma) * 1.6
            return CometInstance(
                bounds: SIMD4((head + middle).float, Float(half)),
                head: SIMD4(h, coma),
                axis: SIMD4(axis.float, kind),
                bend: SIMD4(bend.float, 73.1),
                color: SIMD4(color, brightness)
            )
        }

        // Golden-white curved dust tail, vivid cyan-teal anti-solar ion tail, and intense extrasolar coma core.
        scene.comets.append(makeTail(tails.dust, tails.dustBend, kind: 0, color: [1.12, 0.90, 0.56], brightness: 1.38 * power))
        scene.comets.append(makeTail(tails.ion, .zero, kind: 1, color: [0.10, 0.92, 1.55], brightness: 1.65 * power))
        scene.comets.append(CometInstance(
            bounds: SIMD4(h, coma * 5.8),
            head: SIMD4(h, coma),
            axis: SIMD4(0, 0, 0, 2),
            bend: .zero,
            color: SIMD4(0.68, 0.98, 1.18, 1.55 * power)
        ))
        // Radiant nucleus core glint
        scene.sprites.append(SpriteInstance(position: SIMD4(h, 26 * scale), color: SIMD4(0.75, 1.05, 1.40, 1.0)))

        // Draw hyperbolic trajectory arc (unbound e = 1.62) in translucent cyan-teal
        if scene.options.showOrbits || scene.options.showTrajectory {
            let arc = comet.trajectoryArc(around: sim.time, spanDays: 36.0, count: 64).map { $0 - camera }
            polyline(arc, alpha: { i in
                let u = Float(i) / 64.0
                return 0.55 * sin(u * .pi)
            }, color: [0.20, 0.92, 1.0], width: 1.6, scale: scale, to: &scene)
        }

        if scene.options.showMarkers, let s = scene.pose.project(head, aspect: aspect) {
            let labelText = String(format: "2I/2549 Borealis · e=%.2f · v∞=%.1f km/s", comet.eccentricity, comet.hyperbolicExcessKmS)
            scene.labels.append(SceneLabel(id: "interstellar-comet-borealis", text: labelText, point: s, offset: -0.022, style: .landmark, body: nil))
        }
    }

    /// Renders the scrubbable 3D flight-path replay trajectory ribbon, plasma-colored entry segment,
    /// and active scrub-head marker integrated with Cinema Mode.
    func addFlightPathReplayRibbon(_ sim: Simulation, camera: Vec3, aspect: Double, scale: Float, to scene: inout RenderScene) {
        let replay = sim.flightReplay
        guard replay.isActive, replay.keyframes.count >= 2 else { return }
        let origin = sim.ephemeris[replay.referenceBody].position - camera
        let pts = replay.keyframes.map { origin + $0.localPosition }

        // Split ribbon into orbital (cyan), atmospheric plasma (fiery amber), and powered descent (emerald) segments
        for i in 0..<(pts.count - 1) {
            let k = replay.keyframes[i]
            let color: SIMD3<Float>
            if k.plasmaIntensity > 0.15 {
                color = [1.0, 0.56, 0.18]
            } else if k.throttle > 0.15 {
                color = [0.28, 0.94, 0.58]
            } else {
                color = [0.24, 0.80, 1.0]
            }
            let u = Double(i) / Double(pts.count - 1)
            let isBehindScrub = u <= replay.scrubProgress
            let alpha: Float = isBehindScrub ? 0.95 : 0.42
            let width: Float = isBehindScrub ? 3.2 : 1.8
            polyline([pts[i], pts[i + 1]], alpha: { _ in alpha }, color: color, width: width, scale: scale, to: &scene)
        }

        // Keyframe milestone pips along the 3D ribbon
        for (idx, k) in replay.keyframes.enumerated() where idx % 8 == 0 {
            let p = origin + k.localPosition
            let tint: SIMD3<Float> = k.plasmaIntensity > 0.15 ? [1.2, 0.65, 0.25] : [0.35, 0.90, 1.15]
            scene.sprites.append(SpriteInstance(position: SIMD4(p.float, 8.5 * scale), color: SIMD4(tint, 0.85)))
        }

        // Active scrub-head marker beacon + label
        if let sample = replay.sample() {
            let headPos = origin + sample.localPosition
            scene.sprites.append(SpriteInstance(position: SIMD4(headPos.float, 20.0 * scale), color: SIMD4(1.0, 0.92, 0.45, 1.0)))
            if scene.options.showMarkers, let s = scene.pose.project(headPos, aspect: aspect) {
                let txt = String(format: "Replay %.0f%% · %@ · %.0f km", sample.scrubProgress * 100.0, sample.phaseLabel, sample.altitudeKm)
                scene.labels.append(SceneLabel(id: "flight-replay-head", text: txt, point: s, offset: -0.024, style: .ship, body: nil))
            }
        }
    }
}
