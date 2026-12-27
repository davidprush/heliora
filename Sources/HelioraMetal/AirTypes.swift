import HelioraCore
import simd

// These mirror the structs in Atmosphere.metal, Rings.metal and Exhaust.metal.

struct AirFrameData {
    var rayleigh = SIMD4<Float>.zero, dust = SIMD4<Float>.zero, absorbed = SIMD4<Float>.zero, throwing = SIMD4<Float>.zero, layer = SIMD4<Float>.zero, shape = SIMD4<Float>.zero
    var up = SIMD4<Float>.zero, east = SIMD4<Float>.zero, side = SIMD4<Float>.zero, sun = SIMD4<Float>.zero, reach = SIMD4<Float>.zero
    var bodyX = SIMD4<Float>.zero, bodyY = SIMD4<Float>.zero, bodyZ = SIMD4<Float>.zero
    var deck = SIMD4<Float>.zero, cloud = SIMD4<Float>.zero, puff = SIMD4<Float>.zero, sky = SIMD4<Float>.zero, pick = SIMD4<Float>.zero
    var mapX = SIMD4<Float>(1, 0, 0, 1), mapY = SIMD4<Float>(0, 1, 0, 0)
}

struct IceFrameData {
    var radial = SIMD4<Float>.zero, along = SIMD4<Float>.zero, normal = SIMD4<Float>.zero, offset = SIMD4<Float>.zero
    var cell = SIMD4<Int32>.zero
    var grid = SIMD4<Float>.zero, sun = SIMD4<Float>.zero, light = SIMD4<Float>.zero, back = SIMD4<Float>.zero
}

struct PlasmaData { var nose: SIMD4<Float>, back: SIMD4<Float>, color: SIMD4<Float>, shape: SIMD4<Float>, flow: SIMD4<Float> }

/// Where a cloud picture was taken from, in the pattern of the clouds. The same cloud keeps its place in that pattern while the ship, the planet and the wind move.
struct CloudView {
    var body: BodyID, place: Vec3, turn: simd_quatd, lens: simd_float4x4

    /// Leads from a point as seen now to its place in the older picture. Nil when the two have too little in common.
    static func back(from now: CloudView, to old: CloudView) -> simd_float4x4? {
        let moved = now.place - old.place
        guard now.body == old.body, moved.length < 25, abs((now.turn.inverse * old.turn).angle) < 0.35 else { return nil }
        let turn = old.turn * now.turn.inverse
        return old.lens * simd_float4x4(columns: (SIMD4(turn.act([1, 0, 0]).float, 0), SIMD4(turn.act([0, 1, 0]).float, 0), SIMD4(turn.act([0, 0, 1]).float, 0), SIMD4(old.turn.act(moved).float, 1)))
    }
}

/// One step of the cloud picture. It mirrors CloudStep in Atmosphere.metal.
struct CloudStepData {
    var back = matrix_identity_float4x4, place = SIMD4<UInt32>.zero, size = SIMD4<Float>.zero
    /// The four pixels of a block take turns, crossing over so that no line of the picture waits for long.
    static let turns: [SIMD2<UInt32>] = [SIMD2(0, 0), SIMD2(1, 1), SIMD2(1, 0), SIMD2(0, 1)]
    /// Steps that a still picture takes.
    static let settled = 48

    init(number: Int, back: simd_float4x4?, width: Int, height: Int, settles: Bool) {
        let t = CloudStepData.turns[number & 3], round = number / 4
        self.back = back ?? matrix_identity_float4x4
        place = SIMD4(t.x, t.y, UInt32(truncatingIfNeeded: number), back == nil ? 0 : 1)
        // A still picture averages its rounds. A moving one leans on new pixels and drops old colours that no longer fit.
        size = SIMD4(Float(width), Float(height), settles ? 1 / Float(round + 1) : 0.38, settles ? 0 : 1)
    }
}

