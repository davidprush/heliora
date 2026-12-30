import HelioraCore
import simd

/// View modes for the Heliora 1.14.0 Jovian System showcase.
public enum JovianViewMode: String, CaseIterable, Sendable, Identifiable {
    case auroraAndGRS
    case faintRingBacklit
    case galileanMoons
    case shadowTransit
    case ioPlasmaTorus

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .auroraAndGRS: return "GRS & Polar Aurora"
        case .faintRingBacklit: return "Faint Ring (Backlit)"
        case .galileanMoons: return "Galilean Moons"
        case .shadowTransit: return "Shadow Transit"
        case .ioPlasmaTorus: return "Io Plasma Torus"
        }
    }
}

public extension SceneBuilder {
    /// Builds a dedicated, physically accurate Jovian System scene for live showcase, captures, and M1 benchmarking.
    func jovianShowcase(
        mode: JovianViewMode,
        at time: SimulationTime,
        size: SIMD2<Float>,
        options: RenderOptions,
        clock: Double,
        avoidRightOverlay: Bool = false
    ) -> RenderScene {
        let sky = EphemerisSnapshot(time: time)
        let jup = Catalog.body(.jupiter)
        let jPos = sky[.jupiter].position
        let sunDir = (-jPos).normalizedOrZero
        let jOrient = jup.orientation(at: time)
        let jPole = jOrient.act(Vec3(0, 0, 1)).normalizedOrZero
        let right = jPole.cross(sunDir).normalizedOrZero

        if mode == .galileanMoons {
            return galileanMoonsCloseup(at: time, sky: sky, jPole: jPole, sunDir: sunDir, size: size, options: options, clock: clock)
        }

        let camPos: Vec3
        let lookTarget: Vec3
        let fov: Double

        switch mode {
        case .auroraAndGRS:
            // Sunlit 3/4 vantage framing Great Red Spot (~22° S, System III) & UV north polar aurora cleanly above the throttle HUD.
            let camDir = (sunDir * 0.70 + right * 0.69 + jPole * 0.16).normalizedOrZero
            camPos = jPos + camDir * (jup.radius * 6.15)
            lookTarget = jPos - jPole * (jup.radius * 0.14)
            fov = 34
        case .faintRingBacklit:
            // Grazing backlit (~159° phase, ~4.7° above ring plane) forward-scattering vantage for Jupiter's faint main, halo & gossamer rings.
            let camDir = (-sunDir * 0.935 + right * 0.345 + jPole * 0.082).normalizedOrZero
            camPos = jPos + camDir * (jup.radius * 5.85)
            lookTarget = jPos - jPole * (jup.radius * 0.12)
            fov = 35
        case .shadowTransit:
            // Near the Sun–Io–Jupiter line, offset just enough that Io and its umbra are separated and both large in the main view.
            let ioPos = sky[.io].position
            let ioFromJup = ioPos - jPos
            var transitSide = ioFromJup - sunDir * ioFromJup.dot(sunDir)
            if transitSide.length < 1 { transitSide = right }
            transitSide = transitSide.normalizedOrZero
            let lat = 20.0 * Double.pi / 180, az = -20.0 * Double.pi / 180
            let camDir = (sunDir * cos(lat) * cos(az) + transitSide * cos(lat) * sin(az) + jPole * sin(lat)).normalizedOrZero
            camPos = jPos + camDir * (jup.radius * 6.8)
            let shadow = Self.shadowPoint(of: ioPos, on: jPos, radius: jup.radius, sunDir: sunDir)
            // Aim between Io and its shadow, then lift the view so Jupiter stays above the shadow card and throttle.
            let aim = (shadow + ioPos) * 0.5
            let viewForward = (aim - camPos).normalizedOrZero
            let viewUp = (jPole - viewForward * jPole.dot(viewForward)).normalizedOrZero
            lookTarget = aim - viewUp * (jup.radius * 0.42)
            fov = 38
        case .ioPlasmaTorus:
            // Elevated wide orbital vantage showcasing Jupiter, the 9.6° tilted Io plasma torus, and Galilean moons cleanly above the throttle HUD.
            let camDir = (sunDir * 0.42 + right * 0.74 + jPole * 0.52).normalizedOrZero
            camPos = jPos + camDir * (jup.radius * 16.0)
            lookTarget = jPos - jPole * (jup.radius * 0.38)
            fov = 44
        case .galileanMoons:
            fatalError("Handled above")
        }

        let finalCamPos: Vec3
        let finalLookTarget: Vec3
        if avoidRightOverlay {
            let baseOffset = camPos - jPos
            finalCamPos = jPos + baseOffset * 1.24
            let baseFwd = (lookTarget - finalCamPos).normalizedOrZero
            let camRight = baseFwd.cross(jPole).normalizedOrZero
            finalLookTarget = lookTarget + camRight * (jup.radius * 1.05)
        } else {
            finalCamPos = camPos
            finalLookTarget = lookTarget
        }
        let forward = (finalLookTarget - finalCamPos).normalizedOrZero
        let pose = CameraPose(position: finalCamPos, forward: forward, up: jPole, fieldOfView: fov, near: jup.radius * 0.002)
        var scene = begin(pose, size: size, options: options, clock: clock)

        // Add Jupiter and all 4 Galilean moons with real ephemeris positions, shadow occluders, auroras, faint ring & Io plasma torus.
        let jovianFamily: [BodyID] = [.jupiter, .io, .europa, .ganymede, .callisto]
        for id in jovianFamily {
            let b = Catalog.body(id)
            let center = sky[id].position - finalCamPos
            let bSun = (-sky[id].position).normalizedOrZero
            let dist = center.length
            guard dist > 1e-3 else { continue }
            var s = BodyAppearance.of(id).instance(
                center: center.float,
                radius: Float(b.radius),
                orientation: b.orientation(at: time),
                sun: bSun.float,
                time: Float(clock),
                ring: b.ring
            )
            SkyEffects.shade(&s, id, in: sky)
            let figure = b.figure
            if figure.flattening > 0 {
                let grow = Float(figure.equatorial / b.radius)
                s.center.w *= grow; s.ring.x /= grow; s.ring.y /= grow; s.ground.w = Float(figure.flattening)
            }
            if let g = LandformList.shared.ranges[id] {
                s.ground = SIMD4(Float(g.lowerBound), Float(g.count), Float(b.radius), s.ground.w)
            }
            scene.spheres.append(s)
            if BodyAppearance.of(id).air != nil { scene.airs.append(s) }
            if let ring = b.ring {
                if ring.kind == .dust { scene.dustRings.append(s) } else { scene.rings.append(s) }
            }
            if options.showEffects {
                if let a = SkyEffects.aurora(id, center: center, radius: b.radius, orientation: b.orientation(at: time), sun: bSun, wind: SolarWind.around(id, in: sky)) {
                    scene.auroras.append(a)
                }
                if id == .jupiter && mode != .faintRingBacklit {
                    let ioOffset = sky[.io].position - jPos
                    scene.plasmaTori.append(SkyEffects.ioPlasmaTorus(center: center, radius: b.radius, orientation: b.orientation(at: time), ioOffset: ioOffset, clock: clock))
                }
                scene.plumes += SkyEffects.jets(id, center: center, scale: 1.0, orientation: b.orientation(at: time), sun: bSun)
            }
        }

        // Add subtle projected labels for the Galilean moons when in view.
        let aspect = Double(size.x / max(size.y, 1))
        for id in [BodyID.io, .europa, .ganymede, .callisto] {
            let p = sky[id].position - finalCamPos
            if let pt = pose.project(p, aspect: aspect), pt.x > 0.08, pt.x < 0.92, pt.y > 0.14, pt.y < 0.84 {
                scene.labels.append(SceneLabel(id: id.rawValue, text: Catalog.body(id).name, point: pt, offset: 0.018, style: .moon, body: id))
            }
        }

        sort(&scene)
        return scene
    }

