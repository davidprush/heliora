import CoreGraphics
import Foundation
import HelioraCore
import HelioraMetal
import HelioraUI
import simd

/// The sky of 1.6.0: pictures of it, timed views and the live check.
enum ObservatoryStages {
    /// Places used as a yardstick, J2000, in degrees. They are published textbook values, typed in apart from the bundled files.
    static let yardstick: [(id: String, ra: Double, dec: Double)] = [
        ("Sirius", 101.28716, -16.71612), ("Vega", 279.23473, 38.78369), ("Polaris", 37.95456, 89.26411), ("Betelgeuse", 88.79294, 7.40706), ("Rigel", 78.63447, -8.20164), ("Alpha Centauri", 219.90206, -60.83399),
        ("M31", 10.68479, 41.26907), ("M42", 83.82208, -5.39111), ("M45", 56.75, 24.1167), ("LMC", 80.89417, -69.75611)
    ]

    /// Where the app puts one of them, as a direction in the world frame.
    static func direction(_ id: String) -> Vec3? { DeepSkyObject.find(id)?.direction ?? SkyData.stars?.star(named: id)?.direction }

    /// How far each one lies from its true place, in degrees: in the catalogue, and in a finished picture.
    /// For a star the picture is really drawn and the middle of its light is measured. For a wide object the graphics chip's own matrix is used.
    static func errors(_ renderer: Renderer) throws -> [(id: String, catalogue: Double, drawn: Double)] {
        let builder = SceneBuilder(), wide = 1600, high = 1000, aspect = Double(wide) / Double(high), field = 6.0
        var plain = RenderOptions(); plain.bloom = 0
        return try yardstick.map { y in
            guard let d = direction(y.id) else { throw RendererError.render("\(y.id) is missing from the sky") }
            let truth = SkyFrame.direction(ra: y.ra, dec: y.dec)
            // The camera looks to one side, so the star stands away from the middle.
            let pose = CameraPose(position: .zero, forward: (truth + truth.cross(Vec3(0.3, 0.5, 0.8)).normalizedOrZero * 0.022).normalizedOrZero, up: SkyFrame.celestialPole, fieldOfView: field, near: 0.002)
            let scene = builder.openSky(pose, size: [Float(wide), Float(high)], options: plain)
            var p = scene.drawnPoint(d)
            if DeepSkyObject.find(y.id) == nil {
                guard let e = pose.project(truth, aspect: aspect), let middle = brightMiddle(try renderer.image(scene, width: wide, height: high), near: SIMD2(e.x * Double(wide), e.y * Double(high)), reach: 40) else { throw RendererError.render("\(y.id) was not drawn") }
                p = SIMD2(middle.x / Double(wide), middle.y / Double(high))
            }
            let t = tan(field.radians / 2), right = pose.forward.cross(pose.up).normalizedOrZero, up = right.cross(pose.forward)
            let seen = (pose.forward + right * ((p.x * 2 - 1) * t * aspect) + up * ((1 - p.y * 2) * t)).normalizedOrZero
            return (y.id, SkyFrame.separation(d, truth), SkyFrame.separation(seen, truth))
        }
    }

    /// Middle of the bright light in a square around a point, in pixels.
    private static func brightMiddle(_ image: CGImage, near: SIMD2<Double>, reach: Int) -> SIMD2<Double>? {
        let w = image.width, h = image.height
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        guard let c = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        var sum = SIMD2<Double>.zero, light = 0.0
        for y in max(0, Int(near.y) - reach)..<min(h, Int(near.y) + reach) {
            for x in max(0, Int(near.x) - reach)..<min(w, Int(near.x) + reach) {
                let i = (y * w + x) * 4, v = max(0, Double(bytes[i]) + Double(bytes[i + 1]) + Double(bytes[i + 2]) - 330)
                sum += SIMD2(Double(x) + 0.5, Double(y) + 0.5) * v; light += v
            }
        }
        return light > 0 ? sum / light : nil
    }