/// The air around a camera that is close to a body.
struct AirScene {
    var body: BodyID
    var frame: AirFrameData
    /// Light at the ground below the camera, for the terrain.
    var groundSun: SIMD3<Float>, groundSky: SIMD3<Float>
    var opacity: Double
    /// Place in the cloud pattern without wrapping, and how the body is turned.
    var place = Vec3.zero, turn = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1)
    var hasClouds: Bool { frame.deck.z > 0 || frame.puff.y > 0 }

    /// Full sunlight on a facing matt surface, in the units of the scene.
    static let sunlight = 1.08

    init?(_ id: BodyID, camera: Vec3, orientation q: simd_quatd, sun: Vec3, share: Double, sunRadius: Double, clock: Double, near: Float, ground: Double) {
        guard let o = SkyOptics.of(id) else { return nil }
        let body = Catalog.body(id), figure = body.figure, fixed = q.inverse.act(camera), d = fixed.normalizedOrZero, squash = pow(1 - figure.flattening, 2)
        // Over a flattened giant the level is that of its own surface, not of a ball.
        let up = q.act(Vec3(d.x, d.y, d.z / squash)).normalizedOrZero, low = min(ground, 0) - 0.02, height = max(camera.length - figure.radius(d) - low, 0.0015), R = figure.equatorial + low
        let band = SceneBuilder.groundBand(body), above = (camera.length - figure.radius(d)) / body.radius
        guard above < band.far else { return nil }
        self.body = id
        opacity = 1 - TerrainFade.smooth(band.near, band.far, above)
        let mu = sun.dot(up), level = sun - up * mu, east = level.length > 1e-4 ? level.normalizedOrZero : up.anyPerpendicular, side = up.cross(east), horizon = sqrt(2 * R * height)
        var f = AirFrameData()
        f.rayleigh = SIMD4(o.rayleigh.float, Float(o.rayleighHeight)); f.dust = SIMD4(o.dust.float, Float(o.dustHeight)); f.absorbed = SIMD4(o.dustAbsorption.float, 0.12); f.throwing = SIMD4(o.asymmetry.float, 0)
        f.layer = SIMD4(o.layer.float, Float(o.layerHeight)); f.shape = SIMD4(Float(R), Float(R + o.top), Float(o.layerWidth), Float(o.albedo))
        f.up = SIMD4(up.float, Float(height)); f.east = SIMD4(east.float, Float(opacity)); f.side = SIMD4(side.float, Float(.pi * AirScene.sunlight)); f.sun = SIMD4(sun.float, Float(share))
        f.reach = SIMD4(Float(min(max(horizon * 1.15 + 60, 80), 6000)), Float(sunRadius), Float(clock), near)
        f.pick = SIMD4(d.float, id == .earth ? 1 : 0)
        var drift = Vec3.zero
        if let c = o.clouds {
            let wind = (AtmosphereProfile.of(id)?.wind ?? 0) / 1000 * clock, period = max(640, c.scale * 40), high = c.kind == .high ? c.top : c.kind == .deck ? c.top + (c.top - c.base) * 0.5 : max(9.5, c.top + 4)
            drift = fixed - Vec3(0, 0, 1).cross(d) * wind
            place = drift; turn = q
            drift -= (drift / period).rounded(.down) * period
            f.deck = SIMD4(Float(c.base), Float(c.top), Float(c.kind == .high ? 0 : c.density), Float(c.kind.rawValue)); f.cloud = SIMD4(c.color.float, Float(c.cover))
            f.puff = SIMD4(Float(c.scale), Float(c.high), Float(max(120, horizon + sqrt(2 * R * max(high, 1)))), id == .earth ? 0.72 : id == .titan ? 0.3 : 0)
            let there = o.light(height: (c.base + c.top) / 2, cosine: mu, radius: R)
            f.sky = SIMD4(((there.sky + there.sun * max(mu, 0) * 0.10) * share * AirScene.sunlight + Vec3(0.0012, 0.0016, 0.0026)).float, Float(high))
        }
        f.bodyX = SIMD4(q.act([1, 0, 0]).float, Float(drift.x)); f.bodyY = SIMD4(q.act([0, 1, 0]).float, Float(drift.y)); f.bodyZ = SIMD4(q.act([0, 0, 1]).float, Float(drift.z))
        frame = f
        let at = o.light(height: max(ground - low, 0), cosine: mu, radius: R)
        groundSun = (at.sun * AirScene.sunlight).float; groundSky = (at.sky * (AirScene.sunlight * share) + Vec3(0.0010, 0.0013, 0.0020)).float
    }

    /// Light on the ship itself.
    func light(at height: Double) -> (sun: SIMD3<Float>, sky: SIMD3<Float>) {
        guard let o = SkyOptics.of(body) else { return ([1, 0.965, 0.91], .zero) }
        let l = o.light(height: height, cosine: Double(simd_dot(SIMD3(frame.sun.x, frame.sun.y, frame.sun.z), SIMD3(frame.up.x, frame.up.y, frame.up.z))), radius: Double(frame.shape.x))
        return (l.sun.float * [1, 0.965, 0.91], (l.sky * Double(frame.sun.w)).float)
    }
}

