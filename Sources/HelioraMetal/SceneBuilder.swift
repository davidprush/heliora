import Foundation
import HelioraCore
import simd

public struct RenderOptions: Hashable, Sendable {
    public var samples = 4
    public var allowSceneDetailReduction = true
    public var qualityTier: QualityTier = .classic
    public var atmosphereSteps = 12
    public var bloom = 0.62
    public var exposure = 1.0
    public var starBrightness = 1.0
    public var showOrbits = true
    public var showTrajectory = true
    public var showBelt = true
    public var showSwarm = true
    public var showMarkers = true
    /// Names of places near the ground.
    public var showBeacons = true
    /// Ice jets and auroras.
    public var showEffects = true
    /// The ship's own marks: its target, its path and its direction of travel.
    public var showNavigation = true
    /// Strength of the planets' orbit lines in space.
    public var orbitGlow = 1.0
    public var overlays = SceneOverlays()
    /// Constellations, grids and names on the sky.
    public var sky = SkyOverlays()
    /// Free particles: ring ice, sparks, comet dust and the rocks of the belt.
    public var showParticles = true
    /// The modelled flight deck around the cockpit camera.
    public var showFlightDeck = true
    /// Stations with their orbits and names.
    public var showStations = true
    /// Civilian solar-system traffic transponder markers.
    public var showTrafficTransponders = true
    /// Optional cockpit canopy glass frost & atmospheric entry micro-reflections.
    public var showCanopyEffects = true
    public init() {}
}

public struct SceneLabel: Identifiable, Sendable {
    public enum Style: Sendable { case planet, moon, sun, ship, target, node, apsis, swarm, contact, hostile, lagrange, landmark, station, probe, constellation, star, deepSky, grid, ecliptic }
    public var id: String
    public var text: String
    /// 0...1 from the top left.
    public var point: SIMD2<Double>
    /// Gap between the point and the text, as a share of the view height.
    public var offset: Double
    public var style: Style
    public var body: BodyID?
    /// Set for sensor contacts.
    public var contact: UUID?
    public var lagrange: LagrangeID?
    /// Set for deep-sky objects.
    public var deepSky: String?
}

/// Everything the renderer needs for one frame.
public struct RenderScene {
    var frame = FrameUniforms()
    var spheres: [SphereInstance] = []
    var airs: [SphereInstance] = []
    var rings: [SphereInstance] = []
    var suns: [SphereInstance] = []
    var sprites: [SpriteInstance] = []
    var segments: [SegmentInstance] = []
    var deepSky: [DeepSkyData] = []
    var rocks: [RockInstance] = []
    var rockSun = SIMD4<Float>.zero
    var plumes: [PlumeInstance] = []
    var comets: [CometInstance] = []
    var auroras: [AuroraInstance] = []
    var plasmaTori: [PlasmaTorusInstance] = []
    /// Bodies whose ground is fading in. They are drawn without depth, so the ground can cover them.
    var underlay: [SphereInstance] = []
    var terrain: TerrainScene?
    /// Air around the camera, the ice of Saturn's rings, and the glow of air on entry.
    var air: AirScene?
    var ice: IceScene?
    var grains: [GrainScene] = [], cockpit: CockpitScene?, pixelHeight: Float = 900
    var plasma: PlasmaData?
    /// Gas that bends the light behind it.
    var hotGas: [HotGas] = []
    var dustRings: [SphereInstance] = []
    /// How many sprites lie beyond the air.
    var farSprites = 0
    /// Stations and probes near the camera, and the arrows of a planned burn.
    var structures: [StructureDraw] = []
    var dynamicMeshes: [Int: [HullVertex]] = [:]
    var handles: [HandleInstance] = []
    public var screenHandles: [ScreenHandle] = []
    var showsNoseRing = false
    /// Landing gear at its present angle.
    var gear: [HullVertex] = [], gearExtension: Float = 0
    var showsShip = false
    var showsSky = true
    public var labels: [SceneLabel] = []
    public var pose = CameraPose(position: .zero, forward: [1, 0, 0], up: [0, 0, 1], fieldOfView: 45, near: 1)
    public var options = RenderOptions()
    /// Cockpit canopy glass effects: x = cryogenic frost, y = entry micro-reflection.
    var canopyFX = SIMD2<Float>.zero
    public var cinemaFX = SIMD4<Float>(1, 0, 0.32, 0)
    /// Internal render scale. 1 keeps the full 1.14.0 picture. Heavy extended scenes may draw slightly smaller and resample.
    public var detailScale: Double = 1
}

/// Turns the simulation into camera-relative instances. Subtraction happens in double precision, then drawing in single.
public final class SceneBuilder {
    /// Pages of the flight deck, the readings on them, and how the pilot's head moves.
    public var deckPages = CockpitPage.standard, deckMachine = CockpitMachine(), cabin = CabinMotion()
    public var compute: any ComputeBackend { didSet { beltTime = nil } }
    /// Particles, which MLX or the Swift solver flies.
    public let particles = ParticleDesk()
    var grains = GrainMemory()
    private let belt = AsteroidBelt()
    private let swarm = SurveyBeacons()
    private var beltTime: Double?, swarmTime: Double?, beltPositions: [SIMD3<Float>] = [], swarmPositions: [SIMD3<Float>] = []
    var nearbyCacheKey: [Double] = []
    var nearbyCacheLegs: [(legIndex: Int, points: [Vec3])] = []
    /// Lines on the sky and orbit lines, which hardly change from frame to frame.
    var skyLines: [SkyLineKey: [SegmentInstance]] = [:]
    private var paths: [PathKey: (time: Double, points: [Vec3])] = [:]
    private struct PathKey: Hashable { var id: BodyID; var isOrrery: Bool }
    /// The Lagrange point that the crew has picked.
    public var chosenPoint: LagrangeID?
    /// The handle that is being pulled or lies under the pointer.
    public var activeHandle: NodeHandle?
    /// Turns of the ground track on the map. Zero hides it.
    public var groundTrackTurns = 0.0
    var lastForecast: KeptForecast?
    var keptTrack: KeptTrack?
    private var keptGear: (extension: Float, mesh: [HullVertex]) = (0, [])

    public init(compute: any ComputeBackend = CPUComputeBackend()) {
        self.compute = compute
    }

    /// Moves the belt and the beacons on, if the picture shows them.
    private func refresh(_ time: SimulationTime, _ options: RenderOptions) {
        // A trip to the graphics chip and back takes longer than a few thousand orbits take here.
        func solve(_ batch: OrbitBatch) -> [SIMD3<Float>] { (batch.count < 8192 ? nil : try? compute.positions(batch, at: time.seconds)) ?? CPUComputeBackend().positions(batch, at: time.seconds) }
        func isOld(_ t: Double?) -> Bool { t.map { abs($0 - time.seconds) >= 1800 } ?? true }
        if options.showBelt, isOld(beltTime) { beltTime = time.seconds; beltPositions = solve(belt.batch) }
        if options.showSwarm, isOld(swarmTime) { swarmTime = time.seconds; swarmPositions = solve(swarm.orbits) }
    }

    /// A body's path around its host in km, or in orrery units. Kept until the body has moved a thousandth of its distance.
    func path(_ body: Body, _ sky: EphemerisSnapshot, isOrrery: Bool) -> [Vec3] {
        let key = PathKey(id: body.id, isOrrery: isOrrery), rel = sky[body.id] - sky[body.parent ?? .sol]
        if let p = paths[key], abs(p.time - sky.time.seconds) < 1e-3 * rel.position.length / max(rel.velocity.length, 1e-9) { return p.points }
        let raw = Ephemeris.orbitPath(of: body, at: sky.time, segments: body.parent != .sol ? 160 : isOrrery ? 240 : 200), points = isOrrery ? raw.map(SceneBuilder.orreryPoint) : raw
        paths[key] = (sky.time.seconds, points)
        return points
    }

    func begin(_ pose: CameraPose, size: SIMD2<Float>, options: RenderOptions, clock: Double) -> RenderScene {
        var scene = RenderScene()
        scene.pose = pose
        scene.options = options
        scene.pixelHeight = size.y
        scene.frame = pose.uniforms(size: size)
        scene.frame.sun.w = Float(clock)
        scene.frame.options = SIMD4(Float(options.atmosphereSteps), Float(options.starBrightness), Float(options.exposure), 0)
        scene.frame.shipState.w = Float(options.bloom)
        addDeepSky(to: &scene, size: size)
        return scene
    }