    /// Point where the moon's shadow meets Jupiter's sunlit cloud tops, from the real Sun direction.
    static func shadowPoint(of moon: Vec3, on jupiter: Vec3, radius: Double, sunDir: Vec3) -> Vec3 {
        let dir = -sunDir
        let oc = moon - jupiter
        let bq = oc.dot(dir)
        let disc = bq * bq - (oc.dot(oc) - radius * radius)
        guard disc > 0 else { return jupiter }
        let t = -bq - disc.squareRoot()
        return moon + dir * t
    }

    /// Close-up sunlit lineup of all four Galilean moons (Io, Europa, Ganymede, Callisto) framed cleanly above the throttle HUD.
    private func galileanMoonsCloseup(
        at time: SimulationTime,
        sky: EphemerisSnapshot,
        jPole: Vec3,
        sunDir: Vec3,
        size: SIMD2<Float>,
        options: RenderOptions,
        clock: Double
    ) -> RenderScene {
        let up = Vec3(0, 0, 1)
        let right = Vec3(1, 0, 0)
        let camPos = Vec3(0, -14.5, -0.35)
        let lookTarget = Vec3(0, 0, -0.55)
        let pose = CameraPose(position: camPos, forward: (lookTarget - camPos).normalizedOrZero, up: up, fieldOfView: 34, near: 0.1)
        var scene = begin(pose, size: size, options: options, clock: clock)
        scene.frame.options.w = 0.08

        let light = (Vec3(0.58, -0.76, 0.28)).normalizedOrZero
        let moons: [(BodyID, Double, Double, Double)] = [
            (.io, -3.15, 0.15, 0.82),
            (.europa, -1.05, 0.15, 0.82),
            (.ganymede, 1.05, 0.15, 0.82),
            (.callisto, 3.15, 0.15, 0.82),
        ]
        let aspect = Double(size.x / max(size.y, 1))
        for (id, xOff, zOff, radius) in moons {
            let b = Catalog.body(id)
            let worldPos = right * xOff + up * zOff
            let center = worldPos - camPos
            var s = BodyAppearance.of(id).instance(
                center: center.float,
                radius: Float(radius),
                orientation: b.orientation(at: time),
                sun: light.float,
                time: Float(clock),
                ring: nil
            )
            if let g = LandformList.shared.ranges[id] {
                s.ground = SIMD4(Float(g.lowerBound), Float(g.count), Float(b.radius), s.ground.w)
            }
            scene.spheres.append(s)
            if BodyAppearance.of(id).air != nil { scene.airs.append(s) }
            if let pt = pose.project(center, aspect: aspect) {
                scene.labels.append(SceneLabel(id: id.rawValue, text: b.name, point: pt, offset: 0.075, style: .moon, body: id))
            }
        }
        sort(&scene)
        return scene
    }
}
