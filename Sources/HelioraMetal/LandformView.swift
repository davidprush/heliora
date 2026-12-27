import simd

/// Leaves out named landforms that no pixel can show, so that a world close to the camera only works through the few in view.
enum LandformView {
    /// The ones in view, in their old order, since later ones build on earlier ones.
    static func seen(_ all: ArraySlice<LandformData>, on s: SphereInstance, frame: FrameUniforms) -> [LandformData] {
        let center = s.center.xyz, radius = s.center.w, away = simd_length(center)
        guard radius > 0, away > radius else { return Array(all) }
        // A flattened world is a little closer at its poles, and that goes into the margin.
        let margin: Float = 0.03 + 2 * s.ground.w, horizon = acos(min(radius / away, 1)) + margin
        let toCamera = -center / away, wide = frame.right.w, tall = frame.up.w
        return all.filter { l in
            let d = l.direction, reach = min(2 * d.w, 2), angle = 2 * asin(reach / 2)
            let out = s.axisX.xyz * d.x + s.axisY.xyz * d.y + s.axisZ.xyz * d.z
            if acos(max(-1, min(1, simd_dot(out, toCamera)))) - angle > horizon { return false }
            // A ball around the landform against the four sides of the view.
            let p = center + out * radius, ball = radius * (reach + margin), ahead = simd_dot(p, frame.forward.xyz)
            let x = abs(simd_dot(p, frame.right.xyz)), y = abs(simd_dot(p, frame.up.xyz))
            return x - ahead * wide <= ball * sqrt(1 + wide * wide) && y - ahead * tall <= ball * sqrt(1 + tall * tall)
        }
    }
}

private extension SIMD4<Float> { var xyz: SIMD3<Float> { SIMD3(x, y, z) } }