    /// Views used for pictures and for timing. `clock` moves each one a little.
    static func scenes(_ builder: SceneBuilder, size: SIMD2<Float>, options: RenderOptions) -> [(String, () -> (Double) -> RenderScene)] {
        var list: [(String, () -> (Double) -> RenderScene)] = []
        for p in ExplorationPreset.allCases where p.isObservatory {
            for i in p.views.indices {
                list.append(("1.6.0 \(p.title), \(p.views[i].name)", { let m = AppModel(still: true); m.explore(p); m.chooseView(i); return { t in m.playDeck(1.0 / 60); return m.deckScene(size) } }))
            }
        }
        list.append(("1.6.0 Every sky overlay from Earth orbit", { let sim = Simulation(); var o = options; o.sky = .all
            return { t in sim.step(realSeconds: 1.0 / 60); var rig = CameraRig.flight(.chase); rig.yaw += t * 0.24; return builder.flight(sim, rig: rig, size: size, options: o, clock: t) } }))
        list.append(("1.6.0 Solar Orrery with every sky overlay", { let sim = Simulation(); var o = options; o.sky = .all
            return { t in var rig = CameraRig.orrery; rig.yaw += t * 0.12; return builder.orrery(sim, rig: rig, focus: .sol, size: size, options: o, clock: t) } }))
        for id in ["M31", "M42", "M45", "LMC", "M51", "M8"] {
            list.append(("1.6.0 Telescope, \(id)", { let d = DeepSkyObject.find(id)!, power = Telescope.fitting(arcseconds: d.major * 60, share: 0.72); return { t in builder.telescope(deepSky: d, power: power, size: size, options: options, clock: t) } }))
        }
        return list
    }

    /// Flies through the new sky in the live window and compares it with the yardstick.
    static func check(_ m: AppModel, draw: (String) throws -> Void) throws {
        func fail(_ why: String) -> RendererError { .render(why) }
        guard let stars = SkyData.stars, stars.stars.count > 9_000, SkyData.constellations.count == 88 else { throw fail("the star catalogue did not load") }
        SelfCheck.log("Star catalogue: \(stars.stars.count) stars, \(SkyData.constellations.count) constellations, \(DeepSkyObject.all.count) deep-sky objects")
        for e in try errors(try Renderer()) {
            SelfCheck.log(String(format: "%@: catalogue %.4f°, drawn %.4f° from J2000", e.id, e.catalogue, e.drawn))
            guard e.catalogue <= 0.05, e.drawn <= 0.05 else { throw fail("\(e.id) is out of place") }
        }
        m.returnToFlight(); m.tab = .flight
        let flown = m.simulation.saved, chosen = m.sky, size = SIMD2<Float>(1280, 800)
        // Each switch adds its own lines or names, and takes them away again.
        // A single view may hold no bright star, so the camera looks all the way round.
        let camera = m.flightCamera
        func around(_ on: SkyOverlays) -> (lines: Int, names: Int) {
            m.sky = on
            var sum = (lines: 0, names: 0)
            for i in 0..<8 {
                m.flightCamera = camera; m.flightCamera.yaw += Double(i) * .pi / 4
                let s = m.deckScene(size)
                sum.lines += s.skyLineCount; sum.names += s.labels.count
            }
            m.flightCamera = camera
            return sum
        }
        let bare = around(.none)
        for (name, only, hasLines) in [("Constellations", SkyOverlays(constellations: true), true), ("Equatorial grid", SkyOverlays(equatorial: true), true), ("Ecliptic grid", SkyOverlays(ecliptic: true), true), ("Names", SkyOverlays(names: true), false)] {
            let s = around(only)
            SelfCheck.log("\(name), all the way round: \(s.lines - bare.lines) more lines, \(s.names - bare.names) more names")
            guard s.names > bare.names, hasLines == (s.lines > bare.lines), m.settings.sky == only else { throw fail("\(name) did not appear") }
            try draw(name)
        }
        guard around(.none) == bare else { throw fail("the sky switches stayed on") }
        for id in ["M31", "M42", "M45", "LMC", "NGC 5139", "M1"] {
            m.turnTelescope(to: id)
            guard let v = m.deepSkyView, v.object.id == id, v.isDrawn else { throw fail("the telescope did not show \(id)") }
            SelfCheck.log("Telescope, \(v.object.name): RA \(SkyFrame.text(ra: v.object.ra)), Dec \(SkyFrame.text(dec: v.object.dec)), \(v.object.constellation), magnitude \(v.object.magnitude), \(v.object.sizeText), \(v.object.distanceText)")
            try draw("Telescope, \(id)")
        }
        m.turnTelescope(to: nil)
        for p in ExplorationPreset.allCases where p.isObservatory {
            m.explore(p)
            for i in p.views.indices { m.chooseView(i); try draw(p.title) }
            m.returnToFlight()
            guard m.deck == .flight, m.sky == .none else { throw fail("\(p.title) did not close") }
        }
        guard m.simulation.saved == flown else { throw fail("the flight changed in the observatory") }
        m.sky = chosen
        SelfCheck.log("Flight unchanged after the observatory")
    }
}