    func add(_ body: Body, center: Vec3, radius: Double, sun: Vec3, time: SimulationTime, clock: Double, to scene: inout RenderScene, size: SIMD2<Float>, brightness: Float = 1, sky: EphemerisSnapshot? = nil, showTorus: Bool = true) {
        let distance = center.length, look = BodyAppearance.of(body.id)
        let pixels = radius / max(distance, radius * 1e-3) / tan(scene.pose.fieldOfView.radians / 2) * Double(size.y) / 2
        if body.id == .sol {
            var s = look.instance(center: center.float, radius: Float(radius), orientation: body.orientation(at: time), sun: [0, 0, 1], time: Float(clock), ring: nil)
            s.colorA.w = brightness
            scene.suns.append(s)
            // A star keeps a glare however small its disc is.
            let glare = Float(min(420, 26 + pixels * 2.2)) * max(1, size.y / 900)
            if pixels < 60 { scene.sprites.append(SpriteInstance(position: SIMD4(center.float, glare), color: SIMD4(SIMD3(1.0, 0.82, 0.58) * 1.5, 0))) }
            return
        }
        let direction = sun.normalizedOrZero, isComet = body.kind == .comet
        if pixels < 1.3 {
            let phase = Float(0.25 + 0.75 * max(0, (1 - center.normalizedOrZero.dot(direction)) / 2))
            let strength = isComet ? Float(0.5) : body.parent == .sol ? Float(1.5) : Float(min(1, 0.25 + pixels))
            scene.sprites.append(SpriteInstance(position: SIMD4(center.float, (body.parent == .sol && !isComet ? 4.4 : 2.6) * max(1, size.y / 900)), color: SIMD4(look.tint * phase * strength, 0)))
            return
        }
        let turn = body.orientation(at: time)
        var s = look.instance(center: center.float, radius: Float(radius), orientation: turn, sun: direction.float, time: Float(clock), ring: body.ring)
        if let sky { SkyEffects.shade(&s, body.id, in: sky) }
        let figure = body.figure
        if figure.flattening > 0 {
            // Flattened planets are drawn from their equator, and ring sizes follow it.
            let grow = Float(figure.equatorial / body.radius)
            s.center.w *= grow; s.ring.x /= grow; s.ring.y /= grow; s.ground.w = Float(figure.flattening)
        }
        if let g = LandformList.shared.ranges[body.id] { s.ground = SIMD4(Float(g.lowerBound), Float(g.count), Float(body.radius), s.ground.w) }
        if scene.options.showEffects, pixels > 7 {
            if let a = SkyEffects.aurora(body.id, center: center, radius: radius, orientation: turn, sun: direction, wind: sky.map { SolarWind.around(body.id, in: $0) }) { scene.auroras.append(a) }
            if showTorus, body.id == .jupiter, pixels > 28, center.length > radius * 3.5 {
                let ioOffset = sky.map { $0[.io].position - $0[.jupiter].position }
                scene.plasmaTori.append(SkyEffects.ioPlasmaTorus(center: center, radius: radius, orientation: turn, ioOffset: ioOffset, clock: clock))
            }
            if pixels > 26 { addFountain(body, center: center, radius: radius, orientation: turn, sun: direction, clock: clock, to: &scene) }
            scene.plumes += SkyEffects.jets(body.id, center: center, scale: radius / body.radius, orientation: turn, sun: direction)
        }
        scene.spheres.append(s)
        if look.air != nil { scene.airs.append(s) }
        if let ring = body.ring { if ring.kind == .dust { scene.dustRings.append(s) } else { scene.rings.append(s) } }
    }

    func sort(_ scene: inout RenderScene) {
        func d(_ s: SphereInstance) -> Float { simd_length_squared(SIMD3(s.center.x, s.center.y, s.center.z)) }
        scene.spheres.sort { d($0) > d($1) }
        scene.airs.sort { d($0) > d($1) }
        scene.rings.sort { d($0) > d($1) }
    }

    func polyline(_ points: [Vec3], alpha: (Int) -> Float, color: SIMD3<Float>, width: Float, dash: Float = 0, scale: Float, to scene: inout RenderScene) {
        guard points.count > 1 else { return }
        var run: Float = 1
        for i in 0..<(points.count - 1) {
            let next = run + dash / Float(points.count)
            scene.segments.append(SegmentInstance(a: SIMD4(points[i].float, alpha(i)), b: SIMD4(points[i + 1].float, alpha(i + 1)), color: SIMD4(color, width * scale), style: dash > 0 ? SIMD4(run, next, 0, 0) : .zero))
            run = next
        }
    }

    // MARK: Flight

    /// The camera for a rig, kept above the ground.
    public static func flightPose(_ rig: CameraRig, simulation sim: Simulation) -> CameraPose {
        var pose = openPose(rig, simulation: sim)
        guard rig.preset != .map, let field = HeightField.of(sim.ship.reference) else { return pose }
        let center = sim.ephemeris[sim.ship.reference].position, arm = pose.position - center, r = arm.length
        guard r - field.body.radius < field.range.upperBound + 5 else { return pose }
        let d = arm / r, over = r - field.body.radius - field.height(field.body.orientation(at: sim.time).inverse.act(d))
        if over < 0.0022 { pose.position += d * (0.0022 - over) }
        pose.near = min(pose.near, 0.0004)
        return pose
    }

    private static func openPose(_ rig: CameraRig, simulation sim: Simulation) -> CameraPose {
        let ship = sim.shipState.position, q = sim.ship.attitude, metres = rig.distance / 1000
        func swing(_ x: Vec3, _ y: Vec3, _ z: Vec3) -> Vec3 { x * cos(rig.pitch) * cos(rig.yaw) + y * cos(rig.pitch) * sin(rig.yaw) + z * sin(rig.pitch) }
        switch rig.preset {
        case .map: return mapPose(rig, simulation: sim)
        case .chase:
            let out = swing(q.act([-1, 0, 0]), q.act([0, 1, 0]), q.act([0, 0, 1])), up = q.act([0, 0, 1])
            // The view leads the nose a little, so the ship sits off-centre and the flight path stays clear.
            return CameraPose(position: ship + out * metres, forward: -out + q.act([1, 0, 0]) * 0.06, up: up, fieldOfView: rig.fieldOfView, near: 0.002)
        case .orbit:
            let out = swing([1, 0, 0], [0, 1, 0], [0, 0, 1])
            return CameraPose(position: ship + out * metres, forward: -out, up: [0, 0, 1], fieldOfView: rig.fieldOfView, near: 0.002)
        case .cockpit:
            let look = simd_quatd(angle: rig.yaw, axis: [0, 0, 1]) * simd_quatd(angle: rig.pitch, axis: [0, 1, 0])
            return CameraPose(position: ship + q.act(Vec3(CockpitMesh.eye) / 1000), forward: (q * look).act([1, 0, 0]), up: q.act([0, 0, 1]), fieldOfView: rig.fieldOfView, near: 0.0001)
        case .surface:
            if sim.surface.isLanded, sim.rover.isDeployed, let rp = sim.roverPlacement() {
                let roverPos = sim.ephemeris[sim.ship.reference].position + rp.bodyRelativeKm
                let fwd = rp.attitude.act([1, 0, 0]), up = rp.attitude.act([0, 0, 1]), right = rp.attitude.act([0, -1, 0])
                if sim.rover.cameraMode == .firstPersonCab {
                    let eye = roverPos + up * 0.0033 + fwd * 0.0012
                    return CameraPose(position: eye, forward: (fwd + up * 0.04).normalizedOrZero, up: up, fieldOfView: 58, near: 0.0005)
                } else {
                    let camPos = roverPos - fwd * 0.0135 + right * 0.0044 + up * 0.0040
                    let aim = (roverPos + fwd * 0.0065 + up * 0.0020 - camPos).normalizedOrZero
                    return CameraPose(position: camPos, forward: aim, up: up, fieldOfView: 54, near: 0.0008)
                }
            }
            // Around the ship over the local horizon. It turns with the ground, so the view of a parked ship stands still.
            let up = sim.ship.local.position.normalizedOrZero, pole = Catalog.body(sim.ship.reference).pole, flat = pole - up * pole.dot(up)
            let north = flat.length > 1e-6 ? flat.normalizedOrZero : up.anyPerpendicular, out = swing(north, up.cross(north), up)
            return CameraPose(position: ship + out * metres, forward: up * 0.05 - out, up: up, fieldOfView: rig.fieldOfView, near: 0.002)
        case .eva: return evaCameraPose(rig, simulation: sim)
        case .docking:
            let fwd = q.act([1, 0, 0]), up = q.act([0, 0, 1]), right = q.act([0, -1, 0])
            let eye = ship + fwd * 0.018 + up * 0.0022
            if let st = Station.table.min(by: { (sim.ephemeris[$0.body].position + $0.local(at: sim.time).position - sim.shipState.position).length < (sim.ephemeris[$1.body].position + $1.local(at: sim.time).position - sim.shipState.position).length }),
               (sim.ephemeris[st.body].position + st.local(at: sim.time).position - sim.shipState.position).length < 80 {
                let targetPos = sim.ephemeris[st.body].position + st.local(at: sim.time).position
                let aim = (targetPos - eye).normalizedOrZero
                let aimRight = aim.cross(up).normalizedOrZero
                let aimUp = aimRight.cross(aim).normalizedOrZero
                return CameraPose(position: eye, forward: aim, up: aimUp.length > 0.1 ? aimUp : up, fieldOfView: rig.fieldOfView, near: 0.0006)
            }
            return CameraPose(position: eye, forward: (fwd + right * (rig.yaw * 0.25) + up * (rig.pitch * 0.25)).normalizedOrZero, up: up, fieldOfView: rig.fieldOfView, near: 0.0006)
        case .flyby:
            let id = sim.target
            let to = (sim.ephemeris[id].position - ship).normalizedOrZero
            let y = to.anyPerpendicular, z = to.cross(y)
            let out = swing(-to, y, z)
            return CameraPose(position: ship + out * metres, forward: (to * 0.78 - out * 0.52).normalizedOrZero, up: z, fieldOfView: rig.fieldOfView, near: 0.002)
        case .planet, .target:
            let id = rig.preset == .planet ? sim.ship.reference : sim.target
            let to = (sim.ephemeris[id].position - ship).normalizedOrZero, y = to.anyPerpendicular, z = to.cross(y)
            let out = swing(-to, y, z)
            return CameraPose(position: ship + out * metres, forward: (to * 0.55 - out).normalizedOrZero, up: z, fieldOfView: rig.fieldOfView, near: 0.002)
        }
    }

