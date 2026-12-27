import AppKit
import Combine
import Foundation
import HelioraAudio
import HelioraCore
import HelioraInput
import HelioraMetal
import HelioraMLX
import QuartzCore
import simd

public enum AppTab: String, CaseIterable, Identifiable {
    case flight, orrery, planner, atlas, engineering, settings
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .flight: "Flight Deck"
        case .orrery: "Solar Orrery"
        case .planner: "Maneuver Planner"
        case .atlas: "Solar Atlas"
        case .engineering: "Ship Engineering"
        case .settings: "Settings"
        }
    }
}

/// One tracked contact as the crew sees it.
public struct ContactLine: Identifiable {
    public var id: UUID
    var name: String, detail: String
    var range: Double, closing: Double
    /// Degrees from the nose: positive to port and up.
    var azimuth: Double, elevation: Double
    var uncertainty: Double, confidence: Double, delay: Double
    var status: TrackStatus, source: SensorSource, side: Allegiance?, isDisabled: Bool

    init(_ t: SensorTrack, simulation s: Simulation) {
        id = t.id; name = t.name ?? "Unknown contact"; detail = t.isDisabled ? "Disabled" : t.kind?.title ?? "Not identified"
        let d = t.state.position - s.shipState.position, v = t.state.velocity - s.shipState.velocity, local = s.ship.attitude.inverse.act(d.normalizedOrZero)
        range = d.length; closing = -d.normalizedOrZero.dot(v)
        azimuth = atan2(local.y, local.x).degrees; elevation = asin(local.z.clamped(-1, 1)).degrees
        uncertainty = t.uncertainty; confidence = t.confidence; delay = t.lightDelay; status = t.status; source = t.source; side = t.classification; isDisabled = t.isDisabled
    }
    var bearing: String { String(format: "%.0f° %@ · %.0f° %@", abs(azimuth), azimuth >= 0 ? "port" : "stbd", abs(elevation), elevation >= 0 ? "up" : "down") }
}

/// Values shown on the HUD, sampled ten times a second so the interface stays light.
public struct Telemetry {
    var time = "", reference = BodyID.earth, target = BodyID.moon
    var altitude = 0.0, speed = 0.0, acceleration = 0.0
    var orbit = OrbitalElements(semiMajorAxis: 7000, eccentricity: 0, inclination: 0, ascendingNode: 0, argumentOfPeriapsis: 0, trueAnomaly: 0, mu: 398_600)
    var deltaV = 0.0, propellant = 0.0, throttle = 0.0, radiatorLoad = 0.0, radiatorTemperature = 0.0
    var targetRange = 0.0, targetClosing = 0.0
    var warp = 1.0, requestedWarp = 1.0
    var hold = AttitudeHold.stabilize
    var paused = false
    var surface = SurfaceState(), readings = SurfaceReadings()
    var attitude = simd_quatd.identity, radialUp = Vec3(0, 0, 1), prograde = Vec3(1, 0, 0), normal = Vec3(0, 0, 1), targetDirection = Vec3(1, 0, 0)
    var node: (time: Double, deltaV: Double, burn: Double, armed: Bool)?
    var transfer: (target: BodyID, phase: AutopilotPhase, remaining: Double, progress: Double)?
    // Heat, damage and sensors.
    var rules = FlightRules.freeFlight
    var thermal = ThermalPlant(), damage = ShipDamage()
    var throttleLimit = 1.0, thrustFactor = 1.0, heatCapacity = 0.0, signature = 0.0, exposure = 0.0
    var radarOn = false, lidarOn = false
    /// Nearest first.
    var contacts: [ContactLine] = []
    var selected: UUID?
    var advice: TacticalRecommendation?
    /// Why each mount cannot fire, by mount. Missing means that it can.
    var mountProblems: [String: String] = [:]
    // Everything in the sky as seen from the ship.
    var bodies: [BodyID: Observation] = [:], points: [LagrangeID: Observation] = [:]
    var sunlight = SunlightView.clear, shadedBy: BodyID?
    var shadow: ShadowReport?
    /// The body between the ship and its target.
    var blocker: BodyID?
    func sees(_ o: SkyObject) -> Observation {
        switch o {
        case .body(let id): bodies[id] ?? Observation(of: .zero, from: .zero)
        case .point(let id): points[id] ?? Observation(of: .zero, from: .zero)
        case .deep(let id): Observation(of: (DeepSkyObject.find(id)?.direction ?? .zero) * Astro.lightYear * (DeepSkyObject.find(id)?.lightYears ?? 1), from: .zero)
        }
    }
    var chosen: ContactLine? { contacts.first { $0.id == selected } }

