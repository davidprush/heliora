import Foundation
import HelioraCore
import simd

/// Marks that explain the picture. They only draw: nothing here changes how anything moves.
public struct SceneOverlays: Hashable, Sendable {
    /// Every Lagrange point with its range and whether it is stable.
    public var points = false
    /// The orbit of this body, with its nearest and farthest points.
    public var orbitOf: BodyID?
    /// Shadow cones around this body, and the names of its rings.
    public var shadowsOf: BodyID?
    /// The pull of the bulge, the push of sunlight and the dark part of the orbit, on the map.
    public var forces = false
    /// An orbit that the bulge does not turn, for comparison.
    public var fixedOrbit: StateVector?
    public init(points: Bool = false, orbitOf: BodyID? = nil, shadowsOf: BodyID? = nil, forces: Bool = false, fixedOrbit: StateVector? = nil) { self.points = points; self.orbitOf = orbitOf; self.shadowsOf = shadowsOf; self.forces = forces; self.fixedOrbit = fixedOrbit }
}

extension CameraPose {
    /// A view from the core as a camera. The near plane suits a ship beside the camera.
    public init(_ v: Viewpoint, near: Double = 0.002) { self.init(position: v.position, forward: v.forward, up: v.up, fieldOfView: v.fieldOfView, near: near) }
}

extension SceneBuilder {
    func addOverlays(_ sky: EphemerisSnapshot, camera: Vec3, aspect: Double, scale: Float, to scene: inout RenderScene) {
        let o = scene.options.overlays
        if let id = o.orbitOf { addOrbit(of: id, sky, camera: camera, aspect: aspect, scale: scale, to: &scene) }
        if let id = o.shadowsOf {
            addCones(around: id, sky, camera: camera, aspect: aspect, scale: scale, to: &scene)
            addRingNames(of: id, sky, camera: camera, aspect: aspect, to: &scene)
        }
    }

    func label(_ id: String, _ text: String, at p: Vec3, offset: Double, style: SceneLabel.Style, aspect: Double, to scene: inout RenderScene) {
        guard let s = scene.pose.project(p, aspect: aspect) else { return }
        scene.labels.append(SceneLabel(id: id, text: text, point: s, offset: offset, style: style, body: nil))
    }

    private func addOrbit(of id: BodyID, _ sky: EphemerisSnapshot, camera: Vec3, aspect: Double, scale: Float, to scene: inout RenderScene) {
        let body = Catalog.body(id)
        guard let host = body.parent else { return }
        let origin = sky[host].position - camera
        polyline(path(body, sky, isOrrery: false).map { origin + $0 }, alpha: { _ in 0.85 }, color: [0.30, 0.80, 1.05], width: 1.6, scale: scale, to: &scene)
        let el = OrbitalElements(state: sky[id] - sky[host], mu: Catalog.body(host).mu + body.mu)
        guard el.eccentricity > 0.002, el.isBound else { return }
        for (name, nu, far) in [("Periapsis", 0.0, el.periapsis), ("Apoapsis", Double.pi, el.apoapsis)] {
            let p = origin + el.position(atTrueAnomaly: nu)
            scene.sprites.append(SpriteInstance(position: SIMD4(p.float, 8 * scale), color: SIMD4(0.35, 0.9, 1.15, 3)))
            label("overlay-" + name, "\(name) \(Readout.distance(far))", at: p, offset: 0.014, style: .apsis, aspect: aspect, to: &scene)
        }
    }

