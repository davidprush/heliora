import Foundation
import HelioraCore
import simd

/// Light and matter around bodies: shadows cast by neighbours, comet tails, ice jets and auroras.
enum SkyEffects {
    // MARK: Shadows

    /// Tells the shader where the Sun is and which neighbours stand in its way.
    static func shade(_ s: inout SphereInstance, _ id: BodyID, in sky: EphemerisSnapshot) {
        let body = Catalog.body(id), sun = sky[id].position.length
        guard sun > 0 else { return }
        s.disc = SIMD4(Float(asin(min(1, Catalog.body(.sol).radius / sun))), Float(body.figure.equatorial / sun), 0, 0)
        let found = Eclipse.occluders(on: id, in: sky)
        guard !found.isEmpty else { return }
        var list = [SIMD4<Float>](repeating: .zero, count: 4)
        for (i, o) in found.enumerated() { list[i] = SIMD4((o.offset / body.figure.equatorial).float, Float(o.radius / body.figure.equatorial)) }
        s.occluders = (list[0], list[1], list[2], list[3])
        s.disc.z = Float(found.count)
        s.disc.w = found[0].id == .earth ? 1 : 0
    }

    // MARK: Comets

    /// A comet's halo and tails. The scale turns kilometres into scene units; the bright point is drawn when the halo is small.
    static func comet(_ id: BodyID, head: Vec3, tails t: CometTails, scale: Double) -> [CometInstance] {
        guard t.isActive else { return [] }
        // From deep inside the coma only a thin haze is left around the viewer.
        let deep = Float((head.length / max(t.coma * scale * 0.9, 1e-9)).clamped(0.05, 1))
        let h = head.float, coma = Float(t.coma * scale), power = Float(min(1.7, 0.30 + 0.75 * t.activity.squareRoot())) * deep, seed = Float(Catalog.position(of: id)) * 1.37
        func tail(_ axis: Vec3, _ bend: Vec3, kind: Float, color: SIMD3<Float>, brightness: Float) -> CometInstance {
            let a = axis * scale, b = bend * scale, middle = a * 0.5 + b * 0.25, half = max(middle.length, (a + b - middle).length) * 1.22 + Double(coma) * 1.5
            return CometInstance(bounds: SIMD4((head + middle).float, Float(half)), head: SIMD4(h, coma), axis: SIMD4(a.float, kind), bend: SIMD4(b.float, seed), color: SIMD4(color, brightness))
        }
        // The haze right around the viewer hides both tails there, and drawing them would fill the picture for nothing.
        let gas = CometInstance(bounds: SIMD4(h, coma * 6), head: SIMD4(h, coma), axis: SIMD4(0, 0, 0, 2), bend: .zero, color: SIMD4(1, 1, 1, power))
        if head.length < t.coma * scale * 0.1 { return [gas] }
        return [
            tail(t.dust, t.dustBend, kind: 0, color: [1.08, 0.86, 0.56], brightness: 0.62 * power),
            tail(t.ion, .zero, kind: 1, color: [0.14, 0.72, 1.50], brightness: 0.68 * power),
            gas
        ]
    }

    // MARK: Ice jets

