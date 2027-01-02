import Foundation
import HelioraCore
import Metal
import simd

/// Mirrors Grains in Grains.metal.
struct GrainData { var axisX = SIMD4<Float>(1, 0, 0, 1), axisY = SIMD4<Float>(0, 1, 0, 0), axisZ = SIMD4<Float>(0, 0, 1, 0), origin = SIMD4<Float>.zero, tone = SIMD4<Float>(1, 1, 1, 1), shape = SIMD4<Float>(1.6, 0, 0, 1) }
/// One kind of particles as a scene shows it.
struct GrainScene { var frame: ParticleFrame; var data: GrainData }

/// What the scene builder remembers from frame to frame, so particles keep their place while the camera moves.
struct GrainMemory {
    var number: UInt32 = 0
    var ice: (radius: Double, angle: Double, height: Double, time: Double, clock: Double)?
    var sparks: Double?, dust: (id: BodyID, clock: Double)?, belt: Double?, fountain: (id: BodyID, clock: Double)?, kick: (id: BodyID, place: Vec3, clock: Double, last: Double)?
}

/// Shapes of ring lumps in three grades of detail, with flat facets.
enum ShardMesh {
    static func build(level: Int, seed: Float) -> [SIMD3<Float>] {
        let g: Float = 1.618_034
        let v: [SIMD3<Float>] = [[-1, g, 0], [1, g, 0], [-1, -g, 0], [1, -g, 0], [0, -1, g], [0, 1, g], [0, -1, -g], [0, 1, -g], [g, 0, -1], [g, 0, 1], [-g, 0, -1], [-g, 0, 1]].map { simd_normalize($0) }
        let f = [[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11], [1, 5, 9], [5, 11, 4], [11, 10, 2], [10, 7, 6], [7, 1, 8], [3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9], [4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1]]
        func lump(_ p: SIMD3<Float>) -> SIMD3<Float> {
            let n = simd_normalize(p), broad: Float = sin(n.x * 3.9 + seed) * cos(n.y * 3.3 - seed), fine: Float = sin(n.z * 7.1 + seed * 2) * sin(n.x * 6.3 - seed), grit: Float = sin(n.y * 17 + seed * 3) * sin(n.z * 15 - seed) * sin(n.x * 16)
            // Cut planes give broken faces.
            var r: Float = 0.90 + 0.16 * broad + 0.09 * fine + 0.05 * grit
            for (k, c) in [SIMD3<Float>(0.72, 0.31, 0.62), [-0.55, 0.80, -0.23], [0.12, -0.67, -0.73]].enumerated() { let along = simd_dot(n, simd_normalize(c)); if along > 0.3 { r = min(r, (0.66 + 0.06 * Float(k)) / along) } }
            return n * r
        }
        var triangles = f.map { $0.map { v[$0] } }
        for _ in 0..<level { triangles = triangles.flatMap { t -> [[SIMD3<Float>]] in let (a, b, c) = (t[0], t[1], t[2]), ab = simd_normalize(a + b), bc = simd_normalize(b + c), ca = simd_normalize(c + a); return [[a, ab, ca], [ab, b, bc], [ca, bc, c], [ab, bc, ca]] } }
        return triangles.flatMap { t -> [SIMD3<Float>] in let q = t.map(lump), n = simd_normalize(simd_cross(q[1] - q[0], q[2] - q[0])); return q.flatMap { [$0, n] } }
    }
}

/// Draws particles straight from the memory that the engine wrote.
final class GrainRenderer {
    private let device: MTLDevice, cull: MTLComputePipelineState, meshes: [(buffer: MTLBuffer, vertices: Int)], seen: MTLBuffer
    private var seeds: [ParticleKind: MTLBuffer] = [:]
    /// Particles in the last frame, and the ring lumps that were in view in the last finished one.
    private(set) var held = 0, inView = 0