    init() {}
    init(_ s: Simulation) {
        time = s.time.label
        reference = s.ship.reference; target = s.target
        altitude = s.altitude; speed = s.ship.local.velocity.length; acceleration = s.properAcceleration / Astro.standardGravity
        orbit = s.orbit
        deltaV = s.deltaVRemaining; propellant = s.ship.propellant / s.specification.propellantCapacity; throttle = s.ship.throttle
        radiatorLoad = s.radiatorLoad; radiatorTemperature = s.ship.radiatorTemperature
        let rel = s.ephemeris[s.target] - s.shipState
        targetRange = rel.position.length; targetClosing = -rel.position.normalizedOrZero.dot(rel.velocity)
        warp = s.effectiveWarp; requestedWarp = s.requestedWarp; hold = s.hold; paused = s.isPaused; surface = s.surface; readings = s.readings
        attitude = s.ship.attitude
        let f = ManeuverNode.frame(s.ship.local)
        radialUp = s.ship.local.position.normalizedOrZero; prograde = f.prograde; normal = f.normal; targetDirection = rel.position.normalizedOrZero
        let ship = s.shipState.position, sky = s.ephemeris
        for id in BodyID.allCases { bodies[id] = Observation(of: id, from: ship, in: sky) }
        for id in LagrangeID.allCases { points[id] = Observation(of: LagrangePoints.state(of: id, in: sky).position, from: ship) }
        (sunlight, shadedBy) = Eclipse.sunlight(at: ship, in: sky)
        blocker = Observation.blocker(of: sky[s.target].position, from: s.shipState.position, in: sky, except: s.target)
        shadow = ShadowReport(on: s.target == s.ship.reference ? [s.target] : [s.ship.reference, s.target], in: sky)
        rules = s.systems.rules
        if rules.hasSystems { fillSystems(s) }
        if let n = s.node { node = (n.time - s.time, n.deltaV, s.specification.burnTime(forDeltaV: n.deltaV, from: s.ship.propellant), s.executeNodeArmed) }
        if let t = s.transfer { transfer = (t.target, t.phase, max(0, t.arrival - s.time), ((s.time - t.departure) / max(1, t.arrival - t.departure)).clamped(0, 1)) }
    }

    private mutating func fillSystems(_ s: Simulation) {
        thermal = s.systems.thermal; damage = s.systems.damage
        throttleLimit = s.throttleLimit; thrustFactor = s.performance.maxThrust / s.specification.maxThrust
        heatCapacity = thermal.capacity(ship: s.performance, damage: damage)
        signature = s.infraredSignature; exposure = s.systems.sensors.exposure(signature: signature)
        radarOn = s.systems.sensors.radarOn; lidarOn = s.systems.sensors.lidarOn
        contacts = s.systems.tracks.map { ContactLine($0, simulation: s) }.sorted { $0.range < $1.range }
        selected = s.systems.selected
        advice = BaselineAdvisor().recommend(TacticalSituation(s)).first
        for m in WeaponMount.stagedMounts { mountProblems[m.id] = s.fireProblem(m.id) }
    }
}

public final class TelemetryStore: ObservableObject { @Published public var now = Telemetry() }
public final class LabelStore: ObservableObject { @Published public var labels: [SceneLabel] = []; var turn = 0 }

/// Owns the simulation, the renderer, sound and controls, and connects them to the interface. Main thread only.
public final class AppModel: ObservableObject {
    @Published public var tab = AppTab.flight { didSet { if tab != oldValue { input.release(); leaveDeck() } } }
    @Published public var settings: AppSettings { didSet { applySettings(old: oldValue) } }
    @Published public var flightCamera = CameraRig.flight(.chase)
    @Published public var orreryCamera = CameraRig.orrery
    @Published public var focus = BodyID.sol
    @Published public var selected = BodyID.earth { didSet { if selected != oldValue { pickedPoint = nil } } }
    /// Set while a Lagrange point is chosen instead of a body.
    @Published public var pickedPoint: LagrangeID? { didSet { scenes.chosenPoint = pickedPoint } }
    /// Set while the telescope looks at a deep-sky object instead of the target.
    @Published public var pickedDeep: String?
    /// The catalogue lists the deep sky instead of the Solar System.
    @Published public var listsDeepSky = false
    @Published public var atlasMode = AtlasMode.planets
    /// The Flight Deck's left side shows the catalog, or the large navball and full telemetry.
    @Published public var showsCatalog = true
    /// The surface page of the left column, the world it lists and the chosen place.
    @Published public var showsSurface = false
    /// The science page of the left column.
    @Published public var showsScience = false
    /// The crew's flight, the showcase or a preset.
    @Published public internal(set) var deck = DeckScene.flight
    @Published var presetScience = ScienceOverlays()
    @Published var presetSky = SkyOverlays()
    /// Black in front of the 3D view during a change of scene, 0 to 1.
    @Published var curtain = 0.0
    @Published var surfaceWorld: BodyID?
    @Published var pickedPlace: String?
    /// Magnification set by hand. Nil fits the target.
    @Published public var telescopePower: Double?
    @Published public private(set) var events: [SkyEvent] = []
    @Published public var pickedEvent: SkyEvent?
    private var eventsFrom: SimulationTime?, isLooking = false
    @Published public var notice: String?
    @Published public var controllerName: String?
    @Published public var soundStatus = "Off"
    @Published public var computeName = ""
    @Published var planner = PlannerState()
    @Published public private(set) var problem: String?
    // Voyages, burns by hand, docking and probes.
    @Published public internal(set) var plannerMode = PlannerMode.transfer
    @Published var desk = VoyageDesk()
    @Published public var mapCamera = CameraRig.flight(.map)
    @Published public var trackTurns = 3.0
    @Published public var showsDocking = false
    @Published public var showsProbes = false
    @Published public var probeAim = ProbeAim.prograde
    @Published public var probeSpeed = 1.0
    /// The arrival report that the crew has put away.
    @Published var closedReport: SimulationTime?
    /// Arrows of the burn as they stand on the screen, and the one that is held.
    public internal(set) var screenHandles: [ScreenHandle] = []
    var heldHandle: NodeHandle?, mapPose: CameraPose?, mapAspect = 1.6