    public func flight(_ sim: Simulation, rig: CameraRig, pose custom: CameraPose? = nil, size: SIMD2<Float>, options: RenderOptions, clock: Double) -> RenderScene {
        refresh(sim.time, options)
        var pose = custom ?? SceneBuilder.flightPose(rig, simulation: sim)
        if custom == nil, rig.preset == .cockpit, !cabin.isStill {
            // The head moves against the seat, so the deck and the sky shift a little.
            let q = sim.ship.attitude, turn = simd_quatd(angle: cabin.tilt, axis: q.act([1, 0, 0])) * simd_quatd(angle: cabin.nod, axis: q.act([0, 1, 0]))
            pose = CameraPose(position: pose.position + q.act(cabin.eye) / 1000, forward: turn.act(pose.forward), up: turn.act(pose.up), fieldOfView: pose.fieldOfView, near: pose.near)
        }
        let camera = pose.position, scale = max(1, size.y / 900)
        var scene = begin(pose, size: size, options: options, clock: clock)
        let eph = sim.ephemeris, ship = sim.shipState.position, reference = sim.ship.reference, aspect = Double(size.x / size.y)

        for (i, body) in Catalog.bodies.enumerated() {
            let center = eph.states[i].position - camera
            add(body, center: center, radius: body.radius, sun: -eph.states[i].position, time: sim.time, clock: clock, to: &scene, size: size, brightness: 1.25, sky: eph)
            if body.id == reference { addGround(body, center: center, sim, to: &scene); addAir(body, center: center, sim, clock: clock, to: &scene) }
            if body.kind == .comet { addComet(body.id, center: center, scale: 1, eph, clock: clock, to: &scene, size: size) }
            // Without the ship's own marks, a home world that is only a dot gets its name too.
            guard options.showMarkers, body.id != reference || (!options.showNavigation && apparent(body.radius, center.length, pose) < 0.02), let p = pose.project(center, aspect: aspect), !isCovered(center, eph, camera: camera, except: body.id) else { continue }
            let near = body.kind == .asteroid || body.kind == .comet ? body.id == sim.target || center.length < Astro.au * 0.5 : body.parent == nil || body.parent == .sol || body.parent == reference || body.parent == Catalog.body(reference).parent || body.id == sim.target
            if rig.preset == .map, custom == nil, body.parent != reference, body.id != .sol { continue }
            if near || body.id == reference, body.id != sim.target || !options.showNavigation { scene.labels.append(SceneLabel(id: body.id.rawValue, text: body.name, point: p, offset: 0.012 + apparent(body.radius, center.length, pose), style: body.id == .sol ? .sun : body.kind == .planet || body.kind == .dwarfPlanet ? .planet : .moon, body: body.id)) }
        }
        if options.showMarkers { addLagrange(sim, camera: camera, aspect: aspect, scale: scale, to: &scene) }

        if options.showBelt {
            for (i, p) in beltPositions.enumerated() where i % 3 == 0 {
                scene.sprites.append(SpriteInstance(position: SIMD4((Vec3(p) * Astro.au - camera).float, (1.3 + 1.2 * belt.sizes[i]) * scale), color: SIMD4(SIMD3(0.55, 0.46, 0.36) * 0.16, 3)))
            }
        }
        if options.showSwarm {
            for p in swarmPositions { scene.sprites.append(SpriteInstance(position: SIMD4((Vec3(p) * Astro.au - camera).float, 2.6 * scale), color: SIMD4(SIMD3(1.0, 0.70, 0.26) * 0.55, 0))) }
        }

        scene.farSprites = scene.sprites.count
        // Ship.
        let q = sim.ship.attitude, m: Float = 0.001, x = q.act([1, 0, 0]).float, y = q.act([0, 1, 0]).float, z = q.act([0, 0, 1]).float
        let isMap = rig.preset == .map && custom == nil
        let isInside = rig.preset == .cockpit && custom == nil
        scene.showsShip = !isMap && (!isInside || options.showFlightDeck) || custom != nil
        scene.frame.shipMatrix = simd_float4x4(columns: (SIMD4(x * m, 0), SIMD4(y * m, 0), SIMD4(z * m, 0), SIMD4((ship - camera).float, 1)))
        let sun = (-ship).normalizedOrZero
        scene.frame.sun = SIMD4(sun.float, Float(clock))
        scene.frame.panelsStarboard.w = Float(Eclipse.sunlight(at: ship, in: eph).view.share)
        scene.frame.shadowMatrix = SceneBuilder.shadowMatrix(sun: q.inverse.act(sun).float)
        scene.frame.shipState = SIMD4(Float(sim.driveThrottle), Float(sim.radiatorLoad.clamped(0, 1)), m, Float(options.bloom))
        SceneBuilder.showPanels(sim.systems, in: &scene)
        PlanetGlow.strongest(at: ship, in: eph)?.apply(to: &scene.frame)
        if isInside, options.showFlightDeck { scene.cockpit = CockpitScene(sim, frame: scene.frame, pages: deckPages, machine: deckMachine) }
        if scene.showsShip { addPlumes(sim, origin: ship - camera, axes: (x, y, z), to: &scene) }

        if scene.showsShip, sim.surface.gearExtension > 0.01 {
            let out = Float(sim.surface.gearExtension)
            if keptGear.extension != out { keptGear = (out, MeridianMesh.gear(extension: out)) }
            scene.gear = keptGear.mesh; scene.gearExtension = out
        }
        let isLow = sim.readings.regime == .nearGround || sim.readings.regime == .landed
        if scene.showsShip, scene.terrain != nil, isLow || sim.readings.clearance < 0.4 { scene.terrain!.ship = scene.terrain!.anchor.orientation.inverse.act(ship - camera) }

        addSurroundings(sim, camera: camera, clock: clock, to: &scene)

        // Orbit lines belong to space. Inside the air they only clutter the sky.
        let isAtPort = sim.docking != nil && !isMap && sim.dockingReadings.map { $0.range < 2 } ?? sim.isDocked
        let isAirborne = isLow || isAtPort || scene.ice != nil || (scene.air?.opacity ?? 0) > 0.6
        if options.showOrbits, !isAirborne { addFlightOrbits(sim, camera: camera, scale: scale, to: &scene) }
        if options.showTrajectory, options.showNavigation, !isAirborne { addShipOrbit(sim, isMap: isMap, camera: camera, aspect: aspect, scale: scale, to: &scene); addVoyage(sim, camera: camera, scale: scale, to: &scene) }
        addStations(sim, camera: camera, aspect: aspect, isMap: isMap, scale: scale, clock: clock, to: &scene)
        addCivilianTraffic(sim, camera: camera, aspect: aspect, isMap: isMap, scale: scale, clock: clock, to: &scene)
        addSurfaceRoverAndBeacons(sim, camera: camera, aspect: aspect, scale: scale, clock: clock, to: &scene)
        addSurfaceOutpostAndPath(sim, camera: camera, aspect: aspect, scale: scale, clock: clock, to: &scene)
        scene.cinemaFX = sim.cinemaMode.metalVector
        addEVASuitAndTether(sim, camera: camera, aspect: aspect, scale: scale, clock: clock, to: &scene)
        addRendezvousCorridor(sim, camera: camera, aspect: aspect, scale: scale, clock: clock, to: &scene)
        addLocalAsteroidCluster(sim, camera: camera, aspect: aspect, scale: scale, clock: clock, to: &scene)
        addActiveCometHeliora(sim, camera: camera, aspect: aspect, scale: scale, to: &scene)
        addInterstellarCometBorealis(sim, camera: camera, aspect: aspect, scale: scale, to: &scene)
        addOrbitToSurfaceEffects(sim, camera: camera, aspect: aspect, scale: scale, clock: clock, to: &scene)
        addFlightPathReplayRibbon(sim, camera: camera, aspect: aspect, scale: scale, to: &scene)
        addCoopWingmanFormation(sim, camera: camera, aspect: aspect, scale: scale, clock: clock, to: &scene)
        if options.showCanopyEffects, isInside {
            let cryoBodies: Set<BodyID> = [.europa, .titan, .enceladus, .pluto, .triton]
            let frost: Float = (sim.surface.isLanded && cryoBodies.contains(sim.ship.reference)) ? 0.85 : (cryoBodies.contains(sim.ship.reference) && sim.readings.clearance < 15 ? 0.45 : 0.0)
            let entryRef: Float = Float((sim.readings.heating / 1.5).clamped(0, 1))
            scene.canopyFX = SIMD2(frost, entryRef)
        }
        let cme = SolarWind.cme(at: ship, time: sim.time, forcedStorm: sim.forcedSolarStorm)
        if !scene.suns.isEmpty {
            scene.suns[0].colorB.w = Float(max(cme.isActive ? (cme.fluxMultiplier - 1.0) / 4.2 : 0.0, sim.forcedSolarStorm))
        }
        if cme.auroraBoost > 1.01 {
            let boost = Float(cme.auroraBoost)
            for idx in scene.auroras.indices {
                scene.auroras[idx].low.w *= boost * 1.55
                scene.auroras[idx].shape.y = min(1.0, scene.auroras[idx].shape.y + 0.45 * (boost - 1.0))
            }
        }
        addProbes(sim, camera: camera, aspect: aspect, isMap: isMap, scale: scale, clock: clock, to: &scene)
        if isMap { addMapMarks(sim, camera: camera, aspect: aspect, scale: scale, to: &scene) }
        if options.showMarkers {
            if options.showNavigation, !isMap { addMarkers(sim, camera: camera, aspect: aspect, scale: scale, to: &scene) }
            addContacts(sim, camera: camera, aspect: aspect, scale: scale, to: &scene)
        }
        addOverlays(eph, camera: camera, aspect: aspect, scale: scale, to: &scene)
        if options.overlays.forces, isMap, reference != .sol { addForces(sim, camera: camera, aspect: aspect, scale: scale, to: &scene) }
        if options.showBeacons, options.showMarkers { addBeacons(sim, camera: camera, aspect: aspect, scale: scale, to: &scene) }
        addGlare(to: &scene, aspect: aspect)
        addSkyOverlays(to: &scene, aspect: aspect, scale: scale)
        sort(&scene)
        // Names under the sill would lie on the instruments.
        if scene.cockpit != nil {
            let ty = tan(pose.fieldOfView.radians / 2)
            scene.labels.removeAll { l in let d = q.inverse.act(pose.forward + pose.right * ((l.point.x * 2 - 1) * ty * aspect) + pose.up * ((1 - l.point.y * 2) * ty)); return d.z < -0.15 * (d.x * d.x + d.y * d.y).squareRoot() }
        }
        // Heavy atmospheric entry and low-altitude surface/sea flights scale internally in both interactive and benchmark paths.
        if options.allowSceneDetailReduction {
            if reference == .earth, scene.plasma != nil {
                scene.detailScale = min(scene.detailScale, 0.84)
            }
            if let t = scene.terrain, scene.air != nil, t.anchor.clearance < 2.0 {
                if reference == .earth { scene.detailScale = min(scene.detailScale, 0.76) }
                else if reference == .mars { scene.detailScale = min(scene.detailScale, 0.84) }
            }
        }
        return scene
    }

