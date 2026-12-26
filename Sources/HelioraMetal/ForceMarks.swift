import Foundation
import HelioraCore
import simd

/// The small forces on the orbit map.
extension SceneBuilder {
    static let bulgeColor: SIMD3<Float> = [1.25, 0.42, 1.10], lightColor: SIMD3<Float> = [1.45, 1.10, 0.35]

    func addForces(_ sim: Simulation, camera: Vec3, aspect: Double, scale: Float, to scene: inout RenderScene) {
        let sky = sim.ephemeris, id = sim.ship.reference, body = Catalog.body(id), origin = sky[id].position - camera, arm = origin.length, p = sim.perturbations
        /// One turn of a closed orbit, evenly spread in angle.
        func turn(_ el: OrbitalElements) -> [Vec3] { (0...240).map { k in el.position(atTrueAnomaly: Double(k) / 240 * 2 * .pi) } }
        func arrow(_ from: Vec3, _ way: Vec3, _ size: Double, _ color: SIMD3<Float>, _ name: String, _ text: String, _ style: SceneLabel.Style = .node) {
            guard way.length > 0.5 else { return }
            let tip = from + way * size, side = way.cross(scene.pose.forward).normalizedOrZero, back = tip - way * (size * 0.22)
            polyline([from, tip], alpha: { _ in 1 }, color: color, width: 2.8, scale: scale, to: &scene)
            for s in [1.0, -1.0] { polyline([tip, back + side * (s * size * 0.11)], alpha: { _ in 1 }, color: color, width: 2.8, scale: scale, to: &scene) }
            if scene.options.showMarkers, !isCovered(tip, sky, camera: camera, except: nil) { label(name, text, at: tip, offset: way.dot(scene.pose.up) > 0 ? -0.012 : 0.010, style: style, aspect: aspect, to: &scene) }
        }
        let sun = (-sky[id].position).normalizedOrZero
        arrow(origin + sun * (body.radius * 1.12), sun, arm * 0.13, [1.3, 0.95, 0.40], "force-sun", "To Sol")

        // The part of the orbit without full sunlight.
        let el = sim.orbit
        if el.isBound {
            let path = turn(el), share = path.map { Eclipse.sunlight(at: sky[id].position + $0, in: sky).view.share }
            var run: [Int] = [], longest: [Int] = []
            func close() { if run.count > 1 { polyline(run.map { origin + path[$0] }, alpha: { _ in 1 }, color: [1.30, 0.30, 0.12], width: 3.2, scale: scale, to: &scene); if run.count > longest.count { longest = run } }; run = [] }
            for i in path.indices { if share[i] < 0.5 { run.append(i) } else { close() } }
            close()
            if longest.count > 3, scene.options.showMarkers {
                let at = origin + path[longest[longest.count / 2]]
                if !isCovered(at, sky, camera: camera, except: nil) { label("force-dark", p.sunlight ? "Shadow · no push" : "In shadow", at: at, offset: 0.012, style: .target, aspect: aspect, to: &scene) }
            }
        }
        if let s = scene.options.overlays.fixedOrbit {
            let fixed = OrbitalElements(state: s, mu: body.mu), normal = sim.ship.local.position.cross(sim.ship.local.velocity).normalizedOrZero
            if fixed.isBound {
                let points = turn(fixed)
                polyline(points.map { origin + $0 }, alpha: { _ in 0.75 }, color: [0.75, 0.80, 0.90], width: 1.5, dash: 70, scale: scale, to: &scene)
                // The name stands where the two planes are farthest apart, on the side in view.
                if scene.options.showMarkers, let far = points.filter({ !isCovered(origin + $0, sky, camera: camera, except: nil) }).max(by: { abs($0.dot(normal)) + 0.3 * $0.dot(scene.pose.up) < abs($1.dot(normal)) + 0.3 * $1.dot(scene.pose.up) }), abs(far.dot(normal)) > far.length * 0.04 { label("force-round", "If the \(body.name) were round", at: origin + far, offset: 0.012, style: .planet, aspect: aspect, to: &scene) }
            }
        }
        // The two forces on the ship, all arrows equally long. The numbers tell them apart.
        let r = sim.perturbationReadout, ship = sim.shipState.position - camera, probe = sim.fleet?.probes.first { $0.id == sim.fleet?.selected && $0.isActive && $0.free.reference == id }
        if p.oblateness, r.bulge > 0 { arrow(ship, r.bulgeDirection, arm * 0.10, SceneBuilder.bulgeColor, "force-bulge", "J2 \(Readout.push(r.bulge))", .probe) }
        if p.sunlight, r.light > 0, probe == nil { arrow(ship, r.lightDirection, arm * 0.10, SceneBuilder.lightColor, "force-light", "Sunlight \(Readout.push(r.light))") }

        guard p.sunlight, let probe, let twin = probe.twin else { return }
        let at = sky[id].position + probe.free.local.position, seen = SunPressure.acceleration(at: at, on: p.probe) * Eclipse.sunlight(at: at, in: sky).view.share
        if seen.length > 0 { arrow(at - camera, seen.normalizedOrZero, arm * 0.10, SceneBuilder.lightColor, "force-probe", "Sunlight \(Readout.push(seen.length))") }
        guard twin.reference == id else { return }
        let other = OrbitalElements(state: twin.local, mu: body.mu), spot = origin + twin.local.position, gap = (twin.local.position - probe.free.local.position).length
        if other.isBound { polyline(turn(other).map { origin + $0 }, alpha: { _ in 0.6 }, color: [0.75, 0.80, 0.90], width: 1.4, dash: 70, scale: scale, to: &scene) }
        polyline([spot, at - camera], alpha: { _ in 0.85 }, color: SceneBuilder.probeColor, width: 1.6, dash: 24, scale: scale, to: &scene)
        scene.sprites.append(SpriteInstance(position: SIMD4(spot.float, 9 * scale), color: SIMD4(0.8, 0.85, 1.0, 3)))
        if scene.options.showMarkers, gap > arm * 0.02 { label("force-twin", "Without sunlight · \(Readout.distance(gap)) apart", at: spot, offset: 0.012, style: .probe, aspect: aspect, to: &scene) }
    }
}