    public let telemetry = TelemetryStore(), flightLabels = LabelStore(), orreryLabels = LabelStore(), telescopeLabels = LabelStore(), mapLabels = LabelStore()
    let explore = ExploreStore()
    /// Readings of the graphics chip, and the live search for launch windows.
    public let machine = MachineStore()
    public let sweep: SweepDesk
    public let simulation: Simulation
    /// The ship and clock of tours and presets. The crew's own flight waits untouched.
    public let stage = Simulation()
    var run = StageState()
    var awake: NSObjectProtocol?
    public private(set) var renderer: Renderer?
    let scenes: SceneBuilder
    let sound = Soundscape()
    let portraits = PortraitCache()
    let input = InputHub()
    /// Set while pictures are taken without a window: views then draw still renders.
    public let isStill: Bool
    /// Fixed animation time and an optional camera for still pictures.
    public var stillClock = 40.0
    public var stillPose: CameraPose?
    /// Lets measurements run days ahead frame by frame, as the live window does.
    public var runsLapseLive = false

    private(set) var clock = 0.0
    private var sampled = 0.0, lastTick = CACurrentMediaTime(), tickedByFrame = true
    private var fallback: Timer?, noticeTask: DispatchWorkItem?
    private var saveURL: URL? { ComputePreference.supportFolder?.appendingPathComponent("flight.json") }

    /// A quiet model runs live without sound and without touching saved files. The self check uses it.
    public let isQuiet: Bool
    /// Frames drawn by the live 3D views since the start.
    public private(set) var framesDrawn = 0

    public init(still: Bool = false, quiet: Bool = false, settings: AppSettings? = nil) {
        isStill = still; isQuiet = quiet
        let settings = settings ?? (still || quiet ? AppSettings() : .load())
        self.settings = settings
        simulation = Simulation()
        // Still pictures and measurements use the CPU solver, unless this run asks for MLX.
        let wanted: ComputePreference = (still || quiet) && ProcessInfo.processInfo.environment["HELIORA_COMPUTE"]?.lowercased() != "gpu" ? .cpu : settings.graphics.compute
        let compute = ComputeBackends.make(wanted)
        scenes = SceneBuilder(compute: compute)
        scenes.particles.engine = ComputeBackends.particles(wanted); scenes.particles.waits = still
        sweep = SweepDesk(ComputeBackends.sweeper(wanted))
        computeName = compute.name
        do { renderer = try Renderer() } catch { problem = "\(error)" }
        sound.settings = settings.audio
        input.settings = settings.controls
        simulation.issue(.perturbations(settings.forces))
        telemetry.now = Telemetry(simulation)
    }