    /// Named places in sight, and the spot the ship is landing on.
    private func addBeacons(_ sim: Simulation, camera: Vec3, aspect: Double, scale: Float, to scene: inout RenderScene) {
        guard let t = scene.terrain, let field = HeightField.of(t.anchor.body) else { return }
        let r = field.body.radius, away = t.anchor.camera.length, horizon = sqrt(max(away * away - r * r, 0)) + sqrt(max(pow(r + field.range.upperBound, 2) - r * r, 0)) * 0.5
        func mark(_ id: String, _ text: String, _ d: Vec3, lift: Double, _ color: SIMD3<Float>, size: Float) {
            let p = t.anchor.orientation.act(d * (r + field.height(d) + lift) - t.anchor.camera), far = p.length
            guard far < horizon, let s = scene.pose.project(p, aspect: aspect) else { return }
            scene.sprites.append(SpriteInstance(position: SIMD4(p.float, size * scale), color: SIMD4(color, 1)))
            scene.labels.append(SceneLabel(id: id, text: "\(text) · \(Readout.distance(far))", point: s, offset: -0.016, style: .landmark, body: nil))
        }
        if case .land(let site)? = sim.surface.assist { mark("site", "Landing site", site.direction, lift: 0.004, [0.4, 1.3, 0.6], size: 13) }
        guard t.anchor.clearance < 600 else { return }
        for l in Landmark.on(t.anchor.body) where !sim.surface.isLanded || (SurfacePoint(l).direction - t.anchor.camera.normalizedOrZero).length * r > 0.5 { mark(l.id, l.name, SurfacePoint(l).direction, lift: min(0.4, 0.02 * t.anchor.clearance + 0.02), [1.2, 0.85, 0.32], size: 7) }
    }

    /// Height of the camera, in radii, where the ground starts to show and where it stands alone. The thick air of Venus reaches higher than that of the others.
    static func groundBand(_ body: Body) -> (far: Double, near: Double) { body.radius < 300 ? (0.6, 0.3) : body.id == .venus ? (0.06, 0.042) : (0.05, 0.026) }

    /// Real ground for the body under the ship, once the camera is low enough to see it.
    private func addGround(_ body: Body, center: Vec3, _ sim: Simulation, to scene: inout RenderScene) {
        guard let field = HeightField.of(body.id), let sphere = scene.spheres.last else { return }
        let q = body.orientation(at: sim.time), camera = q.inverse.act(-center), altitude = camera.length - body.radius, band = SceneBuilder.groundBand(body)
        guard altitude < band.far * body.radius else { return }
        let opacity = 1 - TerrainFade.smooth(band.near, band.far, altitude / body.radius), anchor = RenderAnchor(body: body.id, camera: camera, orientation: q, clearance: altitude - field.height(camera.normalizedOrZero), opacity: opacity)
        let here = sim.ephemeris[body.id].position, light = Eclipse.sunlight(at: scene.pose.position, in: sim.ephemeris)
        scene.terrain = TerrainScene(anchor: anchor, sphere: sphere, sun: q.inverse.act(-here).normalizedOrZero, sunlight: light.by == body.id ? 1 : light.view.share)
        scene.spheres.removeLast()
        if opacity < 1 { scene.underlay = [sphere] }
    }

    /// The sky and clouds of the body under the camera. They take over from the thin shell that is drawn from far away.
    private func addAir(_ body: Body, center: Vec3, _ sim: Simulation, clock: Double, to scene: inout RenderScene) {
        let here = sim.ephemeris[body.id].position, light = Eclipse.sunlight(at: scene.pose.position, in: sim.ephemeris), q = body.orientation(at: sim.time), arm = -center
        guard SkyOptics.of(body.id) != nil, arm.length < body.radius * 1.2 else { return }
        let ground = HeightField.of(body.id)?.height(q.inverse.act(arm).normalizedOrZero) ?? 0
        guard let air = AirScene(body.id, camera: arm, orientation: q, sun: (-here).normalizedOrZero, share: light.by == nil || light.by == body.id ? 1 : light.view.share, sunRadius: asin(min(1, Catalog.body(.sol).radius / max(here.length, 1))), clock: clock, near: Float(scene.pose.near), ground: ground) else { return }
        scene.air = air
        let left = Float(1 - air.opacity)
        if let i = scene.airs.lastIndex(where: { SIMD3($0.center.x, $0.center.y, $0.center.z) == center.float }) { if left < 0.01 { scene.airs.remove(at: i) } else { scene.airs[i].air.w *= left; scene.airs[i].airShape.z *= left; scene.airs[i].haze.w *= left } }
        // A bright sky drowns the stars.
        let sky = air.light(at: Double(air.frame.up.w)).sky, fade = 1 - Float(air.opacity) * (1 - exp(-(sky.x * 0.2 + sky.y * 0.7 + sky.z * 0.1) * 260))
        // Northern lights need a dark sky, and they stay near the poles.
        let height = Double(air.frame.sun.x * air.frame.up.x + air.frame.sun.y * air.frame.up.y + air.frame.sun.z * air.frame.up.z), polar = abs(q.inverse.act(arm).normalizedOrZero.z)
        if height > -0.07 || polar < 0.6 { scene.auroras.removeAll { SIMD3($0.center.x, $0.center.y, $0.center.z) == center.float } }
        scene.frame.options.y *= fade
    }

    /// Light on the ship from the sky, the glow of entry and the ice of the rings.
    private func addSurroundings(_ sim: Simulation, camera: Vec3, clock: Double, to scene: inout RenderScene) {
        let ship = sim.shipState.position, id = sim.ship.reference, body = Catalog.body(id), center = sim.ephemeris[id].position
        scene.frame.adapt = SIMD4(0.22, 0.85, 1.35, 1)
        if scene.terrain != nil || scene.air != nil { let near = Float(max(scene.terrain?.anchor.opacity ?? 0, scene.air?.opacity ?? 0)); scene.frame.adapt = SIMD4(0.22 + 0.48 * near, 0.85 - 0.42 * near, 1.35 + 1.65 * near, 1) }
        if let air = scene.air {
            let arm = ship - center, l = air.light(at: arm.length - body.figure.radius(body.orientation(at: sim.time).inverse.act(arm).normalizedOrZero)), k = Float(air.opacity)
            scene.frame.shipSun = SIMD4(simd_mix([1, 0.965, 0.91], l.sun, SIMD3(repeating: k)), 0); scene.frame.shipSky = SIMD4((l.sky * 0.5 + SIMD3(repeating: (l.sky.x + l.sky.y + l.sky.z) / 6)) * k * 0.8, k)
        }
        let entry = EntryFlow(mach: sim.readings.mach, density: sim.readings.airDensity / 1.225, heating: sim.readings.heating)
        if scene.showsShip {
            let load = sim.readings.dynamicPressure, cone = entry.cone(load: load), vapour = entry.vapour(load: load, isMoist: id == .earth || id == .titan)
            if max(cone, vapour) > 0.03, (ship - camera).length > 0.03 {
                let turning = (body.pole * (2 * .pi / max(body.dayLength, 1))).cross(ship - center), flow = (sim.ship.local.velocity - turning).normalizedOrZero, isCloud = vapour > cone, long = isCloud ? 0.075 : 0.24, wide = isCloud ? 0.016 : 0.030
                let tint = isCloud ? SIMD3<Float>(scene.frame.shipSun.x, scene.frame.shipSun.y, scene.frame.shipSun.z) * 1.1 : SceneBuilder.entryColor(id).cool
                scene.plumes.append(PlumeInstance(origin: SIMD4((ship - camera + flow * (isCloud ? 0.012 : 0.030)).float, Float(long)), axis: SIMD4((-flow).float, Float(wide)), color: SIMD4(tint, Float(max(cone, vapour)) * (isCloud ? 2.4 : 0.85)), shape: SIMD4(4, 4.7, Float(entry.spread * long / wide), 0)))
            }
        }
        if entry.level > 0, scene.showsShip {
            let turning = (body.pole * (2 * .pi / max(body.dayLength, 1))).cross(ship - center), flow = (sim.ship.local.velocity - turning).normalizedOrZero, level = Float(entry.level)
            let local = sim.ship.attitude.inverse.act(flow), front = abs(local.x) * 0.034 + abs(local.y) * 0.018 + abs(local.z) * 0.007, tone = SceneBuilder.entryColor(id)
            scene.frame.flow = SIMD4(flow.float, level)
            scene.plasma = PlasmaData(nose: SIMD4((ship - camera + flow * front).float, 0.30), back: SIMD4((-flow).float, 0.021), color: SIMD4(tone.cool, level * level * 0.62), shape: SIMD4(tone.hot, 3.7),
                                      flow: SIMD4(Float(0.40 + entry.standoff.clamped(0, 0.45)), Float(entry.ions), Float(entry.mach), Float(entry.density)))
            // From the seats the shock is all around, so it is drawn thinner to leave the view and the instruments clear.
            if scene.cockpit != nil || scene.pose.position == ship || (ship - camera).length < 0.03 { scene.plasma!.color.w *= 0.42 }
            addSparks(sim, level: entry.level, flow: flow, origin: ship - camera, clock: clock, to: &scene)
            let from = (ship - camera - flow * 0.020).float, back = -flow.float
            if entry.trail > 0.05 {
                scene.plumes.append(PlumeInstance(origin: SIMD4(from, Float(entry.trail)), axis: SIMD4(back, 0.0125), color: SIMD4(tone.cool, level * level * 0.80), shape: SIMD4(3, 9.1, 0, level)))
            }
            scene.hotGas.append(HotGas(from: from, to: from + back * 0.22, near: 0.016, far: 0.030, strength: Float(entry.shimmer), seed: 11))
        }
        if let ice = IceScene(planet: id, camera: camera - center, sun: (-camera).normalizedOrZero, share: Eclipse.sunlight(at: camera, in: sim.ephemeris).view.share, time: sim.time) { scene.ice = ice; scene.frame.flow.w = -1 }
        addIceGrains(sim, camera: camera - center, clock: clock, to: &scene)
        addKick(sim, camera: camera, clock: clock, to: &scene)
    }
    /// Glow of the shocked gas by what the air is made of.
    static func entryColor(_ id: BodyID) -> (cool: SIMD3<Float>, hot: SIMD3<Float>) {
        switch id {
        case .mars, .venus: ([0.62, 0.50, 1.15], [0.95, 0.92, 1.1])
        case .jupiter, .saturn, .uranus, .neptune: ([1.15, 0.40, 0.72], [1.2, 0.88, 0.95])
        case .titan, .pluto, .triton: ([0.70, 0.42, 1.2], [1.0, 0.85, 1.15])
        default: ([1.35, 0.44, 0.16], [1.3, 0.96, 0.72])
        }
    }