    init(device: MTLDevice, library: MTLLibrary, registry: PipelineRegistry) throws {
        self.device = device
        guard let f = library.makeFunction(name: "grainCull") else { throw RendererError.shader("grainCull is missing") }
        cull = try registry.makeComputePipeline(function: f)
        meshes = try [2, 1, 0].map { level in
            let m = ShardMesh.build(level: level, seed: 1.7).flatMap { [$0.x, $0.y, $0.z] }
            guard let b = device.makeBuffer(bytes: m, length: m.count * 4) else { throw RendererError.render("no buffer memory") }
            return (b, m.count / 6)
        }
        guard let s = device.makeBuffer(length: ParticleKind.ice.count * 12, options: .storageModePrivate) else { throw RendererError.render("no buffer memory") }
        seen = s
    }

    private func seeds(_ k: ParticleKind) throws -> MTLBuffer {
        if let b = seeds[k] { return b }
        let s = ParticleState(k).seeds
        guard let b = device.makeBuffer(bytes: s, length: s.count * 16) else { throw RendererError.render("no buffer memory") }
        seeds[k] = b
        return b
    }

    /// Arrays of one kind, ready for the encoder.
    struct Ready { let scene: GrainScene; let places, speeds: (MTLBuffer, Int), seeds: MTLBuffer; var draws: (MTLBuffer, Int)? }

    /// Finds the buffers of each kind and sorts the ring lumps in view. The copy closure is only used for the Swift solver.
    func prepare(_ list: [GrainScene], ice: IceScene?, frame: inout FrameUniforms, clock: PassClock?, commands: MTLCommandBuffer, copy: (UnsafeRawPointer, Int) -> (MTLBuffer, Int)?) throws -> [Ready] {
        guard !list.isEmpty else { return [] }
        // The arrays stay alive until the picture is done.
        commands.addCompletedHandler { _ in withExtendedLifetime(list.map(\.frame)) {} }
        var out: [Ready] = []
        for g in list {
            let n = g.frame.count * 16
            guard let p = (g.frame.sharedPlaces as? MTLBuffer).map({ ($0, 0) }) ?? copy(g.frame.places, n), let v = (g.frame.sharedSpeeds as? MTLBuffer).map({ ($0, 0) }) ?? copy(g.frame.speeds, n) else { continue }
            var r = Ready(scene: g, places: p, speeds: v, seeds: try seeds(g.frame.kind))
            if g.frame.kind == .ice, var near = ice?.near {
                let start = meshes.flatMap { m -> [UInt32] in [UInt32(m.vertices), 0, 0, 0] }
                guard let draws = start.withUnsafeBytes({ copy($0.baseAddress!, 48) }), let e = PassClock.compute(clock, .rings, commands) else { continue }
                var data = g.data
                data.origin.w = Float(g.frame.count)
                e.setComputePipelineState(cull)
                e.setBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 0); e.setBytes(&near, length: MemoryLayout<IceFrameData>.stride, index: 1); e.setBytes(&data, length: MemoryLayout<GrainData>.stride, index: 2)
                e.setBuffer(p.0, offset: p.1, index: 3); e.setBuffer(r.seeds, offset: 0, index: 4); e.setBuffer(seen, offset: 0, index: 5); e.setBuffer(draws.0, offset: draws.1, index: 6)
                e.dispatchThreads(MTLSize(width: g.frame.count, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 64, height: 1, depth: 1)); e.endEncoding()
                r.draws = draws
                commands.addCompletedHandler { [weak self] _ in let n = draws.0.contents().advanced(by: draws.1).assumingMemoryBound(to: UInt32.self); self?.inView = Int(n[1] + n[5] + n[9]) }
            }
            out.append(r)
        }
        held = out.reduce(0) { $0 + $1.scene.frame.count }
        return out
    }

    func drawIce(_ r: Ready, near: inout IceFrameData, state: MTLRenderPipelineState, encoder e: MTLRenderCommandEncoder) {
        guard let draws = r.draws else { return }
        var data = r.scene.data
        e.setRenderPipelineState(state)
        e.setVertexBytes(&near, length: MemoryLayout<IceFrameData>.stride, index: 1); e.setFragmentBytes(&near, length: MemoryLayout<IceFrameData>.stride, index: 1)
        e.setVertexBytes(&data, length: MemoryLayout<GrainData>.stride, index: 3); e.setVertexBuffer(r.places.0, offset: r.places.1, index: 4); e.setVertexBuffer(r.seeds, offset: 0, index: 5)
        for (i, m) in meshes.enumerated() {
            e.setVertexBuffer(m.buffer, offset: 0, index: 2); e.setVertexBuffer(seen, offset: i * r.scene.frame.count * 4, index: 7)
            e.drawPrimitives(type: .triangle, indirectBuffer: draws.0, indirectBufferOffset: draws.1 + i * 16)
        }
    }

    func drawPoints(_ r: Ready, state: MTLRenderPipelineState, encoder e: MTLRenderCommandEncoder) {
        var data = r.scene.data
        e.setRenderPipelineState(state)
        e.setVertexBytes(&data, length: MemoryLayout<GrainData>.stride, index: 1)
        e.setVertexBuffer(r.places.0, offset: r.places.1, index: 2); e.setVertexBuffer(r.speeds.0, offset: r.speeds.1, index: 3); e.setVertexBuffer(r.seeds, offset: 0, index: 4)
        e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: r.scene.frame.count)
    }
}