/// Lumps of ice around a camera inside Saturn's rings.
struct IceScene {
    /// Solid lumps near the camera, then cards farther out.
    var near = IceFrameData(), far = IceFrameData()
    static let nearSide = 40, farSide = 240

    init?(planet id: BodyID, camera: Vec3, sun: Vec3, share: Double, time: SimulationTime) {
        let body = Catalog.body(id)
        guard let ring = body.ring, ring.kind == .dense else { return nil }
        let pole = body.pole, z = camera.dot(pole), flat = camera - pole * z, r = flat.length
        guard abs(z) < 9, r > ring.inner * body.radius, r < ring.outer * body.radius else { return nil }
        let band = RingBands.saturn(at: r), present = 1 - exp(-band.depth * 0.9), show = 1 - TerrainFade.smooth(4, 9, abs(z))
        guard present > 0.004 else { return nil }
        // Cells turn with the ice, so the lumps stand still for a ship on the same orbit.
        let radial = flat / r, along = pole.cross(radial), base = (r / 50).rounded() * 50, rate = sqrt(body.mu / (base * base * base)), x = Vec3(1, 0, 0), east = (x - pole * x.dot(pole)).normalizedOrZero, north = pole.cross(east)
        var angle = atan2(flat.dot(north), flat.dot(east)) - (rate * time.seconds).truncatingRemainder(dividingBy: 2 * .pi)
        if angle < 0 { angle += 2 * .pi }
        let thick = 0.014, height = sun.dot(pole)
        func tier(_ size: Double, _ side: Int, _ small: Double, _ large: Double, from: Double) -> IceFrameData {
            var f = IceFrameData()
            let a = r / size, b = base * angle / size
            f.radial = SIMD4(radial.float, Float(min(0.96, max(0.02, present)) * show)); f.along = SIMD4(along.float, Float(z)); f.normal = SIMD4(pole.float, Float(thick))
            f.offset = SIMD4(Float(a - a.rounded(.down)), Float(b - b.rounded(.down)), Float(from), 0); f.cell = SIMD4(Int32(a.rounded(.down)), Int32(b.rounded(.down)), 0, 0); f.grid = SIMD4(Float(size), Float(side), Float(small), Float(large))
            f.sun = SIMD4(sun.float, Float(height)); f.light = SIMD4((band.color * share * 1.05).float, Float(min(band.depth / max(abs(height), 0.08) * 0.35, 3))); f.back = SIMD4(0.030, 0.026, 0.019, 0)
            return f
        }
        near = tier(0.015, IceScene.nearSide, 0.00025, 0.0042, from: 0); far = tier(0.0155, IceScene.farSide, 0.0008, 0.0055, from: 0.24)
    }
}