    private func apparent(_ radius: Double, _ distance: Double, _ pose: CameraPose) -> Double { min(0.6, radius / max(distance, radius) / tan(pose.fieldOfView.radians / 2) / 2) }

    /// Radiator panels as they are now: how far out, and which ones still work.
    static func showPanels(_ s: FlightSystems, in scene: inout RenderScene) {
        guard s.rules.hasSystems else { return }
        let p = (0..<6).map { Float(s.damage.panelFactor($0)) }
        scene.frame.panelsPort = SIMD4(p[0], p[1], p[2], Float(s.thermal.deployment))
        scene.frame.panelsStarboard = SIMD4(p[3], p[4], p[5], scene.frame.panelsStarboard.w)
    }

    static func contactColor(_ t: SensorTrack) -> SIMD3<Float> {
        if t.isDisabled { return [0.42, 0.46, 0.52] }
        switch t.classification {
        case .crew: return [0.30, 1.0, 0.62]
        case .neutral: return [0.55, 0.82, 1.1]
        case .hostile: return [1.25, 0.32, 0.24]
        case nil: return [1.05, 0.78, 0.30]
        }
    }

    /// Brackets for tracked contacts. A track that is only carried forward is drawn dimmer.
    private func addContacts(_ sim: Simulation, camera: Vec3, aspect: Double, scale: Float, to scene: inout RenderScene) {
        let ship = sim.shipState.position
        for t in sim.systems.tracks {
            let chosen = t.id == sim.systems.selected, p = t.state.position - camera, range = (t.state.position - ship).length, dim: Float = t.status == .coasting ? 0.45 : 1
            // Far beacons sit on top of their planets, so they are left to the orrery unless the crew has picked one.
            guard chosen || range < 3_000_000 else { continue }
            scene.sprites.append(SpriteInstance(position: SIMD4(p.float, (chosen ? 22 : 11) * scale), color: SIMD4(SceneBuilder.contactColor(t) * dim, chosen ? 2 : 1)))
            if chosen { scene.sprites.append(SpriteInstance(position: SIMD4(p.float, 7 * scale), color: SIMD4(SceneBuilder.contactColor(t) * dim, 3))) }
            guard let s = scene.pose.project(p, aspect: aspect) else { continue }
            var label = SceneLabel(id: t.id.uuidString, text: "\(t.name ?? "Unknown") · \(Readout.distance(range))", point: s, offset: chosen ? 0.026 : 0.014, style: t.classification == .hostile && !t.isDisabled ? .hostile : .contact, body: nil)
            label.contact = t.id
            scene.labels.append(label)
        }
    }

    /// Contacts in the orrery: around their planet on the side they really are, or on their own orbit of the Sun.
    private func addOrreryContacts(_ sim: Simulation, focus: BodyID, camera: Vec3, aspect: Double, scale: Float, to scene: inout RenderScene) {
        let eph = sim.ephemeris
        for t in sim.systems.tracks {
            let host = Catalog.body(t.reference), chosen = t.id == sim.systems.selected, rel = t.state.position - eph[t.reference].position
            let reach = host.id == .sol ? 0 : 1.55 + 0.35 * min(2, log10(max(1, rel.length / host.radius)))
            let p = (host.id == .sol ? SceneBuilder.orreryPoint(t.state.position) : SceneBuilder.orreryCenter(host, eph) + rel.normalizedOrZero * SceneBuilder.orreryRadius(host) * reach) - camera
            scene.sprites.append(SpriteInstance(position: SIMD4(p.float, (chosen ? 16 : 8) * scale), color: SIMD4(SceneBuilder.contactColor(t) * 1.3, chosen ? 2 : 1)))
            // Labels stay readable: only free-flying contacts, the chosen one, and those of the planet in focus.
            guard chosen || host.id == .sol || t.reference == focus, let s = scene.pose.project(p, aspect: aspect) else { continue }
            var label = SceneLabel(id: t.id.uuidString, text: t.name ?? "Unknown", point: s, offset: 0.016, style: t.classification == .hostile && !t.isDisabled ? .hostile : .contact, body: nil)
            label.contact = t.id
            scene.labels.append(label)
        }
    }

    static func shadowMatrix(sun: SIMD3<Float>) -> simd_float4x4 {
        let f = -simd_normalize(sun), r = simd_normalize(simd_cross(f, abs(f.z) < 0.9 ? [0, 0, 1] : [1, 0, 0])), u = simd_cross(r, f), k: Float = 1 / 42
        return simd_float4x4(columns: (SIMD4(r.x * k, u.x * k, f.x * k / 2, 0), SIMD4(r.y * k, u.y * k, f.y * k / 2, 0), SIMD4(r.z * k, u.z * k, f.z * k / 2, 0), SIMD4(0, 0, 0.5, 1)))
    }

    /// Jets of the open thruster ports. The gas has no light of its own.
    static func puffs(_ open: [Float], origin o: SIMD3<Float>, axes: (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)) -> [PlumeInstance] {
        func world(_ p: SIMD3<Float>) -> SIMD3<Float> { axes.0 * p.x + axes.1 * p.y + axes.2 * p.z }
        return zip(MeridianMesh.thrusters, open).enumerated().compactMap { i, use in
            let (t, k) = use
            guard k > 0 else { return nil }
            return PlumeInstance(origin: SIMD4(o + world(t.position + t.direction * 0.08) * 0.001, (7 + 9 * k) * 0.001), axis: SIMD4(world(t.direction), 1.7 * 0.001), color: SIMD4(0.86, 0.94, 1.0, 1.5 * (0.35 + 0.65 * k)), shape: SIMD4(1, Float(i) * 2.3, 0, k))
        }
    }
    /// The main torch and its two helpers, and the hot gas behind them. Air around the ship keeps the plume narrow.
    static func torch(_ throttle: Float, air: Float, origin o: SIMD3<Float>, axes: (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>), to scene: inout RenderScene) {
        guard throttle > 0.002 else { return }
        func world(_ p: SIMD3<Float>) -> SIMD3<Float> { (axes.0 * p.x + axes.1 * p.y + axes.2 * p.z) * 0.001 }
        let power = 0.35 + 0.65 * throttle, exit = o + world(MeridianMesh.nozzleExit), long = 96 * power * 0.001
        scene.plumes.append(PlumeInstance(origin: SIMD4(exit, long), axis: SIMD4(-axes.0, 3.6 * 0.001), color: SIMD4(0.10, 0.36, 1.25, 1.35 * power), shape: SIMD4(0, 1.7, air, throttle)))
        for p in MeridianMesh.auxiliaryExits { scene.plumes.append(PlumeInstance(origin: SIMD4(o + world(p), 36 * power * 0.001), axis: SIMD4(-axes.0, 1.65 * 0.001), color: SIMD4(0.12, 0.40, 1.3, 1.0 * power), shape: SIMD4(0, p.y, air, throttle))) }
        scene.hotGas.append(HotGas(from: exit - axes.0 * 0.003, to: exit - axes.0 * long * 1.5, near: 0.0062, far: 0.013, strength: (0.45 + 0.55 * air) * power, seed: 3))
    }

    private func addPlumes(_ sim: Simulation, origin: Vec3, axes: (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>), to scene: inout RenderScene) {
        let o = origin.float, throttle = Float(sim.driveThrottle)
        SceneBuilder.torch(throttle, air: Float((sim.readings.airDensity / 0.05).clamped(0, 1)), origin: o, axes: axes, to: &scene)
        scene.plumes += SceneBuilder.puffs(ReactionControl.openings(push: sim.rcsActivity.float, turn: sim.rotationActivity.float), origin: o, axes: axes)
    }

    private func addFlightOrbits(_ sim: Simulation, camera: Vec3, scale: Float, to scene: inout RenderScene) {
        let planet = Catalog.body(sim.ship.reference).parent == .sol ? sim.ship.reference : Catalog.body(sim.ship.reference).parent ?? .sol
        for body in Catalog.bodies where body.parent == .sol || (body.parent == planet && planet != .sol) {
            let isMoon = body.parent != .sol, origin = sim.ephemeris[body.parent!].position - camera, tint = BodyAppearance.of(body.id).tint
            // Small bodies would crowd the sky, so only the target's path is drawn.
            if body.id == planet || ((body.kind == .comet || body.kind == .asteroid || body.id == .ceres) && body.id != sim.target) { continue }
            let points = path(body, sim.ephemeris, isOrrery: false).map { origin + $0 }
            let glow = Float((isMoon ? 0.26 : 0.10) * scene.options.orbitGlow)
            polyline(points, alpha: { _ in glow }, color: tint * 0.5, width: 1.0, scale: scale, to: &scene)
        }
    }

    /// Points along a conic, denser near the start. Open orbits stop at the given distance.
    public static func conicPoints(_ el: OrbitalElements, limit: Double, count: Int = 260) -> [Vec3] {
        if el.isBound, el.apoapsis < limit {
            return (0...count).map { k in
                let u = Double(k) / Double(count) * 2 - 1
                return el.position(atTrueAnomaly: el.trueAnomaly + .pi * u * (0.3 + 0.7 * u * u))
            }
        }
        // True anomaly where the orbit reaches the limit.
        let c = ((el.semiLatusRectum / limit - 1) / max(el.eccentricity, 1e-9)).clamped(-1, 1), edge = min(acos(c), el.asymptote * 0.999)
        let now = remainder(el.trueAnomaly, 2 * .pi)
        guard abs(now) < edge else { return [] }
        return (0...count).map { k in let u = Double(k) / Double(count); return el.position(atTrueAnomaly: now + (edge - now) * u * (0.3 + 0.7 * u)) }
    }