extension SceneBuilder {
    /// Half sizes in metres of the box of ring lumps around the camera.
    static let iceBox = SIMD3<Float>(300, 300, 9)
    /// Places on the windward side of the hull where sparks leave it.
    private static let shedding: [SIMD3<Float>] = {
        let away = simd_normalize(SIMD3<Float>(0.55, 0, -0.83)), all = MeridianMesh.build().filter { simd_dot(SIMD3($0.nx, $0.ny, $0.nz), away) > 0.35 }.map { SIMD3<Float>($0.x, $0.y, $0.z) }
        return all.isEmpty ? [.zero] : all
    }()

    private func lapse(_ last: Double?, _ clock: Double) -> Double { last.map { min(max(clock - $0, 0), 0.1) } ?? 1.0 / 60 }

    /// Lumps of ring ice around the camera, flown in the frame that turns with the ring.
    func addIceGrains(_ sim: Simulation, camera arm: Vec3, clock: Double, to scene: inout RenderScene) {
        guard scene.options.showParticles, let ice = scene.ice else { grains.ice = nil; return }
        let body = Catalog.body(sim.ship.reference), pole = body.pole, z = arm.dot(pole), flat = arm - pole * z, r = flat.length, x = Vec3(1, 0, 0), east = (x - pole * x.dot(pole)).normalizedOrZero, north = pole.cross(east)
        let angle = atan2(flat.dot(north), flat.dot(east)), rate = sqrt(body.mu / (r * r * r)), time = sim.time.seconds, dt = lapse(grains.ice?.clock, clock)
        var moved = SIMD3<Float>.zero, isNew = true
        if let l = grains.ice, abs(time - l.time) < 600, abs(r - l.radius) < 5, clock >= l.clock {
            let turn = remainder(angle - l.angle - rate * (time - l.time), 2 * .pi)
            moved = (Vec3(r - l.radius, turn * r, z - l.height) * 1000).float; isNew = abs(turn * r) > 5
        }
        grains.ice = (r, angle, z, time, clock); grains.number &+= 1
        if isNew { particles.clear(.ice); moved = .zero }
        let law = ParticleLaw.ice(dt: dt, step: grains.number, orbitalRate: rate, moved: moved, height: z * 1000, box: SceneBuilder.iceBox)
        guard let f = particles.advance(.ice, [law], start: { ParticleState(.ice, box: SceneBuilder.iceBox, orbitalRate: rate) }) else { return }
        let out = flat.normalizedOrZero, ship = sim.ship.local.position - arm
        var d = GrainData(); d.shape = SIMD4(1, 0, SceneBuilder.iceBox.x, ice.near.radial.w); d.tone = SIMD4((Vec3(ship.dot(out), ship.dot(pole.cross(out)), ship.dot(pole)) * 1000).float, 1)
        scene.grains.append(GrainScene(frame: f, data: d))
    }

