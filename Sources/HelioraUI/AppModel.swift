import AppKit
import Combine
import Foundation
import Metal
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
    var surface = SurfaceState(), readings = SurfaceReadings(), entry = EntryReadout(), station: SurfaceStation?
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
        attitude = s.ship.attitude; entry = EntryReadout(s); if readings.isLanded { station = SurfaceStation(reference, at: readings.point.direction, time: s.time, sky: s.ephemeris) }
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
    public lazy var hardwareProfile: HardwareProfile = {
        let caps = renderer.map { DisplayPacing.detectCapabilities(device: $0.device) } ?? (MTLCreateSystemDefaultDevice().map { DisplayPacing.detectCapabilities(device: $0) } ?? GPUCapabilities())
        return HardwareProfile.detect(capabilities: caps)
    }()
    @Published public var tab = AppTab.flight { didSet { if tab != oldValue { input.release(); leaveDeck() } } }
    @Published public var settings: AppSettings { didSet { applySettings(old: oldValue) } }
    @Published public var flightCamera = CameraRig.flight(.chase) { didSet { if flightCamera.preset != oldValue.preset, flightCamera.preset != .surface { excursion = nil } } }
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
    /// A walk or a drive outside, the place it began at and the width of the view.
    @Published public internal(set) var outsidePlace: String?
    /// Active one-click Showcase / Grand Tour preset (nil when in free flight).
    @Published public var activeShowcasePreset: ShowcasePreset?
    @Published public var spectralReading: SpectralReading?
    @Published public var liveAerobrakeResult: AerobrakeResult?
    @Published public var showsSpectralDrawer: Bool = false
    @Published public var showsStationBuilder: Bool = false
    @Published public var showsEVAPanel: Bool = false
    @Published public var showsRendezvousPanel: Bool = false
    @Published public var rendezvousSolution: RendezvousSolution?
    @Published public var showsSurfaceOutpostPanel: Bool = false
    @Published public var terrainPathSolution: TerrainPathSolution?
    @Published public var adaptiveObjectives: [SurfaceMissionObjective] = []
    @Published public var showsAutopilotTourHUD: Bool = false
    @Published public var showsCinemaPanel: Bool = false
    @Published public var showsTelemetryLab: Bool = false
    /// 1.13.0 Phase A HUD panel flags.
    @Published public var showsOrbitToSurfacePanel: Bool = false
    @Published public var showsTritonOuterPanel: Bool = false
    @Published public var showsInterstellarCometPanel: Bool = false
    @Published public var showsContractPanel: Bool = false
    @Published public var showsFlightReplayBar: Bool = false
    /// 1.13.0 Phase B Multi-Mac LAN Co-Op & Demo Director UI flags.
    @Published public var showsCoopPanel: Bool = false
    @Published public var showsDemoDirectorPanel: Bool = false
    /// 1.14.0 Jovian System realism & M1 performance telemetry state.
    @Published public var showsJovianEventsPanel: Bool = false
    @Published public var activeJovianViewMode: JovianViewMode? = nil
    @Published public var jovianShowcaseTime: SimulationTime = SimulationTime.campaignStart
    @Published public var upcomingJovianEvents: [JovianSystem.JovianEvent] = []
    public var benchmarkOverride: (avgMs: Double, p95Ms: Double, fps: Double, ramMB: Double)? = nil
    public let lanCoopTransport = LANCoopTransport()
    /// 1.15.0 Cross-Network Co-Op & Shared Exploration state (Grok API stays OFF).
    @Published public var showsCrossNetLobbyPanel: Bool = false
    @Published public var showsPeerPairingPanel: Bool = false
    @Published public var showsCoopChallengesPanel: Bool = false
    @Published public var showsGuidedTourPanel: Bool = false
    @Published public var showsExpeditionsPanel: Bool = false
    @Published public var expeditionSession = ExpeditionSession()
    @Published public var photoMode = PhotoModeState()
    private var pausedBeforePhotoMode = false
    @Published public var crossNetSettings = CrossNetworkCoopSettings()
    @Published public var crossNetLinkHealth: CoopLinkHealth = .soloOffline
    @Published public var crossNetActivePath: CoopTransportPath = .local
    @Published public var crossNetPeerAddressInput: String = ""
    @Published public var crossNetRTTMs: Double = 0
    @Published public var crossNetJitterMs: Double = 0
    @Published public var pairingCodeDisplay: String = "000000"
    /// The one-time pairing code typed from the other Mac. Never defaulted to a code.
    @Published public var pairingCodeInput: String = ""
    @Published public var crossNetHosting: Bool = false
    @Published public var pairingStepIndex: Int = 2
    @Published public var pairingPermissionChoice: String = "Crew & Director"
    @Published public var pairingSecondsRemaining: Int = 120
    @Published public var pairingVerification = PairingVerification(symbols: ["Orbit", "Moon", "Star", "Comet"], number: "00 00 00")
    @Published public var approvedPeers: [ApprovedPeer] = []
    @Published public var lastDirectorCue: SharedDirectorCue? = nil
    public var lastExpeditionCue: ExpeditionSyncCue? = nil
    @Published public var challengeEngine = CoopChallengeEngine()
    @Published public var guidedTour = GuidedTourState()
    @Published public var solarSystemEvents: [SolarSystemSkyEvent] = []
    @Published public var flightLogEntries: [FlightLogEntry] = []
    public let peerAllowlist: PeerAllowlistStore
    public let crossNetIdentity: PeerIdentity
    public let crossNetTransport: CrossNetworkCoopTransport
    @Published public var crossNetListeningPort: UInt16 = 0
    @Published public var crossNetPeerConnected: Bool = false
    @Published public var crossNetStatusMessage: String = ""
    @Published public var pendingPairedPeer: ApprovedPeer? = nil
    @Published public var pendingDirectorCue: SharedDirectorCue? = nil
    @Published public var pendingDirectorCueFrom: String? = nil
    /// Permission granted to each approved peer, keyed by fingerprint.
    public var peerPermissions: [String: String] = [:]
    @Published public var crossNetFallbackLog: [FallbackAttemptResult] = []
    public let flightLogStore = FlightLogStore(fileURL: FlightLogStore.defaultStoreURL())
    /// MLX Multi-Hop interplanetary mission planner state.
    @Published public var multiHopPreset: MultiHopPreset = .grandOuterTour
    @Published public var multiHopPreference: MultiHopPreference = .balanced
    @Published public var multiHopItinerary: MultiHopItinerary?
    @Published public var autopilotStage: AutopilotStage = .idle
    var excursion: Excursion? { didSet { if excursion?.mode != oldValue?.mode { objectWillChange.send() } } }
    var outsideField = 58.0
    var heldHandle: NodeHandle?, mapPose: CameraPose?, mapAspect = 1.6

    public let telemetry = TelemetryStore(), flightLabels = LabelStore(), orreryLabels = LabelStore(), telescopeLabels = LabelStore(), mapLabels = LabelStore()
    let explore = ExploreStore()
    /// Readings of the graphics chip, and the live search for launch windows.
    public let machine = MachineStore()
    public let sweep: SweepDesk
    /// Arrivals that brake in the air.
    public let aero: AeroDesk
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

    public init(still: Bool = false, quiet: Bool = false, settings: AppSettings? = nil, allowlistURL: URL? = nil, hostDisplayName: String? = nil, identityURL: URL? = nil) {
        isStill = still; isQuiet = quiet
        let storeURL = allowlistURL ?? PeerAllowlistStore.defaultStoreURL()
        let allowlist = PeerAllowlistStore(fileURL: storeURL)
        self.peerAllowlist = allowlist
        let displayName = hostDisplayName ?? Host.current().localizedName ?? "ISV Meridian"
        // Still and quiet runs stay ephemeral unless a test supplies an identity file.
        let identity: PeerIdentity
        if let identityURL {
            identity = PeerIdentityFileStore.loadOrCreate(displayName: displayName, fileURL: identityURL)
        } else if still || quiet {
            identity = PeerIdentity(displayName: displayName)
        } else {
            identity = PeerIdentityFileStore.loadOrCreate(displayName: displayName)
        }
        self.crossNetIdentity = identity
        self.crossNetTransport = CrossNetworkCoopTransport(identity: identity, allowlist: allowlist)
        // The GUI host waits for Compare and Allow before trusting an incoming pairing.
        self.crossNetTransport.approvesIncomingPairingAutomatically = false
        if still { StillGlass.shared.isOn = true }
        let settings = settings ?? (still || quiet ? AppSettings() : .load())
        self.settings = settings
        simulation = Simulation()
        // Still pictures and measurements use the CPU solver, unless this run asks for MLX.
        let wanted: ComputePreference = (still || quiet) && ProcessInfo.processInfo.environment["HELIORA_COMPUTE"]?.lowercased() != "gpu" ? .cpu : settings.graphics.compute
        let compute = ComputeBackends.make(wanted)
        scenes = SceneBuilder(compute: compute)
        scenes.particles.engine = ComputeBackends.particles(wanted); scenes.particles.waits = still
        sweep = SweepDesk(ComputeBackends.sweeper(wanted)); aero = AeroDesk(ComputeBackends.aerobraker(wanted))
        computeName = compute.name
        do { renderer = try Renderer() } catch { problem = "\(error)" }
        sound.settings = settings.audio
        input.interceptKeyDown = { [weak self] event in self?.closeCrossNetworkLobby(for: event) ?? false }
        input.settings = settings.controls
        simulation.issue(.perturbations(settings.forces))
        telemetry.now = Telemetry(simulation)
        wireCrossNetworkCallbacks()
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
        input.isInScene = { [weak self] in self.map { ($0.deck != .flight || $0.isOutside) && $0.tab == .flight } ?? false }
        input.onAction = { [weak self] in self?.perform($0, from: $1) }
        input.onControllerChange = { [weak self] name in self?.controllerName = name; if let name { self?.show("\(name) connected") } }
        input.start()
        controllerName = input.controllerName
        applySound()
        // The dates behind the tour and the presets take a moment to find, so that is done early.
        DispatchQueue.global(qos: .utility).async { _ = ShowcaseTour.standard; for p in ExplorationPreset.allCases { _ = p.date } }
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
        sound.settings = settings.audio; if settings.audio.isOn != old.audio.isOn { applySound() }
        input.settings = settings.controls
        if settings.appearance != old.appearance { NSApp.appearance = settings.appearance.appearance }
        if settings.graphics.compute != old.graphics.compute {
            scenes.compute = ComputeBackends.make(settings.graphics.compute)
            computeName = scenes.compute.name
            scenes.particles.engine = ComputeBackends.particles(settings.graphics.compute); sweep.solver = ComputeBackends.sweeper(settings.graphics.compute); aero.solver = ComputeBackends.aerobraker(settings.graphics.compute); if tab == .planner, plannerMode == .aerobrake { brakeAgain() }
        }
        if !isQuiet { settings.save() }
    }


    // MARK: - 1.16.0 feature entry points

    /// Opens Expeditions, Photo Mode, or the cross-network co-op lobby from the menu, its shortcut, or the Flight Deck button.
    public func openDeckFeature(_ feature: DeckFeature) {
        if tab != .flight { tab = .flight }
        if deck != .flight { returnToFlight() }
        switch feature {
        case .expeditions:
            showsExpeditionsPanel = true
        case .photoMode:
            if !photoMode.isActive { enterPhotoMode() }
        case .crossNetworkLobby:
            openCrossNetworkLobby()
        }
    }

    /// Closes the co-op lobby overlay without disconnecting or changing the session.
    public func closeCrossNetworkLobby() {
        guard showsCrossNetLobbyPanel else { return }
        if let app = NSApp, let w = app.keyWindow, w.firstResponder is NSText {
            w.makeFirstResponder(nil)
        }
        showsCrossNetLobbyPanel = false
        input.release()
    }

    /// Escape closes the lobby even when its address field is being edited.
    public func closeCrossNetworkLobby(for event: NSEvent) -> Bool {
        guard showsCrossNetLobbyPanel, tab == .flight, event.type == .keyDown, event.keyCode == 53,
              event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty else { return false }
        closeCrossNetworkLobby()
        return true
    }

    // MARK: - 1.16.0 Expeditions & Photo Mode

    public func startExpedition(_ id: ExpeditionID, asCoopViewer: Bool = false) {
        let def = ExpeditionDefinition.definition(for: id)
        expeditionSession.start(id, savingCurrentFlight: SavedFlight(time: simulation.time, ship: simulation.ship, target: simulation.target), asCoopViewer: asCoopViewer)
        visit(def.startBody)
        order(.target(def.targetBody))
        selected = def.targetBody
        showsExpeditionsPanel = true
        show("Expedition started: \(def.title)")
        if !asCoopViewer && (crossNetPeerConnected || crossNetTransport.activeConnectionCount > 0) {
            broadcastExpeditionCue(ExpeditionSyncCue(expeditionID: id, stepIndex: 0, action: "start"))
        }
    }

    public func completeExpeditionObjective(_ id: String) {
        expeditionSession.completeObjective(id)
    }

    public func finishActiveExpedition() {
        let activeID = expeditionSession.active?.id
        let wasViewer = expeditionSession.isCoopViewer
        if let entry = expeditionSession.finishAndRecord(crewSummary: "ISV Meridian") {
            flightLogEntries.insert(entry, at: 0)
            flightLogStore.record(entry)
            show("Expedition logged: \(entry.title)")
            if !wasViewer, let activeID, (crossNetPeerConnected || crossNetTransport.activeConnectionCount > 0) {
                broadcastExpeditionCue(ExpeditionSyncCue(expeditionID: activeID, stepIndex: 0, action: "complete"))
            }
        }
    }

    public func exitExpedition() {
        let activeID = expeditionSession.active?.id
        let wasViewer = expeditionSession.isCoopViewer
        if let restored = expeditionSession.exit() {
            simulation.restore(restored)
            refresh()
            show("Previous flight restored")
            if !wasViewer, let activeID, (crossNetPeerConnected || crossNetTransport.activeConnectionCount > 0) {
                broadcastExpeditionCue(ExpeditionSyncCue(expeditionID: activeID, stepIndex: 0, action: "exit"))
            }
        }
    }

    public func enterPhotoMode() {
        pausedBeforePhotoMode = simulation.isPaused
        photoMode.enter(isCoopConnected: crossNetPeerConnected, isHighTier: activeQualityProfile.tier == .high)
        if !crossNetPeerConnected {
            simulation.issue(.pause(true))
        }
    }

    public func exitPhotoMode() {
        photoMode.exit()
        if !crossNetPeerConnected && !pausedBeforePhotoMode {
            simulation.issue(.pause(false))
        }
    }

    public func savePhotoPostcard() {
        let body = simulation.ship.reference
        let entry = FlightLogEntry(
            title: "Photo Postcard: \(body.name)",
            location: body.name,
            simulationSol: max(1, Int(simulation.time.seconds / 86400) + 1),
            crewSummary: "ISV Meridian"
        )
        flightLogEntries.insert(entry, at: 0)
        flightLogStore.record(entry)
        photoMode.lastSavedFilename = "Flight Log Postcard (\(body.name))"
        show("Postcard saved to Flight Log")
    }

    public func exportPhotoPNG() {
        guard let renderer else { return }
        var scene = deckScene(SIMD2<Float>(2560, 1600), clock: clock)
        if photoMode.highQualityExport && activeQualityProfile.tier == .high {
            scene.options.atmosphereSteps = 28
        }
        guard let cg = try? renderer.image(scene, width: 2560, height: 1600) else { return }
        let dir = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first?.appendingPathComponent("Heliora Photos", isDirectory: true)
            ?? FileManager.default.temporaryDirectory
        if let url = try? PhotoExporter.exportCleanPNG(cg, aspect: photoMode.aspectRatio, to: dir) {
            photoMode.lastSavedFilename = url.lastPathComponent
            show("Clean PNG saved: \(url.lastPathComponent)")
        }
    }

    // MARK: Frame loop

    public var activeQualityProfile: RenderQualityProfile {
        let hz = DisplayPacing.displayMaxHz(for: NSApp?.keyWindow)
        let target = DisplayPacing.resolveTargetFPS(mode: settings.graphics.frameCapMode, displayMaxHz: hz, isM5OrNewer: hardwareProfile.isM5OrNewer, lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled)
        return settings.graphics.effectiveProfile(for: hardwareProfile, highRefresh: target >= 120)
    }

    public var adaptiveQuality = AdaptiveQualityController()

    public func recordLiveFrame(frameMs: Double, dt: Double = 1.0 / 60.0) {
        guard settings.graphics.qualityTier == .automatic else { adaptiveQuality.reset(); return }
        let targetFPS = effectiveTargetFPS(displayMaxHz: 60)
        let budgetMs = 1000.0 / Double(max(30, targetFPS))
        let thermal = ProcessInfo.processInfo.thermalState
        adaptiveQuality.observe(
            frameMs: frameMs,
            budgetMs: budgetMs,
            dt: dt,
            is120Hz: targetFPS >= 120,
            lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
            thermalSerious: thermal == .serious || thermal == .critical
        )
    }

    public var activeRenderScale: Double {
        if settings.graphics.qualityTier == .custom { return settings.graphics.resolutionScale }
        let base = activeQualityProfile.internalScale
        if settings.graphics.qualityTier == .automatic {
            return max(0.67, min(base, base * adaptiveQuality.scaleMultiplier))
        }
        return base
    }

    public var hardwareSummary: String {
        "\(hardwareProfile.cpuBrand) · \(hardwareProfile.memoryGB) GB · Default: \(hardwareProfile.defaultTier.title)"
    }

    public func effectiveTargetFPS(displayMaxHz: Int) -> Int {
        DisplayPacing.resolveTargetFPS(
            mode: settings.graphics.frameCapMode,
            displayMaxHz: displayMaxHz,
            isM5OrNewer: hardwareProfile.isM5OrNewer,
            lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled
        )
    }

    var options: RenderOptions {
        var o = settings.graphics.options(showOrbits: settings.showOrbits, showTrajectory: settings.showTrajectory, showMarkers: settings.showMarkers, profile: activeQualityProfile)
        o.showSwarm = simulation.systems.rules.hasSystems
        o.overlays = sceneOverlays(); o.sky = sky
        return o
    }

    /// On foot the marks of the flight path would only be in the way.
    var outsideOptions: RenderOptions { var o = options; if isOutside { o.showNavigation = false; o.showTrajectory = false; o.showOrbits = false; o.showMarkers = false; o.showStations = false }; return o }

    func tick(_ dt: Double) {
        lastTick = CACurrentMediaTime()
        tickedByFrame = true
        let step = min(dt, 0.1), frame = input.frame()
        clock += step
        if dt > 0 { machine.pace = machine.pace == 0 ? 1 / dt : 1 / (0.95 / machine.pace + 0.05 * dt) }
        // Stick and keys go through the same queue as every other command. Only changes are sent.
        let simulation = active, isWatching = simulation === stage && deck.preset?.stage != .surface
        let demand = simulation.isPaused || isWatching || isOutside ? FlightInput() : frame.flight
        if demand != simulation.input { simulation.submit(.steer(demand), from: input.source) }
        if isOutside, tab == .flight { let k = frame.flight, flip: Double = settings.controls.invertPitch ? -1 : 1; stepOutside(step, forward: k.rotation.y * flip + k.translation.x, right: -k.translation.y, turn: k.rotation.x - k.rotation.z, fast: frame.throttleRate > 0); excursion?.turn(-frame.cameraYaw * step, -frame.cameraPitch * step) }
        if frame.throttleRate != 0, !isWatching, !isOutside, simulation.transfer == nil, !simulation.isPaused { simulation.submit(.throttle(simulation.ship.throttle + frame.throttleRate * step), from: input.source) }
        if !isOutside, frame.cameraYaw != 0 || frame.cameraPitch != 0 { if deck == .flight { flightCamera.yaw += frame.cameraYaw * step; flightCamera.pitch = (flightCamera.pitch + frame.cameraPitch * step).clamped(-1.5, 1.5) } else { dragDeck(-frame.cameraYaw * step / 0.006, frame.cameraPitch * step / 0.006) } }
        // Instant manual takeover from Showcase Director or Autopilot on any flight input.
        let manualInput = frame.flight != FlightInput() || abs(frame.throttleRate) > 1e-4
        if manualInput {
            if activeShowcasePreset != nil { takeoverFromShowcase() }
            if simulation.autopilot.stage.isActive { overrideAutopilot() }
        }
        // Smooth orbital camera pan while a curated Showcase preset is running.
        if activeShowcasePreset != nil, deck == .flight {
            flightCamera.yaw += 0.10 * step
        }
        // Drive deployed 3D surface rover when landed.
        if simulation.surface.isLanded, simulation.rover.isDeployed, tab == .flight {
            let k = frame.flight
            let rThrottle = k.translation.x + k.rotation.y
            let rSteer = k.rotation.z - k.translation.y
            simulation.stepRover(throttle: rThrottle, steer: rSteer, seconds: step)
        }
        // Advance one-click Autopilot Burn Execution state machine.
        if simulation.autopilot.stage.isActive, simulation !== stage {
            let out = simulation.autopilot.step(realSeconds: step, alignmentDegrees: 1.5)
            simulation.issue(.throttle(out.throttle))
            if out.warp > 1 { simulation.issue(.warp(out.warp)) }
            if autopilotStage != simulation.autopilot.stage { autopilotStage = simulation.autopilot.stage }
        }
        if simulation === stage { advanceStage(step) } else { simulation.step(realSeconds: step) }
        for event in simulation.drainEvents() {
            if let c = Soundscape.chime(for: event) { sound.play(c) }
            if let e = Soundscape.effect(for: event) { sound.play(e) }
            if let text = message(event) { show(text) }
        }
        updateCabin(step)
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
        sound.update(SoundLevels(throttle: Float(s.isPaused ? 0 : s.driveThrottle), thrusters: Float(s.isPaused ? 0 : use), proximity: Float(pow(near, 2)), heat: Float(s.radiatorLoad), servo: s.systems.thermal.isMoving && !s.isPaused ? 1 : 0, wind: air.wind, entry: air.entry, buffet: s.isPaused ? 0 : Float(CabinMotion.buffet(s)), roverSpeed: s.isPaused ? 0 : Float(abs(s.rover.speed) / 14.0)),
                     engineDirection: local(nozzle.normalizedOrZero), engineDistance: nozzle.length * 1000, thrusterDirection: local(s.ship.forward))
    }

    func flightScene(_ size: SIMD2<Float>, _ dt: Double, points: CGSize? = nil) -> RenderScene? {
        if !isStill { tick(dt); framesDrawn += 1 }
        let scene: RenderScene = deck != .flight ? stageScene(size, points: points) : (activeJovianViewMode.map { scenes.jovianShowcase(mode: $0, at: jovianShowcaseTime, size: size, options: outsideOptions, clock: isStill ? stillClock : clock, avoidRightOverlay: showsJovianEventsPanel || showsTelemetryLab) } ?? scenes.flight(simulation, rig: fitted(flightCamera, points), pose: stillPose ?? outsidePose, size: size, options: outsideOptions, clock: isStill ? stillClock : clock))
        if deck == .flight, flightCamera.preset == .map { keepHandles(scene, size) }
        publish(scene.labels, to: flightLabels)
        return scene
    }

    func orreryScene(_ size: SIMD2<Float>, _ dt: Double, plan: Bool) -> RenderScene? {
        if !isStill { tick(dt); framesDrawn += 1 }
        let scene = scenes.orrery(simulation, rig: orreryCamera, focus: focus, plan: plan && plannerMode == .transfer ? planner.plan : nil, voyage: plan ? shownVoyage : nil, nearby: plan && plannerMode == .sweep ? sweep.nearby : [], size: size, options: options, clock: isStill ? stillClock : clock)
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
        switch action {
        case .mute: toggleSound(); return
        case .pagePort: cyclePage(0); return
        case .pageMiddle: cyclePage(1); return
        case .pageStarboard: cyclePage(2); return
        case .outside:
            if isOutside { goInside() } else if deck == .flight, tab == .flight { goOutside(at: showsSurface ? Landmark.on(simulation.ship.reference).first { $0.id == pickedPlace } : nil) }
            return
        default: break
        }
        if isOutside, tab == .flight {
            switch action {
            case .leaveScene: goInside(); return
            case .toggleSAS: jumpOutside(); return
            case .cycleCamera: chooseOutside(excursion?.mode == .walk ? .rover : .walk); return
            case .pause, .warpUp, .warpDown, .machine, .showcase: break
            default: return
            }
        }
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
        case .showcase, .nextStop, .previousStop, .leaveScene, .mute, .pagePort, .pageMiddle, .pageStarboard, .outside: break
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


// MARK: - Heliora 1.10.0 Living Solar System Actions

extension AppModel {
    /// Solves the selected multi-hop interplanetary itinerary via MLX GPU (or deterministic CPU fallback).
    public func solveMultiHop() {
        let solver = ComputeBackends.multiHop(settings.graphics.compute)
        let req = MultiHopRequest(preset: multiHopPreset, epoch: simulation.time, preference: multiHopPreference, shipDeltaVCapacity: max(simulation.deltaVRemaining, 45.0))
        if let result = try? solver.solve(req) {
            multiHopItinerary = result
        }
    }

    /// Starts one-click Autopilot Burn Execution for the current multi-hop itinerary (or active transfer plan).
    public func executeMultiHopAutopilot() {
        if multiHopItinerary == nil { solveMultiHop() }
        guard let plan = multiHopItinerary, let firstLeg = plan.legs.first else { return }
        simulation.issue(.target(firstLeg.destination))
        simulation.autopilot.start(destination: firstLeg.destination, deltaV: firstLeg.departureDeltaV, legIndex: 0, totalLegs: plan.legs.count)
        autopilotStage = simulation.autopilot.stage
        simulation.logMission(title: "Autopilot Engaged: \(plan.preset.shortTitle)", detail: String(format: "Total Δv %.1f km/s over %.0f days (%@)", plan.totalDeltaV, plan.totalDays, plan.solver), category: .navigation)
        tab = .flight
        show("Autopilot engaged: \(plan.preset.shortTitle)")
        refresh()
    }

    public func overrideAutopilot() {
        simulation.autopilot.overrideManual()
        simulation.issue(.throttle(0))
        simulation.issue(.warp(1))
        autopilotStage = simulation.autopilot.stage
        show("Autopilot overridden — manual control active")
        refresh()
    }

    public func dismissAutopilot() {
        simulation.autopilot.reset()
        autopilotStage = .idle
        refresh()
    }

    public func toggleSurfaceRover() {
        guard simulation.surface.isLanded else { return }
        if simulation.rover.isDeployed {
            simulation.stowRover()
        } else {
            simulation.deployRover()
            flightCamera = .flight(.surface)
        }
        refresh()
    }

    public func toggleRoverCamera() {
        simulation.toggleRoverCamera()
        flightCamera = .flight(.surface)
        refresh()
    }

    public func toggleRoverHeadlights() {
        simulation.toggleRoverHeadlights()
        refresh()
    }

    public func deploySurfaceBeacon() {
        if let b = simulation.deployScienceBeacon() {
            show("Deployed \(b.label)")
            refresh()
        }
    }

    /// Refreshes the live 64-band MLX GPU / CPU spectral scan for the current or targeted body.
    public func refreshSpectralScan(for body: BodyID? = nil, chime: Bool = false) {
        let targetBody = body ?? (simulation.ship.reference == .sol ? simulation.target : simulation.ship.reference)
        let analyzer = ComputeBackends.spectral(settings.graphics.compute)
        let bPos = simulation.ephemeris[targetBody].position
        let dist = max(1.0, (simulation.shipState.position - bPos).length - Catalog.body(targetBody).radius)
        let toSun = (-bPos).normalizedOrZero
        let toShip = (simulation.shipState.position - bPos).normalizedOrZero
        let phase = acos(toSun.dot(toShip).clamped(-1, 1))
        if let reading = try? analyzer.analyze(body: targetBody, phaseAngle: phase, distanceKm: dist, clock: clock) {
            spectralReading = reading
            if chime, settings.audio.isOn { sound.play(.spectralScan) }
        }
    }

    /// Computes a live MLX GPU / CPU aerobraking corridor for an atmospheric world.
    public func computeLiveAerobrakeCorridor(for body: BodyID) {
        guard AerobrakeRequest.worlds.contains(body) else { liveAerobrakeResult = nil; return }
        let solver = ComputeBackends.aerobraker(settings.graphics.compute)
        let req = AerobrakeRequest(body, loading: 600, columns: 64, rows: 48)
        if let res = try? solver.solve(req) {
            liveAerobrakeResult = res
        }
    }

    /// Drills a geological core sample at the rover's current site and updates spectral readings.
    public func drillRoverCoreSample() {
        guard simulation.drillCoreSample() != nil else { return }
        refreshSpectralScan(for: simulation.ship.reference, chime: true)
        show("Core sample logged (#\(simulation.rover.coreSamples.count))")
        refresh()
    }

    /// Lands at one of the 3 curated surface rover worlds (Luna, Mars, Titan) with rover, beacon, and chase framing.
    public func deployRoverOutpost(_ world: RoverWorld) {
        if deck != .flight { returnToFlight() }
        let coords = world.coordinates
        let spot = SurfacePoint(latitude: coords.latitude, longitude: coords.longitude)
        let sunElev: Double = world == .titan ? 36 : (world == .luna ? 22 : 28)
        simulation.setTime(SunClock.time(world.body, spot.direction, sun: sunElev, evening: false))
        simulation.issue(.placeOnGround(world.body, spot, heading: 0.42))
        for _ in 0..<4 { simulation.advance(by: 1.0 / 60) }
        simulation.deployRover()
        simulation.rover.eastMeters = 22.0
        simulation.rover.northMeters = 17.0
        simulation.rover.heading = atan2(-22.0, -17.0) + 0.18
        simulation.rover.speed = 3.4
        simulation.rover.headlightsOn = true
        simulation.rover.dustIntensity = world == .titan ? 0.35 : 0.65
        simulation.syncRoverSuspension()
        let beaconLabel = "\(world.title) Beacon 01"
        if simulation.beacons.filter({ $0.body == world.body }).isEmpty {
            simulation.deployScienceBeacon(label: beaconLabel)
        }
        if simulation.rover.coreSamples.filter({ $0.body == world.body }).isEmpty {
            simulation.drillCoreSample()
        }
        refreshSpectralScan(for: world.body)
        showsSurface = true
        flightCamera = .flight(.surface)
        refresh()
    }

    /// Launches one of the 6 curated one-click Showcase / Grand Tour Director presets for Heliora 1.11.0.
    public func launchShowcasePreset(_ preset: ShowcasePreset) {
        tab = .flight
        if deck != .flight { returnToFlight() }
        showsSpectralDrawer = false
        showsDocking = false
        showsSurface = false
        showsScience = false
        if showsMachine { toggleMachine() }
        simulation.forcedSolarStorm = 0
        stillPose = nil
        activeShowcasePreset = preset

        switch preset {
        case .cometDualTail:
            // Active Comet C/2549 Heliora close-approach flyby near 0.74 AU perihelion:
            // glowing cyan-blue straight anti-solar ion tail + curved golden-white dust tail + bright coma.
            simulation.setTime(.campaignStart)
            let comet = ActiveComet.heliora2549
            let cState = comet.state(at: .campaignStart)
            let tails = comet.tails(at: .campaignStart)
            let ionDir = tails.ion.normalizedOrZero
            let dustDir = tails.dustPosition(0.6).normalizedOrZero
            let planeNormal = ionDir.cross(dustDir).normalizedOrZero
            let sideDir = planeNormal.cross(ionDir).normalizedOrZero
            // Frame ISV Meridian cleanly in front of Comet C/2549 Heliora so both the straight cyan ion tail
            // and sweeping golden dust tail cut diagonally across the sky behind the ship!
            let tailMid = ionDir * 1_450_000.0 + dustDir * 450_000.0
            let shipPos = cState.position + planeNormal * 3_900_000.0 + tailMid * 0.55 - sideDir * 750_000.0
            let lookToTail = (cState.position + tailMid * 0.42 - shipPos).normalizedOrZero
            let camUp = (sideDir - lookToTail * sideDir.dot(lookToTail)).normalizedOrZero
            let camRight = lookToTail.cross(camUp).normalizedOrZero
            var ship = simulation.ship
            ship.reference = .sol
            ship.local = StateVector(position: shipPos, velocity: cState.velocity + camRight * 6.5)
            ship.attitude = .looking(along: (camRight * 0.72 + lookToTail * 0.55 + camUp * 0.22).normalizedOrZero, up: camUp)
            ship.throttle = 0.28
            simulation.restore(SavedFlight(time: simulation.time, ship: ship, target: .halley))
            simulation.setThrottle(0.28)
            activeShowcasePreset = preset
            flightCamera = CameraRig(preset: .flyby, yaw: 0.48, pitch: 0.14, distance: 138, fieldOfView: 52)
            // Position camera just behind-left of ISV Meridian looking directly across Comet C/2549 Heliora's coma and dual tails.
            let centre = simulation.shipState.position
            stillPose = CameraPose(position: centre - lookToTail * 0.115 - camRight * 0.036 + camUp * 0.016, forward: (lookToTail + camRight * 0.10 - camUp * 0.04).normalizedOrZero, up: camUp, fieldOfView: 52, near: 0.002)
            refreshSpectralScan(for: .halley)

        case .enceladusPlumes:
            // Backlit south-polar cryovolcanic ice jets erupting from Enceladus with Saturn in frame!
            simulation.place(at: .enceladus, altitude: 680)
            let enc = Catalog.body(.enceladus)
            let ePos = simulation.ephemeris[.enceladus].position
            let sunDir = (-ePos).normalizedOrZero
            let pole = enc.orientation(at: simulation.time).act([0, 0, 1]).normalizedOrZero
            let antiSun = (-sunDir - pole * (-sunDir).dot(pole)).normalizedOrZero
            let side = pole.cross(antiSun).normalizedOrZero
            // Place ship on high-phase backlit side looking across Enceladus's south-polar tiger stripes & plumes.
            let vantage = (antiSun * 0.72 + side * 0.46 - pole * 0.48).normalizedOrZero
            let rEnc = enc.radius + 780
            let tang = pole.cross(vantage).normalizedOrZero
            var ship = simulation.ship
            ship.local = StateVector(position: vantage * rEnc, velocity: tang * sqrt(enc.mu / rEnc))
            ship.attitude = .looking(along: tang, up: pole)
            ship.throttle = 0.15
            simulation.restore(SavedFlight(time: simulation.time, ship: ship, target: .enceladus))
            simulation.setThrottle(0.15)
            activeShowcasePreset = preset
            flightCamera = CameraRig(preset: .planet, yaw: 0.56, pitch: -0.06, distance: 122, fieldOfView: 48)
            // Frame the moon itself with the south-polar jets, instead of looking past the limb.
            let encCentre = simulation.ephemeris[.enceladus].position
            let shipCentre = simulation.shipState.position
            let toEnc = (encCentre - shipCentre).normalizedOrZero
            var encSide = toEnc.cross(pole).normalizedOrZero
            if encSide.length < 0.1 { encSide = toEnc.anyPerpendicular }
            let encCam = shipCentre - toEnc * 0.05 + encSide * 0.035
            let encAim = encCentre - pole * 310
            stillPose = CameraPose(position: encCam, forward: (encAim - encCam).normalizedOrZero, up: pole, fieldOfView: 56, near: 0.002)
            refreshSpectralScan(for: .enceladus)

        case .dockingAlignment:
            // Precision 6-DOF Docking Alignment Cam on Meridian Orbital Dock in full direct sunlight
            // so the rotating centrifuge ring, solar arrays, and lit docking collar gleam behind the crosshair reticle.
            let dockStation = StationID.meridianDock.station
            for minute in 0..<100 {
                let t = SimulationTime.campaignStart + Double(minute) * 60
                simulation.setTime(t)
                let stPos = simulation.ephemeris[dockStation.body].position + dockStation.local(at: t).position
                if Eclipse.sunlight(at: stPos, in: simulation.ephemeris).view.share > 0.98 {
                    break
                }
            }
            simulation.issue(.placeAtStation(.meridianDock, distance: 0.145))
            showsDocking = true
            activeShowcasePreset = preset
            flightCamera = .flight(.docking)
            // Pull back and to the side so the lit station, its ring and the ship read behind the alignment reticle.
            let dockShip = simulation.shipState.position
            let dockPos = simulation.ephemeris[dockStation.body].position + dockStation.local(at: simulation.time).position
            let toDock = (dockPos - dockShip).normalizedOrZero
            let dockUp = simulation.ship.attitude.act(Vec3(0, 0, 1))
            var dockSide = toDock.cross(dockUp).normalizedOrZero
            if dockSide.length < 0.1 { dockSide = toDock.anyPerpendicular }
            let dockCam = dockShip - toDock * 0.22 + dockSide * 0.16 + dockUp * 0.07
            let dockAim = dockPos * 0.62 + dockShip * 0.38
            stillPose = CameraPose(position: dockCam, forward: (dockAim - dockCam).normalizedOrZero, up: dockUp, fieldOfView: 46, near: 0.0004)

        case .titanRoverOutpost:
            deployRoverOutpost(.titan)
            activeShowcasePreset = preset

        case .mlxSpectralAerobrake:
            // Live MLX GPU 64-band spectral scanner + aerobraking corridor + Metal/MLX showcase telemetry drawer!
            simulation.place(at: .mars, altitude: 185)
            simulation.issue(.target(.mars))
            refreshSpectralScan(for: .mars)
            computeLiveAerobrakeCorridor(for: .mars)
            showsSpectralDrawer = true
            if !showsMachine { toggleMachine() }
            activeShowcasePreset = preset
            flightCamera = CameraRig(preset: .planet, yaw: 0.46, pitch: 0.14, distance: 124, fieldOfView: 48)

        case .saturnEclipseCME:
            // Dramatic Saturn ring-plane umbra eclipse under active solar CME storm conditions.
            simulation.place(at: .saturn, altitude: 175_000)
            simulation.forcedSolarStorm = 1.0
            let satBody = Catalog.body(.saturn)
            let satPos = simulation.ephemeris[.saturn].position
            let sunDir = (-satPos).normalizedOrZero
            let pole = satBody.pole
            let antiSun = (-sunDir - pole * (-sunDir).dot(pole)).normalizedOrZero
            let side = pole.cross(antiSun).normalizedOrZero
            let rSat = satBody.radius + 245_000
            let vantageDir = (antiSun * 0.38 + side * 0.68 + pole * 0.62).normalizedOrZero
            let vCirc = sqrt(satBody.mu / rSat)
            let tang = pole.cross(vantageDir).normalizedOrZero
            var satShip = simulation.ship
            satShip.local = StateVector(position: vantageDir * rSat, velocity: tang * vCirc)
            satShip.attitude = .looking(along: tang, up: vantageDir)
            simulation.restore(SavedFlight(time: simulation.time, ship: satShip, target: .titan))
            simulation.forcedSolarStorm = 1.0
            activeShowcasePreset = preset
            flightCamera = CameraRig(preset: .planet, yaw: 0.72, pitch: -0.10, distance: 145)
        }
        refresh()
    }

    /// Instant manual takeover from Showcase Director mode, keeping the ship right where it is.
    public func takeoverFromShowcase() {
        if deck == .showcase { returnToFlight() }
        activeShowcasePreset = nil
        stillPose = nil
        simulation.forcedSolarStorm = 0
        show("Manual flight control active")
        refresh()
    }
}