    /// Jets from the south polar cracks of Enceladus, and one faint plume on Europa.
    static func jets(_ id: BodyID, center: Vec3, scale: Double, orientation q: simd_quatd, sun: Vec3) -> [PlumeInstance] {
        let body = Catalog.body(id)
        // Fine ice scatters light forwards, so the jets are brightest with the Sun behind them.
        let forward = Float(pow(max(0, center.normalizedOrZero.dot(sun.normalizedOrZero)), 3))
        func jet(_ latitude: Double, _ longitude: Double, lean: Double, height: Double, width: Double, color: SIMD3<Float>, brightness: Float, seed: Float) -> PlumeInstance {
            let a = latitude.radians, o = longitude.radians, out = Vec3(cos(a) * cos(o), cos(a) * sin(o), sin(a)), side = out.anyPerpendicular
            let axis = q.act((out + side * lean).normalizedOrZero), base = center + q.act(out) * body.radius * scale * 0.998
            return PlumeInstance(origin: SIMD4(base.float, Float(height * scale)), axis: SIMD4(axis.float, Float(width * scale)), color: SIMD4(color, brightness * (0.55 + 2.2 * forward)), shape: SIMD4(2, seed, 0, 0))
        }
        let ice = SIMD3<Float>(0.70, 0.86, 1.0)
        switch id {
        case .enceladus:
            // The gas stands over the same cracks that throw up the grains.
            return Vent.of(.enceladus).enumerated().map { i, v in jet(v.latitude, v.longitude, lean: 0.08 * Double(i - 2), height: 480 + 840 * (v.speed - 0.18) / 0.15 * 0.45, width: 60, color: [0.76, 0.94, 1.18], brightness: 1.45, seed: Float(i) * 3.1) }
                + [jet(-86, 0, lean: 0, height: 700, width: 195, color: [0.68, 0.90, 1.15], brightness: 0.72, seed: 17)]
        case .io:
            // Umbrellas of gas and ash, blue-white in the sunlight, over vents that glow.
            func umbrella(_ v: Vent) -> [PlumeInstance] {
                let base = center + q.act(v.direction) * body.radius * scale * 0.999, up = q.act(v.direction).float, high = v.reach(on: .io) ?? 300, tint: SIMD3<Float> = v.name == "Pele" || v.name == "Tvashtar" ? [0.80, 0.74, 0.92] : [0.62, 0.78, 1.10]
                // A plume that rises out of the night still catches the Sun once it is high enough.
                let side = q.act(v.direction).dot(sun.normalizedOrZero), lit = Float(((side + 0.35) / 0.35).clamped(0, 1))
                return [PlumeInstance(origin: SIMD4(base.float, Float(high * 1.04 * scale)), axis: SIMD4(up, Float(high * 0.80 * scale)), color: SIMD4(tint, (0.20 + 0.20 * forward) * (0.03 + 0.97 * lit)), shape: SIMD4(5, Float(v.longitude), 0, 0)),
                        PlumeInstance(origin: SIMD4(base.float, Float(26 * scale)), axis: SIMD4(up, Float(30 * scale)), color: SIMD4([1.9, 0.62, 0.16], Float(v.glow) * (side < 0.1 ? 3.0 : 0.7)), shape: SIMD4(2, Float(v.latitude), 0, 0))]
            }
            return Vent.of(.io).flatMap(umbrella)
        case .halley, .encke, .churyumov:
            // Gas breaks out where the Sun warms the ice.
            let light = sun.normalizedOrZero, side = light.anyPerpendicular, over = light.cross(side)
            return (0..<6).map { i in
                let a = Double(i) * 2.4 + 0.5, lean = 0.25 + 0.13 * Double(i), out = (light + (side * cos(a) + over * sin(a)) * lean).normalizedOrZero, base = center + out * body.radius * scale * 0.985
                return PlumeInstance(origin: SIMD4(base.float, Float(body.radius * (2.0 + 0.5 * Double(i % 3)) * scale)), axis: SIMD4((out * 0.86 + light * 0.14).normalizedOrZero.float, Float(body.radius * (0.20 + 0.10 * Double(i % 2)) * scale)), color: SIMD4(0.92, 0.92, 0.98, 0.42 + 0.9 * forward), shape: SIMD4(2, Float(i) * 2.7, 0, 0))
            }
        case .europa: return [jet(-55, 95, lean: 0.05, height: 420, width: 110, color: ice, brightness: 0.50, seed: 5.5)]
        case .triton:
            // Voyager 2 dark-streaked backlit nitrogen cryo-geysers rising off Triton's south polar ice cap.
            return Vent.of(.triton).enumerated().map { i, v in
                jet(v.latitude, v.longitude, lean: 0.14 * Double(i - 1), height: 420 + 180 * Double(i % 2), width: 72, color: [0.68, 0.88, 1.18], brightness: 1.55, seed: 31.0 + Float(i) * 4.3)
            } + [jet(-56, 30, lean: 0.12, height: 640, width: 165, color: [0.76, 0.90, 1.08], brightness: 0.88, seed: 47.0)]
        default: return []
        }
    }

    // MARK: Auroras