    /// Glowing grains that leave the heat shield on entry.
    func addSparks(_ sim: Simulation, level: Double, flow: Vec3, origin: Vec3, clock: Double, to scene: inout RenderScene) {
        guard scene.options.showParticles, level > 0.12 else { grains.sparks = nil; return }
        let dt = lapse(grains.sparks, clock), isNew = grains.sparks == nil || clock < grains.sparks!
        grains.sparks = clock
        if isNew { particles.clear(.sparks) }
        let way = sim.ship.attitude.inverse.act(flow * -1).float, laws = (0..<(isNew ? 75 : 1)).map { _ -> ParticleLaw in
            grains.number &+= 1
            var l = ParticleLaw(dt: Float(isNew ? 1.0 / 60 : dt), step: grains.number)
            l.way = way; l.rate = Float(240 + 260 * level); l.level = Float(min(1, level * 1.15)); return l
        }
        guard let f = particles.advance(.sparks, laws, start: { ParticleState(.sparks, origins: SceneBuilder.shedding) }) else { return }
        let q = sim.ship.attitude, tone = SceneBuilder.entryColor(sim.ship.reference).hot
        scene.grains.append(GrainScene(frame: f, data: GrainData(axisX: SIMD4(q.act([1, 0, 0]).float, 0.001), axisY: SIMD4(q.act([0, 1, 0]).float, 0), axisZ: SIMD4(q.act([0, 0, 1]).float, 0), origin: SIMD4(origin.float, 0),
                                                                tone: SIMD4(tone, Float(0.5 + 1.1 * level)), shape: SIMD4(1.15 * max(1, scene.pixelHeight / 900), 0, 0, 1))))
    }

    /// Ash and ice over the vents of a moon, on free paths under its pull. The body axes turn with the moon and so do the vents.
    func addFountain(_ body: Body, center: Vec3, radius: Double, orientation q: simd_quatd, sun: Vec3, clock: Double, to scene: inout RenderScene) {
        let vents = Vent.of(body.id)
        guard scene.options.showParticles, !vents.isEmpty else { return }
        let isNew = grains.fountain?.id != body.id || clock < grains.fountain!.clock || particles.frame(.fountain) == nil, dt = lapse(grains.fountain?.clock, clock) * Vent.lapse, isIce = body.id == .enceladus, life = isIce ? 2600.0 : 1900.0
        grains.fountain = (body.id, clock)
        if isNew { particles.clear(.fountain) }
        let laws = (0..<(isNew ? 240 : 1)).map { _ -> ParticleLaw in
            grains.number &+= 1
            var l = ParticleLaw(dt: Float(isNew ? life / 200 : dt), step: grains.number)
            l.rate = Float(body.mu); l.level = 1; l.stir = isIce ? 0.20 : 0.46; l.box = SIMD3(Float(body.radius), Float(life), isIce ? 0.45 : 0.30); return l
        }
        guard let f = particles.advance(.fountain, laws, start: { ParticleState.fountain(vents, radius: body.radius) }) else { return }
        // Small grains send light on, so the plume is far brighter with the Sun behind it.
        let k = radius / body.radius, forward = pow(max(0, center.normalizedOrZero.dot(sun.normalizedOrZero)), 3), pixels = radius / max(center.length, radius) / tan(scene.pose.fieldOfView.radians / 2) * Double(scene.pixelHeight) / 2
        let strength = (isIce ? 0.42 : 0.46) * (0.55 + 1.2 * forward) * (260 / max(pixels, 60)).clamped(0.35, 1.6)
        scene.grains.append(GrainScene(frame: f, data: GrainData(axisX: SIMD4(q.act([1, 0, 0]).float, Float(k)), axisY: SIMD4(q.act([0, 1, 0]).float, 0), axisZ: SIMD4(q.act([0, 0, 1]).float, 0), origin: SIMD4(center.float, 0),
                                                                tone: isIce ? SIMD4(0.82, 0.93, 1.1, Float(strength)) : SIMD4(1.0, 0.92, 0.98, Float(strength)), shape: SIMD4(1.05 * max(1, scene.pixelHeight / 900), 2, Float(radius), 1))))
    }