    private func addShipOrbit(_ sim: Simulation, isMap: Bool, camera: Vec3, aspect: Double, scale: Float, to scene: inout RenderScene) {
        let origin = sim.ephemeris[sim.ship.reference].position - camera, el = sim.orbit, r = Catalog.body(sim.ship.reference).radius
        let limit = min(Ephemeris.sphereOfInfluence[Catalog.position(of: sim.ship.reference)], Astro.au * 60)
        if sim.transfer == nil {
            let points = SceneBuilder.conicPoints(el, limit: limit)
            // The line fades out beside the ship so it never cuts through the hull.
            let ship = sim.shipState.position - camera
            polyline(points.map { origin + $0 }, alpha: { i in Float(min(0.85, ((origin + points[i]) - ship).length / (r * 0.10))) }, color: [0.22, 0.72, 1.0], width: 1.7, scale: scale, to: &scene)
            if el.eccentricity > 0.004, scene.options.showMarkers {
                for (name, nu, height) in [("Pe", 0.0, el.periapsis - r), ("Ap", Double.pi, el.apoapsis - r)] where height.isFinite && height < limit {
                    let p = origin + el.position(atTrueAnomaly: nu)
                    scene.sprites.append(SpriteInstance(position: SIMD4(p.float, 6 * scale), color: SIMD4(0.3, 0.8, 1.0, 3)))
                    if let s = scene.pose.project(p, aspect: aspect) { scene.labels.append(SceneLabel(id: name, text: "\(name) \(Readout.distance(height))", point: s, offset: 0.014, style: .apsis, body: nil)) }
                }
            }
        }
        if isMap { addBurn(sim, camera: camera, aspect: aspect, scale: scale, to: &scene) } else if let n = sim.node {
            let after = sim.orbitAfterNode(n), at = origin + sim.stateAtNode(n).position
            polyline(SceneBuilder.conicPoints(after, limit: limit).map { origin + $0 }, alpha: { _ in 0.9 }, color: [1.0, 0.66, 0.20], width: 1.7, dash: 90, scale: scale, to: &scene)
            scene.sprites.append(SpriteInstance(position: SIMD4(at.float, 13 * scale), color: SIMD4(1.6, 1.0, 0.30, 1)))
            let s = sim.stateAtNode(n), v = n.vector(in: s).normalizedOrZero, reach = (at.length * 0.09)
            polyline([at, at + v * reach], alpha: { _ in 0.95 }, color: [1.5, 0.95, 0.3], width: 2.6, scale: scale, to: &scene)
            if scene.options.showMarkers, let p = scene.pose.project(at, aspect: aspect) { scene.labels.append(SceneLabel(id: "node", text: "Burn \(Readout.speed(n.deltaV))", point: p, offset: 0.02, style: .node, body: nil)) }
        }
        if let t = sim.transfer {
            let from = sim.shipState.position - camera, goal = t.goal().position - camera
            polyline((0...120).map { from + (goal - from) * pow(Double($0) / 120, 2) }, alpha: { i in i < 3 ? 0 : 0.7 }, color: [0.30, 0.95, 0.95], width: 1.5, dash: 70, scale: scale, to: &scene)
        }
    }

    private func addMarkers(_ sim: Simulation, camera: Vec3, aspect: Double, scale: Float, to scene: inout RenderScene) {
        let target = sim.ephemeris[sim.target].position - camera, body = Catalog.body(sim.target)
        if sim.target != sim.ship.reference {
            let size = Float(max(15, min(260, apparent(body.radius, target.length, scene.pose) * 900 * 1.3)))
            scene.sprites.append(SpriteInstance(position: SIMD4(target.float, size * scale), color: SIMD4(1.0, 0.72, 0.30, 2)))
            if let p = scene.pose.project(target, aspect: aspect) {
                scene.labels.append(SceneLabel(id: "target", text: "\(body.name) · \(Readout.distance((sim.ephemeris[sim.target].position - sim.shipState.position).length))", point: p, offset: Double(size) / 900 + 0.004, style: .target, body: sim.target))
            }
        }
        let v = sim.ship.local.velocity.normalizedOrZero
        for (d, color) in [(v, SIMD3<Float>(0.35, 1.0, 0.45)), (-v, SIMD3<Float>(1.0, 0.42, 0.35))] {
            scene.sprites.append(SpriteInstance(position: SIMD4(d.float, -11 * scale), color: SIMD4(color * 0.75, 4)))
        }
    }

    // MARK: Orrery

    /// Distances are compressed so Mercury and Pluto fit one view. Directions, order and phases stay true.
    public static func orreryPoint(_ p: Vec3) -> Vec3 {
        let r = p.length / Astro.au
        return r < 1e-9 ? .zero : p.normalizedOrZero * 10 * pow(r, 0.40)
    }
    public static func orreryRadius(_ body: Body) -> Double { body.id == .sol ? 2.9 : body.kind == .comet ? 0.10 : 0.92 * pow(body.radius / 6371, 0.42) * (body.parent == .sol ? 1 : 0.8) }

    static func orreryCenter(_ body: Body, _ eph: EphemerisSnapshot) -> Vec3 {
        guard let parent = body.parent, parent != .sol else { return orreryPoint(eph[body.id].position) }
        let host = Catalog.body(parent), order = Double(Catalog.moons(of: parent).firstIndex { $0.id == body.id } ?? 0)
        let start = host.ring.map { $0.opacity > 0.5 ? $0.outer + 0.35 : 1.7 } ?? 1.7
        return orreryPoint(eph[parent].position) + (eph[body.id].position - eph[parent].position).normalizedOrZero * orreryRadius(host) * (start + 0.55 * order)
    }

    public func orrery(_ sim: Simulation, rig: CameraRig, focus: BodyID, plan: TransferPlan? = nil, voyage: VoyagePlan? = nil, nearby: [VoyagePlan] = [], size: SIMD2<Float>, options: RenderOptions, clock: Double) -> RenderScene {
        // Live particles stand in for the belt here, so its older sprites need no places.
        var shown = options; shown.showBelt = options.showBelt && !options.showParticles; refresh(sim.time, shown)
        let eph = sim.ephemeris, center = SceneBuilder.orreryCenter(Catalog.body(focus), eph), aspect = Double(size.x / size.y), scale = max(1, size.y / 900)
        let out = Vec3(cos(rig.pitch) * cos(rig.yaw), cos(rig.pitch) * sin(rig.yaw), sin(rig.pitch))
        let pose = CameraPose(position: center + out * rig.distance, forward: -out, up: [0, 0, 1], fieldOfView: rig.fieldOfView, near: 0.02), camera = pose.position
        var scene = begin(pose, size: size, options: options, clock: clock)

        // A soft light from the viewer keeps planets readable when the Sun is behind them.
        scene.frame.options.w = 0.30
        scene.frame.options.y *= 1.7
        for body in Catalog.bodies {
            let p = SceneBuilder.orreryCenter(body, eph) - camera, radius = SceneBuilder.orreryRadius(body), isMoon = body.parent != nil && body.parent != .sol
            add(body, center: p, radius: radius, sun: -eph[body.id].position, time: sim.time, clock: clock, to: &scene, size: size, brightness: 0.95, sky: eph, showTorus: false)
            if body.kind == .comet { addComet(body.id, center: p, scale: nil, eph, clock: nil, to: &scene, size: size) }
            let close = isMoon ? p.length < 26 : true
            if options.showMarkers, close, let s = pose.project(p, aspect: aspect) {
                scene.labels.append(SceneLabel(id: body.id.rawValue, text: body.name, point: s, offset: 0.010 + apparent(radius * (body.id == .saturn ? 1.2 : 1), p.length, pose), style: body.id == .sol ? .sun : isMoon || body.kind == .comet || body.kind == .asteroid ? .moon : .planet, body: body.id))
            }
            if options.showOrbits, body.id != .sol {
                let tint = BodyAppearance.of(body.id).tint
                if !isMoon {
                    let points = path(body, eph, isOrrery: true).map { $0 - camera }, small = body.kind == .comet || body.kind == .asteroid
                    let active = body.id == sim.target || body.id == focus || body.id == options.overlays.orbitOf, half = Double(points.count) / 2
                    // The trail behind the body is brighter, which shows the direction of travel.
                    polyline(points, alpha: { i in let u = (half - Double(i)) / half; return Float((active ? 0.55 : small ? 0.13 : 0.28) + (u > 0 ? 0.55 * pow(1 - u, 2) : 0)) }, color: tint * 0.42 + SIMD3(0.05, 0.09, 0.16), width: active ? 1.8 : small ? 1.0 : 1.3, scale: scale, to: &scene)
                } else if close {
                    let host = SceneBuilder.orreryCenter(Catalog.body(body.parent!), eph) - camera, arm = p - host
                    let normal = (eph[body.id].position - eph[body.parent!].position).cross(eph[body.id].velocity - eph[body.parent!].velocity).normalizedOrZero, side = normal.cross(arm)
                    polyline((0...72).map { k in let a = Double(k) / 72 * 2 * .pi; return host + arm * cos(a) + side * sin(a) }, alpha: { _ in 0.30 }, color: tint * 0.4, width: 1, scale: scale, to: &scene)
                }
            }
        }
        addBelt(sim.time, camera: camera, to: &scene)
        if options.showBelt, !scene.grains.contains(where: { $0.frame.kind == .belt }) {
            scene.rockSun = SIMD4((-camera).float, 0)
            scene.rocks = beltPositions.enumerated().map { i, p in
                let k = Float(i), axis = simd_normalize(SIMD3(sin(k * 1.3), cos(k * 2.1), sin(k * 0.7 + 1)))
                return RockInstance(position: SIMD4((SceneBuilder.orreryPoint(Vec3(p) * Astro.au) - camera).float, 0.022 + 0.075 * belt.sizes[i]), spin: SIMD4(axis, k * 0.37 + Float(clock) * (0.1 + 0.3 * belt.sizes[i])))
            }
        }
        if options.showSwarm {
            for (k, a) in SurveyBeacons.ringRadii.enumerated() {
                let normal = Vec3(sin(Double(k) * 0.9) * sin((Double(k) * 1.6 - 3.2).radians), -cos(Double(k) * 0.9) * sin((Double(k) * 1.6 - 3.2).radians), cos((Double(k) * 1.6 - 3.2).radians))
                let x = normal.anyPerpendicular, y = normal.cross(x), r = SceneBuilder.orreryPoint([a * Astro.au, 0, 0]).x
                polyline((0...120).map { i in let t = Double(i) / 120 * 2 * .pi; return (x * cos(t) + y * sin(t)) * r - camera }, alpha: { _ in 0.42 }, color: [0.80, 0.52, 0.16], width: 1.1, scale: scale, to: &scene)
            }
            for p in swarmPositions { scene.sprites.append(SpriteInstance(position: SIMD4((SceneBuilder.orreryPoint(Vec3(p) * Astro.au) - camera).float, 5.5 * scale), color: SIMD4(SIMD3(1.3, 0.86, 0.32), 1))) }
            let edge = SceneBuilder.orreryPoint([0, -0.25 * Astro.au, 0]) - camera
            if options.showMarkers, rig.distance < 90, let s = pose.project(edge, aspect: aspect) { scene.labels.append(SceneLabel(id: "swarm", text: "Dyson survey beacons", point: s, offset: 0.012, style: .swarm, body: nil)) }
        }
        if options.showMarkers, voyage == nil { addOrreryLagrange(eph, isClose: rig.distance < 60 && (focus == .earth || focus == .moon), camera: camera, aspect: aspect, scale: scale, to: &scene) }
        // Ship marker: next to its reference body, on the side it really is.
        let host = Catalog.body(sim.ship.reference)
        let shipPoint = (host.id == .sol ? SceneBuilder.orreryPoint(sim.shipState.position) : SceneBuilder.orreryCenter(host, eph) + sim.ship.local.position.normalizedOrZero * SceneBuilder.orreryRadius(host) * 1.45) - camera
        if options.showNavigation { scene.sprites.append(SpriteInstance(position: SIMD4(shipPoint.float, 11 * scale), color: SIMD4(0.55, 1.3, 1.9, 1))) }
        let anchor = host.id == .sol ? shipPoint : SceneBuilder.orreryCenter(host, eph) - camera, room = host.id == .sol ? 0.012 : 0.034 + apparent(SceneBuilder.orreryRadius(host), anchor.length, pose)
        if options.showMarkers, options.showNavigation, let s = pose.project(anchor, aspect: aspect) { scene.labels.append(SceneLabel(id: "ship", text: "ISV Meridian", point: s, offset: room, style: .ship, body: nil)) }

        if options.showMarkers { addOrreryContacts(sim, focus: focus, camera: camera, aspect: aspect, scale: scale, to: &scene) }
        if let plan, options.showTrajectory { addPlan(plan, eph: eph, camera: camera, aspect: aspect, scale: scale, to: &scene) }
        if options.showTrajectory { addNearby(nearby, camera: camera, scale: scale, to: &scene) }
        if options.showTrajectory, let v = voyage ?? sim.voyage?.plan { addVoyagePlan(v, flown: voyage == nil ? sim.voyage?.leg : nil, eph: eph, camera: camera, aspect: aspect, scale: scale, to: &scene) }
        if options.showMarkers, let fleet = sim.fleet {
            for q in fleet.probes where q.isActive {
                let home = Catalog.body(q.free.reference), at = home.id == .sol ? SceneBuilder.orreryPoint(q.free.local.position) : SceneBuilder.orreryCenter(home, eph) + q.free.local.position.normalizedOrZero * SceneBuilder.orreryRadius(home) * 1.7, chosen = fleet.selected == q.id
                scene.sprites.append(SpriteInstance(position: SIMD4((at - camera).float, (chosen ? 11 : 8) * scale), color: SIMD4(SceneBuilder.probeColor * (chosen ? 1.35 : 0.8), 1)))
                if chosen || home.id == .sol, let s = pose.project(at - camera, aspect: aspect) { scene.labels.append(SceneLabel(id: "probe-\(q.id)", text: q.name, point: s, offset: 0.012, style: .probe, body: nil)) }
            }
        }
        if let t = sim.transfer, options.showTrajectory {
            let a = sim.shipState.position, b = t.goal().position
            polyline((0...100).map { SceneBuilder.orreryPoint(a + (b - a) * Double($0) / 100) - camera }, alpha: { _ in 0.95 }, color: [0.35, 1.0, 1.0], width: 2.2, dash: 26, scale: scale, to: &scene)
        }
        // On a long tour only the worlds on the way keep their names.
        if let v = voyage, v.bodies.count > 3 { scene.labels.removeAll { l in l.body.map { !v.bodies.contains($0) } ?? false } }
        addSkyOverlays(to: &scene, aspect: aspect, scale: scale)
        sort(&scene)
        return scene
    }