    /// Full and half shadows as cones of light rays, from each body in front to the body behind it, and the body's own shadow. Lines fade away from the body, so they frame the picture and do not fill it.
    private func addCones(around id: BodyID, _ sky: EphemerisSnapshot, camera: Vec3, aspect: Double, scale: Float, to scene: inout RenderScene) {
        guard id != .sol else { return }
        let here = sky[id].position, body = Catalog.body(id), sunRadius = Catalog.body(.sol).radius, viewer = (camera - here).normalizedOrZero.dot((-here).normalizedOrZero)
        /// Rays between two distances along the axis. The strength runs from the first number to the second.
        func cone(from o: Vec3, radius r: Double, _ range: ClosedRange<Double>, fade: (Float, Float), ringAtEnd: Bool, isFull: Bool) {
            let axis = o.normalizedOrZero, x = axis.anyPerpendicular, y = axis.cross(x), d = o.length
            func wide(_ along: Double, _ full: Bool) -> Double { full ? r - along * (sunRadius - r) / d : r + along * (sunRadius + r) / d }
            for full in isFull ? [true, false] : [true] {
                let color = full ? SIMD3<Float>(1.0, 0.42, 0.20) : SIMD3<Float>(1.0, 0.80, 0.40), rays = full && r < body.radius ? 6 : 10
                for k in 0..<rays {
                    let a = Double(k) / Double(rays) * 2 * .pi, out = x * cos(a) + y * sin(a)
                    polyline((0...16).map { i in let t = Ease.mix(range.lowerBound, range.upperBound, Double(i) / 16); return o + axis * t + out * wide(t, full) - camera },
                             alpha: { i in (fade.0 + (fade.1 - fade.0) * pow(Float(i) / 16, fade.1 > fade.0 ? 2 : 0.6)) * (full ? 1 : 0.6) }, color: color, width: 1.2, scale: scale, to: &scene)
                }
                guard ringAtEnd else { continue }
                polyline((0...72).map { i in let a = Double(i) / 72 * 2 * .pi; return o + axis * range.upperBound + (x * cos(a) + y * sin(a)) * wide(range.upperBound, full) - camera }, alpha: { _ in full ? 0.95 : 0.55 }, color: color, width: 1.8, scale: scale, to: &scene)
            }
        }
        for o in Eclipse.occluders(on: id, in: sky, limit: 2) where Eclipse.alignment(of: o.id, on: id, occluderAt: here + o.offset, bodyAt: here).isEclipse {
            let at = here + o.offset, along = -o.offset.dot(at.normalizedOrZero), near = along - body.radius * 1.02
            guard near > 0 else { continue }
            // The far end floats just over the sunlit side, so the rings around the spot stay in sight.
            cone(from: at, radius: o.radius, max(0, near - body.radius * 7)...near, fade: (0, 0.85), ringAtEnd: true, isFull: true)
        }
        // Seen from inside its own shadow a body needs no lines.
        guard viewer > -0.3 else { return }
        cone(from: here, radius: body.radius, 0...min(ShadowReadout.umbraLength(radius: body.radius, sunDistance: here.length), body.radius * 7), fade: (0.42, 0), ringAtEnd: false, isFull: false)
    }

    private func addRingNames(of id: BodyID, _ sky: EphemerisSnapshot, camera: Vec3, aspect: Double, to scene: inout RenderScene) {
        let names: [(String, Double, Double)] = switch id {
        case .saturn: [("C ring", 83_300, -14), ("B ring", 104_800, 0), ("Cassini Division", 119_900, 13), ("A ring", 128_000, -9), ("Encke Gap", 133_589, 5), ("F ring", 140_180, -3)]
        case .jupiter: [("Main ring", 126_500, 0), ("Gossamer ring", 180_000, 9)]
        default: []
        }
        guard !names.isEmpty else { return }
        let center = sky[id].position - camera, pole = Catalog.body(id).pole
        guard center.length < 1_600_000 * (id == .jupiter ? 0.6 : 1) else { return }
        // On the arm of the rings to the right of the planet, spread along it so that the names stand apart.
        let arm = pole.cross(center).normalizedOrZero, sense: Double = arm.dot(scene.pose.right) < 0 ? -1 : 1, across = pole.cross(arm)
        for (name, r, turn) in names {
            let a = turn.radians, p = center + (arm * cos(a) + across * sin(a)) * sense * r
            scene.sprites.append(SpriteInstance(position: SIMD4(p.float, 5 * max(1, scene.frame.viewport.y / 900)), color: SIMD4(0.35, 0.9, 1.15, 3)))
            label("ring-" + name, name, at: p, offset: 0.008, style: .apsis, aspect: aspect, to: &scene)
        }
    }
}