    /// Starts everything that needs a running app.
    /// Opens a saved flight. Saves from earlier versions carry on in Free Flight, with a copy kept beside them.
    func resume(_ save: SavedFlight, data d: Data, at u: URL) {
        simulation.restore(save)
        simulation.issue(.perturbations(settings.forces))
        if save.systems == nil {
            // Written by 1.0.0. A copy stays beside it, and the flight goes on as it was.
            let copy = u.deletingLastPathComponent().appendingPathComponent("flight-1.0.0.json")
            if !FileManager.default.fileExists(atPath: copy.path) { try? d.write(to: copy) }
            show("Your flight continues in Free Flight.")
        } else if save.systems?.rules.hasSystems == true, !settings.hasMovedToFreeFlight {
            // Written by the 2.0.0 test version. A copy stays beside it, and the flight goes on without combat systems.
            let copy = u.deletingLastPathComponent().appendingPathComponent("flight-2.0.0-m1.json")
            if !FileManager.default.fileExists(atPath: copy.path) { try? d.write(to: copy) }
            simulation.issue(.rules(.freeFlight))
            show("Your flight continues in Free Flight.")
        }
    }
    public func start() {
        guard !isStill, fallback == nil else { return }
        if !isQuiet, let u = saveURL, let d = try? Data(contentsOf: u), let save = try? JSONDecoder().decode(SavedFlight.self, from: d) {
            resume(save, data: d, at: u)
        } else { simulation.issue(.newFlight(.freeFlight)) }
        if !settings.hasMovedToFreeFlight { settings.hasMovedToFreeFlight = true }
        input.acceptsKeys = { [weak self] in
            guard let self, [.flight, .orrery, .planner].contains(self.tab) else { return false }
            return !(NSApp.keyWindow?.firstResponder is NSText)
        }
        input.isInScene = { [weak self] in self.map { $0.deck != .flight && $0.tab == .flight } ?? false }
        input.onAction = { [weak self] in self?.perform($0, from: $1) }
        input.onControllerChange = { [weak self] name in self?.controllerName = name; if let name { self?.show("\(name) connected") } }
        input.start()
        controllerName = input.controllerName
        if !isQuiet { sound.start() }
        // The dates behind the tour and the presets take a moment to find, so that is done early.
        DispatchQueue.global(qos: .utility).async { _ = ShowcaseTour.standard; for p in ExplorationPreset.allCases { _ = p.date } }
        soundStatus = sound.status
        // Keeps the flight going on pages without a 3D view.
        fallback = Timer.scheduledTimer(withTimeInterval: 1 / 30, repeats: true) { [weak self] _ in
            guard let self else { return }
            let passed = CACurrentMediaTime() - self.lastTick
            guard passed > (self.tickedByFrame ? 0.12 : 0.01) else { return }
            self.tick(passed)
            self.tickedByFrame = false
        }
        NSApp.appearance = settings.appearance.appearance
    }

    public func shutDown() {
        guard !isStill else { return }
        if !isQuiet { saveFlight(); settings.save() }
        sound.stop()
        input.stop()
    }

    private func saveFlight() {
        guard let u = saveURL, let d = try? JSONEncoder().encode(simulation.saved) else { return }
        try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? d.write(to: u, options: .atomic)
    }

    private func applySettings(old: AppSettings) {
        if settings.forces != old.forces, simulation.perturbations != settings.forces { simulation.issue(.perturbations(settings.forces)) }
        guard !isStill else { return }
        sound.settings = settings.audio
        input.settings = settings.controls
        if settings.appearance != old.appearance { NSApp.appearance = settings.appearance.appearance }
        if settings.graphics.compute != old.graphics.compute {
            scenes.compute = ComputeBackends.make(settings.graphics.compute)
            computeName = scenes.compute.name
            scenes.particles.engine = ComputeBackends.particles(settings.graphics.compute); sweep.solver = ComputeBackends.sweeper(settings.graphics.compute)
        }
        if !isQuiet { settings.save() }
    }

    // MARK: Frame loop

    var options: RenderOptions {
        var o = settings.graphics.options(showOrbits: settings.showOrbits, showTrajectory: settings.showTrajectory, showMarkers: settings.showMarkers)
        o.showSwarm = simulation.systems.rules.hasSystems
        o.overlays = sceneOverlays(); o.sky = sky
        return o
    }

    func tick(_ dt: Double) {
        lastTick = CACurrentMediaTime()
        tickedByFrame = true
        let step = min(dt, 0.1), frame = input.frame()
        clock += step
        if dt > 0 { machine.pace = machine.pace == 0 ? 1 / dt : 1 / (0.95 / machine.pace + 0.05 * dt) }
        // Stick and keys go through the same queue as every other command. Only changes are sent.
        let simulation = active, isWatching = simulation === stage && deck.preset?.stage != .surface
        let demand = simulation.isPaused || isWatching ? FlightInput() : frame.flight
        if demand != simulation.input { simulation.submit(.steer(demand), from: input.source) }
        if frame.throttleRate != 0, !isWatching, simulation.transfer == nil, !simulation.isPaused { simulation.submit(.throttle(simulation.ship.throttle + frame.throttleRate * step), from: input.source) }
        if frame.cameraYaw != 0 || frame.cameraPitch != 0 { if deck == .flight { flightCamera.yaw += frame.cameraYaw * step; flightCamera.pitch = (flightCamera.pitch + frame.cameraPitch * step).clamped(-1.5, 1.5) } else { dragDeck(-frame.cameraYaw * step / 0.006, frame.cameraPitch * step / 0.006) } }
        if simulation === stage { advanceStage(step) } else { simulation.step(realSeconds: step) }
        for event in simulation.drainEvents() {
            if let c = Soundscape.chime(for: event) { sound.play(c) }
            if let e = Soundscape.effect(for: event) { sound.play(e) }
            if let text = message(event) { show(text) }
        }
        updateSound()
        sampled += step
        if sampled >= 0.1 {
            sampled = 0; refresh(); refreshMachine()
            if tab == .orrery || (tab == .atlas && atlasMode == .events) { refreshEvents() }
        }
    }