    struct Oval { /// Tilt of the magnetic axis from the spin axis and its longitude, then the oval's angle from the magnetic pole, all in degrees.
        var tilt: Double, longitude: Double, angle: Double
        /// Height of the tallest rays in body radii.
        var height: Float; var low: SIMD3<Float>, high: SIMD3<Float>, brightness: Float }
    /// Only the Earth's lights are this bright to the eye. The giants shine mostly in ultraviolet and infrared, shown here in soft visible colours.
    static let ovals: [BodyID: Oval] = [
        .earth: Oval(tilt: 9.4, longitude: -72.7, angle: 20, height: 0.056, low: [0.10, 1.25, 0.52], high: [0.16, 0.92, 1.15], brightness: 0.82),
        .jupiter: Oval(tilt: 9.6, longitude: -159, angle: 14.5, height: 0.036, low: [0.46, 0.62, 1.45], high: [0.95, 0.36, 1.30], brightness: 0.92),
        .saturn: Oval(tilt: 0.1, longitude: 0, angle: 14, height: 0.030, low: [0.95, 0.36, 0.60], high: [0.55, 0.28, 1.10], brightness: 0.36),
        .uranus: Oval(tilt: 58.6, longitude: 60, angle: 16, height: 0.034, low: [0.36, 0.96, 0.90], high: [0.40, 0.50, 1.20], brightness: 0.36),
        .neptune: Oval(tilt: 47, longitude: -72, angle: 17, height: 0.034, low: [0.34, 0.80, 1.05], high: [0.50, 0.42, 1.20], brightness: 0.36)
    ]
    /// A strong wind opens the oval, lifts its rays and makes it brighter.
    static func aurora(_ id: BodyID, center: Vec3, radius: Double, orientation q: simd_quatd, sun: Vec3, wind: SolarWind? = nil) -> AuroraInstance? {
        guard let o = ovals[id] else { return nil }
        let t = o.tilt.radians, l = o.longitude.radians, axis = q.act([sin(t) * cos(l), sin(t) * sin(l), cos(t)])
        let force = Float(wind?.activity ?? 0.4), wide = o.angle + 6 * Double(force - 0.4), e = axis.cross(abs(axis.z) < 0.9 ? Vec3(0, 0, 1) : Vec3(1, 0, 0)).normalizedOrZero, night = -sun.normalizedOrZero
        return AuroraInstance(center: SIMD4(center.float, Float(radius)), axis: SIMD4(axis.float, Float(wide.radians)), low: SIMD4(o.low, o.brightness * (0.62 + 0.95 * force)), high: SIMD4(o.high, o.height * (0.82 + 0.45 * force)),
                              shape: SIMD4(Float(Catalog.position(of: id)) * 2.7, force, Float(atan2(night.dot(axis.cross(e)), night.dot(e))), 0), sun: SIMD4(sun.normalizedOrZero.float, 0))
    }

    // MARK: Io Plasma Torus

    /// Builds Jupiter's 9.6 deg magnetically tilted Io plasma torus (ionized S+/S++/O+ glow peaking at 5.90 R_J).
    static func ioPlasmaTorus(center: Vec3, radius: Double, orientation q: simd_quatd, ioOffset: Vec3?, clock: Double, brightness: Float = 0.82) -> PlasmaTorusInstance {
        let axisZ = JovianSystem.ioTorusAxis(orientation: q)
        let ref = abs(axisZ.z) < 0.9 ? Vec3(0, 0, 1) : Vec3(1, 0, 0)
        let axisX = axisZ.cross(ref).normalizedOrZero
        let axisY = axisZ.cross(axisX).normalizedOrZero
        var ioAz: Float = 0
        if let ioOffset, ioOffset.length > 1e-6 {
            ioAz = Float(atan2(ioOffset.dot(axisY), ioOffset.dot(axisX)))
        }
        return PlasmaTorusInstance(
            center: SIMD4(center.float, Float(radius)),
            axisX: SIMD4(axisX.float, Float(JovianSystem.ioTorusInnerRadii)),
            axisY: SIMD4(axisY.float, Float(JovianSystem.ioTorusPeakRadii)),
            axisZ: SIMD4(axisZ.float, Float(JovianSystem.ioTorusOuterRadii)),
            color: SIMD4(0.38, 0.56, 1.38, brightness),
            shape: SIMD4(Float(JovianSystem.ioTorusHalfHeightRadii), ioAz, Float(clock), 0)
        )
    }
}