    /// Colour of what lies loose on the ground.
    static func looseGround(_ id: BodyID, isSea: Bool) -> SIMD3<Float> {
        if isSea { return id == .titan ? [0.62, 0.50, 0.32] : [0.86, 0.93, 1.0] }
        switch id { case .mars: return [0.86, 0.50, 0.29]; case .titan: return [0.78, 0.55, 0.28]; case .venus: return [0.86, 0.60, 0.30]; case .earth: return [0.74, 0.64, 0.48]; case .io: return [0.92, 0.84, 0.46]; case .europa, .enceladus, .ganymede, .triton, .pluto: return [0.88, 0.93, 1.0]; default: return [0.62, 0.59, 0.55] }
    }
    /// Share of loose ground that the lift engines stir up: most when the ship hovers just over it.
    static func stirring(_ sim: Simulation) -> Double {
        let r = sim.readings, g = Catalog.body(sim.ship.reference).surfaceGravity
        guard r.clearance.isFinite, r.clearance < 0.07, g > 0 else { return 0 }
        let near = Ease.cubic((0.07 - r.clearance) / 0.055), push = max(r.lift * 36, sim.ship.throttle > 0 ? g : 0) / max(g, 0.3)
        return near * min(1, push)
    }
    /// Dust, sand or spray blown over the ground on landing and take-off. It hangs in air and flies in wide arcs without it.
    func addKick(_ sim: Simulation, camera: Vec3, clock: Double, to scene: inout RenderScene) {
        let id = sim.ship.reference, level = SceneBuilder.stirring(sim)
        guard scene.options.showParticles, scene.showsShip, sim.readings.clearance.isFinite, sim.readings.clearance < 0.5, level > 0.02 || grains.kick.map({ $0.id == id && clock >= $0.clock && clock - $0.last < 9 }) == true, let ground = GroundModel.of(id), ground.field != nil else { grains.kick = nil; return }
        let body = Catalog.body(id), turn = body.orientation(at: sim.time), d = turn.inverse.act(sim.ship.local.position).normalizedOrZero, normal = ground.normal(d, spacing: 14)
        let east = (Vec3(0, 0, 1).cross(normal)).normalizedOrZero, x = east == .zero ? Vec3(1, 0, 0) : east, y = normal.cross(x), isNew = grains.kick?.id != id || clock < grains.kick!.clock || particles.frame(.kickup) == nil
        let r = body.radius + ground.height(d), moved = isNew ? Vec3.zero : (d - grains.kick!.place) * r * 1000, dt = lapse(grains.kick?.clock, clock)
        if isNew { particles.clear(.kickup) }
        grains.kick = (id, d, clock, level > 0.02 ? clock : grains.kick?.last ?? clock)
        let air = min(1, (AtmosphereProfile.of(id)?.density ?? 0) / 1.2), life = 4.5 + 3.5 * air, blast = 20 + 22 * air + 6 * level
        let laws = (0..<(isNew ? 170 : 1)).map { i -> ParticleLaw in
            grains.number &+= 1
            var l = ParticleLaw(dt: Float(isNew ? life / 150 : dt), step: grains.number)
            if !isNew { l.way = SIMD3(Float(moved.dot(x)), Float(moved.dot(y)), 0) }
            l.rate = Float(body.surfaceGravity); l.level = Float(level); l.stir = Float(blast); l.box = SIMD3(Float(0.12 + 1.4 * air), 9, Float(life)); return l
        }
        guard let f = particles.advance(.kickup, laws, start: { ParticleState(.kickup) }) else { return }
        let place = sim.ephemeris[id].position + turn.act(d) * r - camera, tone = SceneBuilder.looseGround(id, isSea: ground.field!.sample(d).isSea), sun = max(0, turn.act(normal).dot((-sim.ephemeris[id].position).normalizedOrZero)), light = scene.frame.shipSun, sky = scene.frame.shipSky
        let shine = tone * (SIMD3(light.x, light.y, light.z) * Float(0.25 + 0.75 * sun) * scene.frame.panelsStarboard.w + SIMD3(sky.x, sky.y, sky.z) * 0.7)
        scene.grains.append(GrainScene(frame: f, data: GrainData(axisX: SIMD4(turn.act(x).float, 0.001), axisY: SIMD4(turn.act(y).float, 0), axisZ: SIMD4(turn.act(normal).float, 0), origin: SIMD4(place.float, 0), tone: SIMD4(shine, Float(2.1 - 1.2 * air)), shape: SIMD4(max(1, scene.pixelHeight / 900), 3, 0.0024, Float(0.6 + 0.4 * air)))))
    }