    private func updateSound() {
        guard sound.isRunning else { return }
        let s = active, pose = s === stage ? stagePose ?? SceneBuilder.flightPose(run.rig, simulation: s) : SceneBuilder.flightPose(flightCamera, simulation: s)
        func local(_ v: Vec3) -> Vec3 { Vec3(v.dot(pose.right), v.dot(pose.up), v.dot(pose.forward)) }
        let nozzle = s.shipState.position - pose.position + s.ship.attitude.act([-0.034, 0, 0])
        let use = min(1, s.rcsActivity.length + s.rotationActivity.length * 0.6)
        let near = Catalog.body(s.ship.reference).radius / max(1, s.ship.local.position.length)
        let air = Soundscape.air(pressure: s.isPaused ? 0 : s.readings.dynamicPressure, heating: s.isPaused ? 0 : s.readings.heating)
        sound.update(SoundLevels(throttle: Float(s.isPaused ? 0 : s.driveThrottle), thrusters: Float(s.isPaused ? 0 : use), proximity: Float(pow(near, 2)), heat: Float(s.radiatorLoad), servo: s.systems.thermal.isMoving && !s.isPaused ? 1 : 0, wind: air.wind, entry: air.entry),
                     engineDirection: local(nozzle.normalizedOrZero), engineDistance: nozzle.length * 1000, thrusterDirection: local(s.ship.forward))
    }

    func flightScene(_ size: SIMD2<Float>, _ dt: Double, points: CGSize? = nil) -> RenderScene? {
        if !isStill { tick(dt); framesDrawn += 1 }
        let scene = deck != .flight ? stageScene(size, points: points) : scenes.flight(simulation, rig: fitted(flightCamera, points), pose: stillPose, size: size, options: options, clock: isStill ? stillClock : clock)
        if deck == .flight, flightCamera.preset == .map { keepHandles(scene, size) }
        publish(scene.labels, to: flightLabels)
        return scene
    }

    func orreryScene(_ size: SIMD2<Float>, _ dt: Double, plan: Bool) -> RenderScene? {
        if !isStill { tick(dt); framesDrawn += 1 }
        let scene = scenes.orrery(simulation, rig: orreryCamera, focus: focus, plan: plan && plannerMode == .transfer ? planner.plan : nil, voyage: plan ? shownVoyage : nil, size: size, options: options, clock: isStill ? stillClock : clock)
        publish(scene.labels, to: orreryLabels)
        return scene
    }

    /// The picture in the telescope card. It never moves the clock; the main view does that.
    func telescopeScene(_ size: SIMD2<Float>) -> RenderScene? {
        var o = options
        o.atmosphereSteps = max(o.atmosphereSteps, 14); o.bloom *= 0.7
        if let d = deepObject {
            let scene = scenes.telescope(deepSky: d, power: telescope(for: d), size: size, options: o, clock: isStill ? stillClock : clock)
            publish(scene.labels, to: telescopeLabels)
            return scene
        }
        let scene = scenes.telescope(simulation, target: simulation.target, power: telescope(for: simulation.target), size: size, options: o, clock: isStill ? stillClock : clock)
        publish(scene.labels, to: telescopeLabels)
        return scene
    }
    func telescope(for id: BodyID) -> Telescope {
        telescopePower.map(Telescope.init) ?? .fitting(arcseconds: SceneBuilder.telescopeWidth(id, from: simulation.shipState.position, in: simulation.ephemeris))
    }
    /// The deep-sky object in the telescope.
    var deepObject: DeepSkyObject? { pickedDeep.flatMap(DeepSkyObject.find) }
    func telescope(for o: DeepSkyObject) -> Telescope { telescopePower.map(Telescope.init) ?? .fitting(arcseconds: o.major * 60, share: 0.72) }
    /// Turns the telescope to a deep-sky object, or back to the target.
    public func turnTelescope(to id: String?) { pick(id.map(SkyObject.deep) ?? .body(simulation.target)) }
    /// The deep-sky object in the telescope, and whether the picture holds it.
    public var deepSkyView: (object: DeepSkyObject, isDrawn: Bool)? { deepObject.map { ($0, telescopeScene([452, 290])?.holds($0) ?? false) } }
    /// The body that hides a deep-sky object from the ship.
    func blocker(of o: DeepSkyObject) -> BodyID? { let s = simulation.shipState.position; return Observation.blocker(of: s + o.direction * 1e13, from: s, in: simulation.ephemeris) }
    func zoomTelescope(_ by: Double) { telescopePower = Telescope(magnification: (deepObject.map { telescope(for: $0) } ?? telescope(for: simulation.target)).magnification * by).magnification }

    func countFrame() { framesDrawn += 1 }
    func publish(_ labels: [SceneLabel], to store: LabelStore) {
        if isStill { return }
        store.turn += 1
        if store.turn % 2 == 0 { store.labels = labels }
    }

    // MARK: Sky