    private func addPlan(_ plan: TransferPlan, eph: EphemerisSnapshot, camera: Vec3, aspect: Double, scale: Float, to scene: inout RenderScene) {
        guard plan.path.count > 1 else { return }
        let map: (Vec3) -> Vec3
        if plan.frame == .sol { map = { SceneBuilder.orreryPoint($0) - camera } } else {
            // Trips inside one planet's family are drawn around the planet, scaled to its farthest end.
            let host = Catalog.body(plan.frame), base = SceneBuilder.orreryCenter(host, eph) - camera, r = SceneBuilder.orreryRadius(host)
            let far = plan.path.map(\.length).max() ?? 1, moon = [plan.origin, plan.destination].first { $0 != plan.frame }!
            let reach = (SceneBuilder.orreryCenter(Catalog.body(moon), eph) - SceneBuilder.orreryCenter(host, eph)).length
            map = { base + $0.normalizedOrZero * (r * 1.15 + (reach - r * 1.15) * $0.length / far) }
        }
        let points = plan.path.map(map)
        polyline(points, alpha: { _ in 0.98 }, color: [0.35, 1.05, 1.1], width: 2.4, dash: 34, scale: scale, to: &scene)
        for (p, color, name) in [(points[0], SIMD4<Float>(0.5, 1.5, 1.6, 1), "Depart \(Catalog.body(plan.origin).name)"), (points.last!, SIMD4<Float>(1.6, 1.0, 0.35, 1), "Arrive \(Catalog.body(plan.destination).name)")] {
            scene.sprites.append(SpriteInstance(position: SIMD4(p.float, 12 * scale), color: color))
            if let s = scene.pose.project(p, aspect: aspect) { scene.labels.append(SceneLabel(id: name, text: name, point: s, offset: name.hasPrefix("Depart") ? -0.045 : 0.012, style: .node, body: nil)) }
        }
        if let f = plan.flipIndex, points.indices.contains(f) {
            scene.sprites.append(SpriteInstance(position: SIMD4(points[f].float, 12 * scale), color: SIMD4(1.7, 1.2, 0.5, 1)))
            if let s = scene.pose.project(points[f], aspect: aspect) { scene.labels.append(SceneLabel(id: "flip", text: "Flip", point: s, offset: 0.016, style: .node, body: nil)) }
        }
    }

    // MARK: Comets and Lagrange points

    /// A comet's halo and tails. In the orrery, where distances are squeezed, the longest tail gets a readable length and keeps its true direction.
    private func addComet(_ id: BodyID, center: Vec3, scale: Double?, _ sky: EphemerisSnapshot, clock: Double?, to scene: inout RenderScene, size: SIMD2<Float>) {
        let tails = CometTails(id, in: sky)
        guard tails.isActive else { return }
        let k = scale ?? 5.5 * min(1, tails.activity.squareRoot()) / max(tails.ion.length, tails.dustPosition(1).length)
        scene.comets += SkyEffects.comet(id, head: center, tails: tails, scale: k)
        let pixels = tails.coma * k / max(center.length, 1e-9) / tan(scene.pose.fieldOfView.radians / 2) * Double(size.y) / 2
        if let clock, pixels > 12 { addDust(id, head: center, tails: tails, scale: k, clock: clock, to: &scene) }
        if pixels < 40 { scene.sprites.append(SpriteInstance(position: SIMD4(center.float, Float(9 + pixels) * max(1, size.y / 900)), color: SIMD4(SIMD3(0.62, 1.0, 0.86) * Float(min(1.4, 0.35 + tails.activity.squareRoot())), 0))) }
    }

    /// Whether another body stands in front of a point, so a name never floats on a planet that hides its owner.
    func isCovered(_ p: Vec3, _ sky: EphemerisSnapshot, camera: Vec3, except id: BodyID?) -> Bool { Observation.blocker(of: p + camera, from: camera, in: sky, except: id) != nil }

    /// Lagrange points near the ship, and the one the crew has picked.
    private func addLagrange(_ sim: Simulation, camera: Vec3, aspect: Double, scale: Float, to scene: inout RenderScene) {
        let ship = sim.shipState.position, isNearEarth = (ship - sim.ephemeris[.earth].position).length < 0.02 * Astro.au
        for id in LagrangeID.allCases {
            let at = LagrangePoints.state(of: id, in: sim.ephemeris).position, chosen = id == chosenPoint, range = (at - ship).length
            // From far away the Moon's points only crowd the Earth.
            if id.isLunar, !chosen, range > 1_200_000 { continue }
            // A preset without the ship's stations keeps the sky clear of other names too.
            guard chosen || scene.options.overlays.points || scene.options.showStations && (isNearEarth && (id.isLunar || id.number < 3) || range < 0.02 * Astro.au) else { continue }
            let p = at - camera
            scene.sprites.append(SpriteInstance(position: SIMD4(p.float, (chosen ? 11 : 6) * scale), color: SIMD4(SIMD3(0.66, 0.60, 1.25) * (chosen ? 1.3 : 0.7), 1)))
            guard let s = scene.pose.project(p, aspect: aspect), !isCovered(p, sim.ephemeris, camera: camera, except: nil) else { continue }
            var label = SceneLabel(id: id.rawValue, text: scene.options.overlays.points ? "\(id.isLunar ? "Moon " : "")\(id.shortName) · \(id.isStable ? "stable" : "unstable") · \(Readout.distance(range))" : chosen ? "\(id.name) · \(Readout.distance(range))" : id.name, point: s, offset: 0.012, style: .lagrange, body: nil)
            label.lagrange = id
            scene.labels.append(label)
        }
    }

