import Foundation
import simd

/// Mirrors Post in Finish.metal.
struct PostUniforms {
    var sun = SIMD4<Float>.zero
    var path = (SIMD4<Float>.zero, SIMD4<Float>.zero), heat = (SIMD4<Float>.zero, SIMD4<Float>.zero)
    var info = SIMD4<Float>(1.6, 0, 0, 0)
    var cinema = SIMD4<Float>(1, 0, 0.32, 0)
}

/// Gas hot enough to bend light, from one point to another, camera-relative in scene units.
struct HotGas {
    var from: SIMD3<Float>, to: SIMD3<Float>
    var near: Float, far: Float
    var strength: Float, seed: Float
}

enum PostEffects {
    /// Place of the Sun on the picture, the glare around it, and the hot gas in view.
    static func uniforms(for scene: RenderScene, aspect: Float) -> PostUniforms {
        let f = scene.frame
        var p = PostUniforms()
        p.info = SIMD4(aspect, f.sun.w.truncatingRemainder(dividingBy: 512), scene.canopyFX.x, scene.canopyFX.y)
        p.cinema = scene.cinemaFX
        if p.cinema.w > 0.001 {
            p.cinema.w = max(0.145, min(0.20, (1.0 - aspect / 2.39) * 0.5))
        }
        /// Share of the picture from the top left, and the distance along the view. Nil behind the camera.
        func place(_ v: SIMD3<Float>) -> (SIMD2<Float>, Float)? {
            let c = f.viewProjection * SIMD4(v, 1)
            guard c.w > f.forward.w * 0.5, c.w.isFinite else { return nil }
            return (SIMD2(c.x / c.w * 0.5 + 0.5, 0.5 - c.y / c.w * 0.5), c.w)
        }
        let tall = 0.5 / f.up.w
        if let s = scene.suns.first, f.shipState.w > 0 {
            let at = SIMD3(s.center.x, s.center.y, s.center.z), far = simd_length(at), size = s.center.w / max(far, 1e-20)
            if let (q, _) = place(at), q.x > -0.02, q.x < 1.02, q.y > -0.02, q.y < 1.02 {
                // Sunlight thins out with the square of distance. The eye answers more gently, and a Sun that fills the view needs no glare.
                let power = min(1.7, max(0.22, pow(size / 0.004_65, 0.6))), big = 1 - min(1, max(0, (size * tall - 0.03) / 0.10))
                p.sun = SIMD4(q.x, q.y, size * tall, power * big)
            }
        }
        for (i, g) in scene.hotGas.prefix(2).enumerated() {
            guard let (a, da) = place(g.from), let (b, db) = place(g.to) else { continue }
            // Seen along its axis the gas hides behind the hull or in front of it, so the effect fades there.
            let along = abs(simd_dot(simd_normalize(g.to - g.from), simd_normalize((g.to + g.from) * 0.5))), side = 1 - min(1, max(0, (along - 0.72) / 0.22))
            let path = SIMD4(a.x, a.y, b.x, b.y), heat = SIMD4(g.near * tall / da, g.far * tall / db, g.strength * side, g.seed)
            if i == 0 { p.path.0 = path; p.heat.0 = heat } else { p.path.1 = path; p.heat.1 = heat }
        }
        return p
    }
}