    /// Dust around the core of a comet and at the start of its tail.
    func addDust(_ id: BodyID, head: Vec3, tails: CometTails, scale k: Double, clock: Double, to scene: inout RenderScene) {
        guard scene.options.showParticles else { return }
        let isNew = grains.dust?.id != id || clock < grains.dust!.clock, dt = lapse(grains.dust?.clock, clock)
        grains.dust = (id, clock)
        if isNew { particles.clear(.dust) }
        let near = tails.dustPosition(0.2).normalizedOrZero, far = tails.dustPosition(1).normalizedOrZero, bend = far - near
        let laws = (0..<(isNew ? 260 : 1)).map { _ -> ParticleLaw in
            grains.number &+= 1
            var l = ParticleLaw(dt: Float(isNew ? 0.06 : dt), step: grains.number)
            l.way = near.float; l.box = bend.float; l.rate = 1.5; l.level = Float(min(1, 0.35 + tails.activity.squareRoot())); return l
        }
        guard let f = particles.advance(.dust, laws, start: { ParticleState(.dust) }) else { return }
        // Twenty units reach as far as the visible coma and a little into the tail.
        var d = GrainData(); d.axisX.w = Float(tails.coma * k / 9); d.origin = SIMD4(head.float, 0); d.tone = SIMD4(1.0, 0.93, 0.80, 0.16 * Float(min(1.4, 0.5 + tails.activity.squareRoot()))); d.shape.x = 1.25 * max(1, scene.pixelHeight / 900)
        scene.grains.append(GrainScene(frame: f, data: d))
    }

    /// The asteroid belt of the orrery: twelve thousand rocks on their own orbits, solved anew for every frame.
    func addBelt(_ time: SimulationTime, camera: Vec3, to scene: inout RenderScene) {
        guard scene.options.showParticles, scene.options.showBelt else { return }
        let last = grains.belt, isNew = last.map { abs($0 - time.seconds) > 3000 * Astro.day } ?? true || particles.frame(.belt) == nil
        grains.belt = time.seconds; grains.number &+= 1
        if isNew { particles.clear(.belt) }
        var law = ParticleLaw(dt: Float(isNew ? 0 : (time.seconds - last!) / Astro.day), step: grains.number)
        law.level = 1
        guard let f = particles.advance(.belt, [law], start: { ParticleState.belt(at: time) }) else { return }
        var d = GrainData(); d.origin = SIMD4((-camera).float, 0); d.tone = SIMD4(0.80, 0.68, 0.54, 0.40); d.shape = SIMD4(1.25 * max(1, scene.pixelHeight / 900), 1, 0, 1)
        scene.grains.append(GrainScene(frame: f, data: d))
    }
}