    /// L1 and L2 are too close to the Earth to stand apart at this scale, so they sit just outside it on their true sides.
    private func addOrreryLagrange(_ eph: EphemerisSnapshot, isClose: Bool, camera: Vec3, aspect: Double, scale: Float, to scene: inout RenderScene) {
        let earth = Catalog.body(.earth), home = SceneBuilder.orreryCenter(earth, eph), r = SceneBuilder.orreryRadius(earth), toSun = -home.normalizedOrZero
        let moon = SceneBuilder.orreryCenter(Catalog.body(.moon), eph) - home, axis = (eph[.moon].position - eph[.earth].position).cross(eph[.moon].velocity - eph[.earth].velocity).normalizedOrZero
        for id in LagrangeID.allCases {
            let chosen = id == chosenPoint, p: Vec3
            switch id {
            case .earthSunL1: p = home + toSun * r * 2.6
            case .earthSunL2: p = home - toSun * r * 2.6
            case .earthMoonL4: p = home + moon * 0.5 + axis.cross(moon) * 0.866
            case .earthMoonL5: p = home + moon * 0.5 - axis.cross(moon) * 0.866
            default: p = SceneBuilder.orreryPoint(LagrangePoints.state(of: id, in: eph).position)
            }
            guard chosen || !id.isLunar || isClose else { continue }
            let q = p - camera
            scene.sprites.append(SpriteInstance(position: SIMD4(q.float, (chosen || scene.options.overlays.points ? 13 : 7) * scale), color: SIMD4(SIMD3(0.72, 0.64, 1.35) * (chosen || scene.options.overlays.points ? 1.5 : 1), 1)))
            guard let s = scene.pose.project(q, aspect: aspect) else { continue }
            var label = SceneLabel(id: id.rawValue, text: (id.isLunar ? "Moon \(id.shortName)" : id.shortName) + (scene.options.overlays.points ? id.isStable ? " · stable" : " · unstable" : ""), point: s, offset: 0.010, style: .lagrange, body: nil)
            label.lagrange = id
            scene.labels.append(label)
        }
    }

    // MARK: Telescope

    /// How wide a body looks for the telescope's automatic power, in arcseconds: with its rings, or with its halo when it is an active comet.
    public static func telescopeWidth(_ id: BodyID, from ship: Vec3, in sky: EphemerisSnapshot) -> Double {
        let body = Catalog.body(id), tails = body.kind == .comet ? CometTails(id, in: sky) : nil
        let reach = tails.map { $0.isActive ? $0.coma * 2.4 : body.radius } ?? body.radius * (body.ring.map { $0.opacity > 0.5 ? $0.outer : 1.3 } ?? 1)
        return Observation.angularDiameter(radius: reach, range: (sky[id].position - ship).length)
    }

    /// The target through the ship's telescope. A far target is drawn from much closer with a field that is wider by the same factor.
    /// The picture is the same, and single-precision numbers stay steady at any power.
    public func telescope(_ sim: Simulation, target id: BodyID, power: Telescope, size: SIMD2<Float>, options: RenderOptions, clock: Double) -> RenderScene {
        let eph = sim.ephemeris, ship = sim.shipState.position, body = Catalog.body(id), to = eph[id].position - ship, range = max(to.length, body.radius * 1.001), dir = to.normalizedOrZero
        let half = tan(power.field / 2), stand = min(range, max(body.radius * 400, range * half / 0.02)), field = 2 * atan(half * range / stand)
        let pose = CameraPose(position: .zero, forward: dir, up: [0, 0, 1], fieldOfView: field.degrees, near: max(1e-4, (stand - body.radius) * 1e-3)), aspect = Double(size.x / size.y)
        var scene = begin(pose, size: size, options: options, clock: clock)
        scene.sprites = []
        scene.showsSky = false
        let center = dir * stand, family = Catalog.family(of: id), host = family[0].id
        for other in family {
            let rel = eph[other.id].position - eph[id].position, p = center + rel
            guard p.dot(dir) > pose.near else { continue }
            add(other, center: p, radius: other.radius, sun: -eph[other.id].position, time: sim.time, clock: clock, to: &scene, size: size, brightness: 0.85, sky: eph)
            guard other.kind == .moon, options.showOrbits else { continue }
            let origin = center + eph[host].position - eph[id].position, tint = BodyAppearance.of(other.id).tint
            polyline(path(other, eph, isOrrery: false).map { origin + $0 }, alpha: { _ in 0.30 }, color: tint * 0.45, width: 0.9, scale: scale(size), to: &scene)
            if other.id != id, let s = pose.project(p, aspect: aspect) { scene.labels.append(SceneLabel(id: other.id.rawValue, text: other.name, point: s, offset: 0.03, style: .moon, body: other.id)) }
        }
        if body.kind == .comet { addComet(id, center: center, scale: 1, eph, clock: nil, to: &scene, size: size) }
        sort(&scene)
        return scene
    }
    private func scale(_ size: SIMD2<Float>) -> Float { max(1, size.y / 900) }

    /// A body as it really is at a moment, with its neighbours, shadows and tails. The viewer stands at an angle from the Sun as seen from the body.
    /// `level` holds the camera upright over the ground below it, not along the axis of the body.
    public func closeUp(_ id: BodyID, at time: SimulationTime, phase: Double, tilt: Double = 0, fill: Double = 0.6, distance: Double? = nil, aim: Vec3 = .zero, size: SIMD2<Float>, options: RenderOptions, clock: Double, fieldOfView: Double = 24, level: Bool = false) -> RenderScene {
        let eph = EphemerisSnapshot(time: time), body = Catalog.body(id), here = eph[id].position, sun = (-here).normalizedOrZero, pole = body.orientation(at: time).act([0, 0, 1])
        let side = pole.cross(sun).normalizedOrZero, high = sun.cross(side), a = phase.radians, b = tilt.radians
        let out = (sun * cos(a) + side * sin(a)) * cos(b) + high * sin(b), reach = body.ring.map { $0.opacity > 0.5 ? $0.outer : 1.3 } ?? 1
        let far = distance ?? body.radius * reach / sin(fieldOfView.radians / 2 * fill), pose = CameraPose(position: out * far, forward: aim - out * far, up: level ? out : pole, fieldOfView: fieldOfView, near: far * 1e-4)
        var scene = begin(pose, size: size, options: options, clock: clock)
        for other in Catalog.family(of: id) + (id == .sol ? [] : [Catalog.body(.sol)]) {
            add(other, center: eph[other.id].position - here - pose.position, radius: other.radius, sun: -eph[other.id].position, time: time, clock: clock, to: &scene, size: size, brightness: 1, sky: eph)
        }
        if body.kind == .comet { addComet(id, center: -pose.position, scale: 1, eph, clock: nil, to: &scene, size: size) }
        addGlare(to: &scene, aspect: Double(size.x / size.y))
        sort(&scene)
        return scene
    }

    // MARK: Portraits

    /// One body on its own, for the atlas and the Earth close-up.
    public func portrait(_ id: BodyID, size: SIMD2<Float>, options: RenderOptions, clock: Double, longitude: Double, latitude: Double = 12, sun: Vec3, fill: Double = 0.62, shift: SIMD2<Double> = .zero, fieldOfView: Double = 24, sky: Bool = false) -> RenderScene {
        let body = Catalog.body(id), fov = fieldOfView, reach = body.ring.map { $0.opacity > 0.5 ? $0.outer : 1.3 } ?? 1
        let distance = body.radius * reach / sin(fov.radians / 2 * fill)
        let time = SimulationTime.campaignStart, q = body.orientation(at: time)
        let lon = longitude.radians, lat = latitude.radians, out = q.act([cos(lat) * cos(lon), cos(lat) * sin(lon), sin(lat)]), up = q.act([0, 0, 1])
        var pose = CameraPose(position: out * distance, forward: -out, up: up, fieldOfView: fov, near: body.radius * 1e-3)
        let aim = tan(fov.radians / 2)
        pose = CameraPose(position: pose.position, forward: pose.forward - pose.right * shift.x * aim - pose.up * shift.y * aim, up: up, fieldOfView: fov, near: pose.near)
        var scene = begin(pose, size: size, options: options, clock: clock)
        if !sky { scene.sprites = []; scene.showsSky = false }
        // The Sun direction is given in camera axes: right, up, towards the viewer.
        let light = pose.right * sun.x + pose.up * sun.y - pose.forward * sun.z
        add(body, center: -pose.position, radius: body.radius, sun: light, time: time, clock: clock, to: &scene, size: size, brightness: 0.8)
        return scene
    }

    /// The ship alone, for the engineering page.
    public func shipPortrait(size: SIMD2<Float>, options: RenderOptions, clock: Double, yaw: Double, pitch: Double, distance: Double, throttle: Double, heat: Double, systems: FlightSystems? = nil) -> RenderScene {
        let out = Vec3(cos(pitch) * cos(yaw), cos(pitch) * sin(yaw), sin(pitch))
        let pose = CameraPose(position: out * distance / 1000 + [-0.006, 0, 0.0015], forward: -out, up: [0, 0, 1], fieldOfView: 30, near: 0.002)
        var scene = begin(pose, size: size, options: options, clock: clock)
        scene.sprites = []
        scene.showsSky = false
        scene.showsShip = true
        let sun = (pose.right * -0.45 + pose.up * 0.75 + out * 0.55).normalizedOrZero
        scene.frame.sun = SIMD4(sun.float, Float(clock))
        scene.frame.shipMatrix = simd_float4x4(diagonal: SIMD4(0.001, 0.001, 0.001, 1))
        scene.frame.shipMatrix.columns.3 = SIMD4((-pose.position).float, 1)
        scene.frame.shadowMatrix = SceneBuilder.shadowMatrix(sun: sun.float)
        scene.frame.shipState = SIMD4(Float(throttle), Float(heat), 0.001, Float(options.bloom))
        if let systems { SceneBuilder.showPanels(systems, in: &scene) }
        // Earthlight from below, as in a low orbit.
        PlanetGlow(.earth, from: .zero, center: [0, 0, -10_800], radius: 6371, sun: sun).apply(to: &scene.frame)
        SceneBuilder.torch(Float(throttle), air: 0, origin: (-pose.position).float, axes: ([1, 0, 0], [0, 1, 0], [0, 0, 1]), to: &scene)
        return scene
    }
}