    func isPicked(_ o: SkyObject, target: BodyID) -> Bool {
        switch o { case .body(let id): pickedPoint == nil && pickedDeep == nil && target == id; case .point(let id): pickedPoint == id; case .deep(let id): pickedDeep == id }
    }
    func pick(_ o: SkyObject) {
        switch o {
        case .body(let id): pickedPoint = nil; setTarget(id)
        case .point(let id): pickedPoint = id; pickedDeep = nil; sound.play(.click)
        case .deep(let id): pickedDeep = id; pickedPoint = nil; telescopePower = nil; listsDeepSky = true; sound.play(.click)
        }
    }
    /// Finds the next events again when the clock has passed one or has moved back.
    public func refreshEvents() {
        let now = simulation.time
        if let from = eventsFrom, now >= from, let first = events.first, now < first.time { return }
        if isStill { events = SkyEvents.upcoming(after: now); eventsFrom = now; return }
        guard !isLooking else { return }
        isLooking = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let found = SkyEvents.upcoming(after: now)
            DispatchQueue.main.async {
                guard let self else { return }
                self.isLooking = false; self.events = found; self.eventsFrom = now
                // The time of an event can shift by a fraction of a second when it is found from another date.
                if let p = self.pickedEvent { self.pickedEvent = found.first { $0.kind == p.kind && $0.body == p.body && $0.other == p.other && abs($0.time - p.time) < 3600 } }
            }
        }
    }
    /// Sets the clock to an event and aims at it. The ship stays in its orbit.
    @discardableResult func jump(to e: SkyEvent) -> Bool {
        // A few minutes early, so the shadow is seen moving in.
        guard order(.jump(e.time + (e.isShadow ? -240 : 0))) else { return false }
        pickedEvent = e
        setTarget(e.body == simulation.ship.reference ? e.other ?? e.body : e.body)
        show("\(e.title) · \(simulation.time.label)")
        return true
    }
    /// Jumps, then moves the ship to where the event is easy to see.
    func watch(_ e: SkyEvent) {
        guard jump(to: e) else { return }
        let r = Catalog.body(e.body).radius
        switch e.kind {
        case .lunarEclipse, .solarEclipse, .shadowTransit: order(.place(e.body, altitude: r * 2.4)); order(.target(e.body)); flightCamera = .flight(.planet)
        case .transit: order(.place(.earth, altitude: 30_000)); order(.target(.sol)); flightCamera = .flight(.target)
        // The night side of the Earth has the Sun behind it, so the point beyond it gives a clear view.
        case .opposition: order(.placeAtPoint(.earthSunL2)); order(.target(e.body)); flightCamera = .flight(.target)
        case .perihelion: order(.place(e.body, altitude: 6e6)); order(.target(e.body)); flightCamera = .flight(.target)
        }
        telescopePower = nil
        tab = .flight
    }
    func visit(_ id: LagrangeID) {
        guard order(.placeAtPoint(id)) else { return }
        order(.target(.earth)); pickedPoint = id
        flightCamera = .flight(.target)
        show("At \(id.name), at rest with it")
    }

    // MARK: Commands

    public func show(_ text: String) {
        notice = text
        noticeTask?.cancel()
        let task = DispatchWorkItem { [weak self] in self?.notice = nil }
        noticeTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: task)
    }

    private func message(_ e: SimulationEvent) -> String? {
        func name(_ id: UUID) -> String { simulation.systems.tracks.first { $0.id == id }?.name ?? "Contact" }
        switch e {
        case .enteredSphere(let id): return "Now orbiting \(id.name)"
        case .nodePlanned, .targetChanged: return nil
        case .nodeBurnStarted: return "Burn started"
        case .nodeBurnComplete: return "Burn complete"
        case .transferStarted(let id): return "Torch transfer to \(id.name) started"
        case .transferPhase(let p): return p.title
        case .transferComplete(let id): return "Arrived in orbit around \(id.name)"
        case .transferAborted: return "Transfer cancelled"
        case .warpLimited(let w): return "Warp held to \(Readout.warp(w)) for safety"
        case .propellantDepleted: return "Propellant is empty. Refuel on Ship Engineering."
        case .radiatorOverheat: return "Radiators near their limit. Reduce throttle."
        case .safeOrbitRestored(let id): return "Too low. Returned to a safe orbit around \(id.name)."
        case .radiatorsMoving(let out): return out ? "Radiators extending" : "Radiators folding. Heat stays in the ship."
        case .thermalWarning: return "The ship is running hot"
        case .thermalCritical: return "Heat is critical. The drive is limited."
        case .heatShutdown: return "Heat shutdown. Drive and weapons are off until the ship cools."
        case .heatRestored: return "Temperature is back to normal"
        case .compartmentDamaged(let c, let now): return now == .lost ? "\(c.title) lost" : "\(c.title) damaged: \(now.title.lowercased())"
        case .compartmentSealed(let c, let sealed): return sealed ? "\(c.title) sealed" : "\(c.title) reopened"
        case .compartmentRepaired(let c): return "\(c.title) repaired"
        case .sparesEmpty: return "Spares are used up. Refuel to restock."
        case .trackLocked(let id): return "Locked on \(name(id))"
        case .contactDisabled(let id): return "\(name(id)) disabled"
        case .shotHit(let id): return "Hit on \(name(id))"
        case .shotMissed(let id): return "Missed \(name(id))"
        case .trackLost: return "Contact lost"
        case .trackAcquired, .shotFired, .touchdown: return nil
        case .gearMoving(let down): return down ? "Landing gear coming down" : "Landing gear folding"
        case .gearDamaged: return "Hard landing. The gear is damaged."
        case .landed(let id): return "Landed on \(id.name)"
        case .liftOff(let id): return "Lifting off from \(id.name)"
        case .hardContact: return "Too fast. The lift engines caught the ship."
        case .deckFloor(let id): return "This is as deep as the hull goes in \(id.name)"
        case .enteredAtmosphere(let id): return "Entering the air of \(id.name)"
        case .leftAtmosphere: return "Out of the air"
        case .airframeStress: return "Too fast for this air. Slow down."
        case .assistEngaged(let name): return name
        case .assistEnded: return "Manual flight"
        case .orbitReached(let id): return "In orbit around \(id.name)"
        case .voyageStarted(let id): return "Voyage to \(id.name) started"
        case .voyagePhase(let p): return p.title
        case .voyageComplete(let id): return simulation.docking == nil ? "Arrived in orbit around \(id.name)" : "Holding beside the station. Docking assist has the ship."
        case .voyageAborted: return "Voyage cancelled. You have the ship."
        case .stationContact(let v): return String(format: "Contact with the station at %.1f m/s. Back away and try again.", v)
        case .softCapture(let id): return "Soft capture at \(id.name). Drawing in."
        case .docked(let id): return "Docked at \(id.name)"
        case .undocked(let id): return "Undocked from \(id.name)"
        case .probeReleased(let n): return "Probe \(n) released"
        case .probeArrived(let n, let id): return "Probe \(n) is now near \(id.name)"
        case .probeLost(let n): return "Probe \(n) hit the ground. Its data is safe."
        }
    }

    public func perform(_ action: ControlAction, from source: CommandSource = .player) {
        if performOnDeck(action) { return }
        let simulation = active
        // Free Flight has no contacts, weapons or radiator orders, so those keys rest.
        if !simulation.systems.rules.hasSystems, [.toggleRadiators, .toggleRadar, .nextContact, .faceContact, .fire, .takeAdvice].contains(action) { return }
        switch action {
        case .toggleSAS: setHold(simulation.hold == .free ? .stabilize : simulation.hold == .stabilize ? .free : .stabilize)
        case .nextTarget: cycleTarget(1)
        case .previousTarget: cycleTarget(-1)
        case .warpUp: changeWarp(1)
        case .warpDown: changeWarp(-1)
        case .cutThrottle: setThrottle(0)
        case .fullThrottle: setThrottle(1)
        case .cycleCamera:
            let all = CameraPreset.allCases
            chooseCamera(all[(all.firstIndex(of: flightCamera.preset)! + 1) % all.count])
        case .pause: togglePause()
        case .executeNode: executeNode()
        case .beginTransfer: beginTransfer(simulation.target)
        case .prograde: setHold(.prograde)
        case .retrograde: setHold(.retrograde)
        case .normal: setHold(.normal)
        case .antinormal: setHold(.antinormal)
        case .radialOut: setHold(.radialOut)
        case .radialIn: setHold(.radialIn)
        case .faceTarget: setHold(.target)
        case .toggleRadiators: toggleRadiators()
        case .toggleRadar: order(.radar(!simulation.systems.sensors.radarOn), from: source)
        case .nextContact: cycleContact()
        case .faceContact: setHold(.contact)
        case .fire: fireBest()
        case .takeAdvice: takeAdvice()
        case .toggleGear: if order(.gear(down: !simulation.surface.gearDown)) { sound.play(.click) }
        case .hover:
            var on = false
            if case .hover = simulation.surface.assist { on = true }
            if order(.hover(!on)) { sound.play(.click) }
        case .land: if order(.land(nil)) { sound.play(.click) }
        case .takeOff: if order(.takeOff) { sound.play(.click) }
        case .ascend: if order(.ascend) { sound.play(.click) }
        case .machine: toggleMachine()
        case .showcase, .nextStop, .previousStop, .leaveScene: break
        }
        refresh()
    }

    func refresh() { telemetry.now = Telemetry(active); refreshExploration() }
    /// Another page pauses a tour, and it waits there.
    private func leaveDeck() { if tab != .flight, isTouring { run.director.isPaused = true }; keepAwake() }
    /// Sends one command to the engine and tells the crew when it is refused.
    @discardableResult func order(_ command: ShipCommand, from source: CommandSource = .player) -> Bool {
        let outcome = active.issue(command, from: source)
        if case .refused(let why) = outcome { show(why); sound.play(.refused) }
        refresh()
        return outcome.isApplied
    }
    func setHold(_ h: AttitudeHold) { if order(.hold(h)) { sound.play(.click) } }
    func setThrottle(_ t: Double) { order(.throttle(t)) }
    func togglePause() { order(.pause(!active.isPaused)) }
    func toggleRadiators() { order(.radiators(simulation.systems.thermal.command > 0.5 ? 0 : 1)) }
    func selectContact(_ id: UUID?) { if order(.track(id)) { sound.play(.click) } }
    private func cycleContact() {
        let all = Telemetry(simulation).contacts
        guard !all.isEmpty else { show("No contacts are tracked."); return }
        let i = all.firstIndex { $0.id == simulation.systems.selected } ?? -1
        selectContact(all[(i + 1) % all.count].id)
    }
    /// Fires the first mount that can, or says why the last one cannot.
    private func fireBest() {
        let mounts = WeaponMount.stagedMounts, ready = mounts.filter { simulation.fireProblem($0.id) == nil }
        order(.fire(mount: (ready.first { $0.kind == .laser } ?? ready.first ?? mounts[1]).id))
    }
    func takeAdvice() {
        guard simulation.systems.rules.hasSystems, let advice = BaselineAdvisor().recommend(TacticalSituation(simulation)).first, !advice.action.commands.isEmpty else { show("AURELIA-9 has nothing to suggest."); return }
        for c in advice.action.commands { guard order(c, from: .assistant) else { return } }
        sound.play(.click)
    }
    public func launchDrone() { if order(.launchDrone) { show("Target drone launched") } }
    public var isRecording: Bool { simulation.recording != nil }
    /// Starts a recording, or stops it and writes it beside the saved flight.
    public func toggleRecording() {
        guard let done = simulation.stopRecording() else { simulation.startRecording(); show("Recording this flight"); return }
        guard let folder = ComputePreference.supportFolder?.appendingPathComponent("Recordings"), let data = try? JSONEncoder().encode(done) else { show("The recording could not be saved."); return }
        let file = folder.appendingPathComponent("flight-\(Int(Date().timeIntervalSince1970)).json")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
            show("Recording saved in the Heliora folder in Application Support")
        } catch { show("The recording could not be saved.") }
    }
    func changeWarp(_ by: Int) {
        let steps = Simulation.warpSteps, i = steps.lastIndex { $0 <= active.requestedWarp } ?? 0
        order(.warp(steps[min(max(0, i + by), steps.count - 1)]))
    }
    func setTarget(_ id: BodyID) { order(.target(id)); selected = id; pickedPoint = nil; pickedDeep = nil; telescopePower = nil }
    private func cycleTarget(_ by: Int) {
        let all = BodyID.allCases, i = all.firstIndex(of: simulation.target)!
        setTarget(all[(i + by + all.count) % all.count])
    }
    func executeNode() { order(.executeNode) }
    public func chooseCamera(_ c: CameraPreset) { flightCamera = c == .map ? scenes.mapRig(for: simulation) : .flight(c) }
    func beginTransfer(_ id: BodyID) { order(.transfer(id)) }
    func cancelTransfer() { order(.abortTransfer) }
    public func refuel() { order(.refuel); show(simulation.systems.rules.hasSystems ? "Tanks full, spares restocked" : "Tanks full") }
    public func newFlight(_ rules: FlightRules = .freeFlight) {
        order(.newFlight(rules))
        flightCamera = .flight(.chase)
        show("New flight from Earth orbit · \(rules.title)")
    }
    func setRules(_ rules: FlightRules) { order(.rules(rules)) }
    /// Puts the ship in orbit anywhere, for exploring without the trip.
    /// Hovers over a named place.
    func visit(_ p: Landmark) {
        let high = min(max(p.size * 0.08, 2.5), 12) * (Catalog.body(p.body).radius < 300 ? 0.4 : 1)
        guard order(.placeOver(p.body, SurfacePoint(p), height: high)) else { return }
        flightCamera = .flight(.surface)
        show("Over \(p.name), \(p.body.name)")
        refresh()
    }
    /// Drops the ship onto the orbit of the ice in Saturn's B ring, just above the lumps.
    func visitRings() {
        guard order(.placeInRings(.saturn)) else { return }
        flightCamera = .flight(.chase)
        show("Among the ice of Saturn's rings")
        refresh()
    }
    func land(at p: Landmark) { if order(.land(SurfacePoint(p))) { sound.play(.click); show("Landing at \(p.name)") } }

    func visit(_ id: BodyID) {
        let r = Catalog.body(id).radius
        order(.place(id, altitude: id == .sol ? r * 12 : max(r * 1.4, 30)))
        flightCamera = .flight(.planet)
        show("Placed in orbit around \(id.name)")
        refresh()
    }
}
