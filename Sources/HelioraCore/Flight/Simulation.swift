import Foundation
import simd

public enum SimulationEvent: Hashable, Sendable {
    case enteredSphere(BodyID)
    case nodePlanned, nodeBurnStarted, nodeBurnComplete
    case transferStarted(BodyID), transferPhase(AutopilotPhase), transferComplete(BodyID), transferAborted
    case warpLimited(Double)
    case propellantDepleted, radiatorOverheat
    case safeOrbitRestored(BodyID)
    case targetChanged(BodyID)
    case radiatorsMoving(out: Bool), thermalWarning, thermalCritical, heatShutdown, heatRestored
    case compartmentDamaged(Compartment, CompartmentCondition), compartmentSealed(Compartment, Bool), compartmentRepaired(Compartment), sparesEmpty
    case trackAcquired(UUID), trackLocked(UUID), trackLost(UUID)
    case gearMoving(down: Bool), gearDamaged
    /// Speed into the ground in m/s.
    case touchdown(Double)
    case landed(BodyID), liftOff(BodyID), hardContact(BodyID), deckFloor(BodyID)
    case enteredAtmosphere(BodyID), leftAtmosphere(BodyID), airframeStress
    case assistEngaged(String), assistEnded, orbitReached(BodyID)
    case voyageStarted(BodyID), voyagePhase(VoyagePhase), voyageComplete(BodyID), voyageAborted
    /// Speed into the station in m/s.
    case stationContact(Double)
    case softCapture(StationID), docked(StationID), undocked(StationID)
    case probeReleased(Int), probeArrived(Int, BodyID), probeLost(Int)
    case shotFired(WeaponKind), shotHit(UUID), shotMissed(UUID), contactDisabled(UUID)
}

/// The whole flight simulation. Not thread-safe: one owner steps it, normally the render loop.
public final class Simulation {
    public private(set) var time: SimulationTime
    public internal(set) var ephemeris: EphemerisSnapshot
    public internal(set) var ship: ShipState
    public let specification: ShipSpecification

    public var input = FlightInput()
    public var hold = AttitudeHold.stabilize
    public private(set) var target: BodyID = .moon
    public private(set) var node: ManeuverNode?
    public internal(set) var transfer: TorchTransfer?
    public internal(set) var isBurningNode = false
    public private(set) var executeNodeArmed = false
    /// Warp the pilot asked for, and the warp actually in use near a gravity well.
    public var requestedWarp = 1.0 { didSet { requestedWarp = requestedWarp.clamped(1, Simulation.warpSteps.last!) } }
    public private(set) var effectiveWarp = 1.0
    public var isPaused = false
    /// Thrust and RCS acceleration applied in the last step, in km/s².
    public internal(set) var properAcceleration = 0.0
    public var rcsActivity = Vec3.zero
    public internal(set) var rotationActivity = Vec3.zero

    /// Everything that happened since the last drain. Extensions and audio both read it.
    public private(set) var pendingEvents: [SimulationEvent] = []
    public let extensions = ExtensionHost()

    /// Heat, damage, sensors and contacts.
    public internal(set) var systems = FlightSystems()
    /// The ship with its damage applied. It equals the specification while the ship is whole.
    public private(set) var performance: ShipSpecification
    /// The latest commands and what became of them, oldest first.
    public private(set) var journal: [(record: CommandRecord, outcome: CommandOutcome)] = []
    public private(set) var recording: FlightRecording?
    private var queue = CommandQueue()

    /// Landing gear, touchdown and lift assists.
    public internal(set) var surface = SurfaceState()
    /// Instruments for flight near a body.
    public internal(set) var readings = SurfaceReadings()
    /// Push of the lift engines in ship axes, from 0 to 1.
    public internal(set) var liftOutput = Vec3.zero

    /// The trip that the flight computer is flying, and how the last one ended.
    public internal(set) var voyage: Voyage?
    public internal(set) var lastVoyage: VoyageReport?
    /// Work at a station, from its choice on.
    public internal(set) var docking: DockingState?
    /// The small forces in play. All off unless a crew asks for them, so older recordings fly as they did.
    public internal(set) var perturbations = Perturbations.none { didSet { shipField = ForceField(perturbations, perturbations.ship) } }
    private(set) var shipField: ForceField?
    /// Probes that have been released. Nil until the first one.
    public internal(set) var fleet: ProbeFleet?
    /// Visible 3D articulated surface rover state when landed.
    public var rover = SurfaceRoverState()
    /// Deployed surface science beacons recording local telemetry.
    public var beacons: [ScienceBeacon] = []
    /// Chronological ship Mission Log entries.
    public var missionLog: [MissionLogEntry] = []
    /// One-click autopilot burn execution state machine.
    public var autopilot = AutopilotExecution()
    /// Optional forced solar storm intensity (0...1) for solar-CME events and showcase views.
    public var forcedSolarStorm: Double = 0
    /// Interactive modular orbital station assembly (1.12.0 Phase A).
    public var stationAssembly = OrbitalStationAssembly(station: .meridianDock)
    /// Zero-G EVA suit state and live 6-DOF input (1.12.0 Phase A).
    public var eva = EVASuitState()
    public var evaInput = EVAInput()
    /// Active MLX/CPU orbital rendezvous trajectory solution (1.12.0 Phase A).
    public var rendezvousSolution: RendezvousSolution?
    /// Modular surface outpost state on Luna, Mars, Titan, or Europa (1.12.0 Phase B).
    public var surfaceOutpost = SurfaceOutpostState(world: .mars)
    /// Active MLX/CPU terrain-aware rover pathfinding solution (1.12.0 Phase B).
    public var terrainPathSolution: TerrainPathSolution?
    /// Deterministic Photo / Cinema Mode post-process settings (1.12.0 Phase C).
    public var cinemaMode = CinemaModeState()
    /// Scripted 4K-ready Autopilot Showcase Tour state (1.12.0 Phase C).
    public var autopilotTour = AutopilotShowcaseTourState()
    /// Seamless orbit-to-surface aerobraking & powered descent engine (1.13.0 Phase A).
    public var orbitToSurface = OrbitToSurfaceEngine()
    /// Structured multi-leg orbital-to-surface mission contracts (1.13.0 Phase A).
    public var missionContracts = OrbitalSurfaceContractEngine()
    /// Scrubbable 3D flight-path replay recorder integrated with Cinema Mode (1.13.0 Phase A).
    public var flightReplay = FlightReplayRecorder()
    /// Non-combat Multi-Mac LAN Co-Op flight deck state (1.13.0 Phase B).
    public var coopDeck = CoopFlightDeckState()
    /// Curated one-click Demo Director state with instant reset (1.13.0 Phase B).
    public var demoDirector = DemoDirectorState()

    private var nodeRemaining: Vec3?
    private var warnedHot = false
    /// Throttle after the heat limit, as used in the last step.
    public internal(set) var usedThrottle = 0.0

    public static let warpSteps: [Double] = [1, 5, 10, 50, 100, 1000, 10_000, 100_000, 1_000_000]

    public init(time: SimulationTime = .campaignStart, specification: ShipSpecification = .init()) {
        self.time = time
        self.specification = specification
        performance = specification
        ephemeris = EphemerisSnapshot(time: time)
        ship = Simulation.parked(at: .earth, altitude: 412, ephemeris: ephemeris, propellant: specification.propellantCapacity)
    }

    /// Circular orbit over the day side, moving towards the terminator.
    static func parked(at id: BodyID, altitude: Double, ephemeris: EphemerisSnapshot, propellant: Double) -> ShipState {
        let body = Catalog.body(id), r = body.radius + altitude
        let sunward = id == .sol ? Vec3(1, 0, 0) : (-ephemeris[id].position).normalizedOrZero
        let axis = (Vec3(0, 0, 1) + 0.35 * sunward.anyPerpendicular).normalizedOrZero
        let out = (sunward - sunward.dot(axis) * axis).normalizedOrZero, along = axis.cross(out)
        let s = StateVector(position: out * r, velocity: along * sqrt(body.mu / r))
        return ShipState(local: s, reference: id, attitude: .looking(along: along, up: out), propellant: propellant)
    }

    // MARK: Commands

    /// Queues a command for the next step. Commands stamped for later wait for their time.
    public func submit(_ command: ShipCommand, from source: CommandSource = .player, sender: UUID? = nil, at stamp: SimulationTime? = nil) {
        queue.add(command, from: source, sender: sender, at: stamp ?? time)
    }
    /// Queues what the crew stations have sent, in the session's agreed order. Commands that make no sense are dropped.
    public func submit(_ session: any CoopSessionProtocol) {
        for c in session.drain() { if let command = c.shipCommand { submit(command, from: .crew, sender: c.sender, at: c.time) } }
    }
    /// Queues a command and works through the queue at once. Still recorded, so a replay repeats it.
    @discardableResult public func issue(_ command: ShipCommand, from source: CommandSource = .player) -> CommandOutcome {
        submit(command, from: source)
        return applyQueue() ?? .applied
    }
    @discardableResult private func applyQueue() -> CommandOutcome? {
        var last: CommandOutcome?
        for record in queue.due(by: time) { last = perform(record) }
        return last
    }
    func replay(_ record: CommandRecord) { perform(record) }

    @discardableResult private func perform(_ record: CommandRecord) -> CommandOutcome {
        if let r = recording, r.finalDigest == nil { recording!.commands.append(.init(frame: r.frames.count, record: record)) }
        let outcome = apply(record.command)
        journal.append((record, outcome))
        if journal.count > 64 { journal.removeFirst(journal.count - 64) }
        return outcome
    }

    /// The autopilot's own decisions. They follow from the state, so a replay makes them again and they are not recorded.
    func autopilot(_ command: ShipCommand) {
        let outcome = apply(command)
        journal.append((CommandRecord(sequence: -1, source: .autopilot, time: time, command: command), outcome))
        if journal.count > 64 { journal.removeFirst(journal.count - 64) }
    }

    /// Starts writing down every frame and command. Commands still waiting in the queue are recorded when they take effect.
    /// Effects that extensions apply directly are not part of a recording. Commands they send are.
    public func startRecording() { recording = FlightRecording(start: snapshot) }
    public func stopRecording() -> FlightRecording? {
        defer { recording = nil }
        if recording?.finalDigest == nil { recording?.finalDigest = snapshot.digest }
        return recording
    }

    private func apply(_ command: ShipCommand) -> CommandOutcome {
        let full = systems.rules.hasSystems
        if let why = conflict(command) { return .refused(why) }
        switch command {
        case .steer(let i): input = i
        case .throttle(let t):
            guard transfer == nil else { return .refused("The autopilot has the drive.") }
            guard t.isFinite else { return .refused("That throttle setting is not a number.") }
            guard !surface.isLanded || t <= 0 else { return .refused("Take off first.") }
            // Opening the main drive hands the ship back to the pilot.
            if surface.assist != nil, t > 0 { surface.assist = nil; liftOutput = .zero; emit(.assistEnded) }
            setThrottle(t)
        case .hold(let h):
            guard transfer == nil else { return .refused("The autopilot is steering.") }
            if h == .contact, systems.selectedTrack == nil { return .refused("Select a contact first.") }
            hold = h
        case .target(let id): setTarget(id)
        case .warp(let w): requestedWarp = w.isFinite ? w : 1
        case .pause(let p): isPaused = p
        case .plan(let n): plan(n)
        case .gear, .hover, .land, .takeOff, .ascend, .placeOver, .placeOnGround, .placeInRings: return applySurface(command)
        case .fly, .rendezvous, .cancelVoyage, .skipCoast: return applyVoyage(command)
        case .station, .placeAtStation, .dock, .undock: return applyDocking(command)
        case .launchProbe, .selectProbe, .removeProbe: return applyProbe(command)
        case .perturbations(let p):
            guard p.isValid else { return .refused("Those surfaces are outside what a craft can have.") }
            guard p != perturbations else { break }
            perturbations = p
            pairProbes()
        case .placeInOrbit(let id, let s):
            let r = s.position.length, body = Catalog.body(id)
            guard r.isFinite, s.velocity.length.isFinite, r > body.radius * 1.001, id == .sol || r < Ephemeris.sphereOfInfluence[Catalog.position(of: id)] else { return .refused("There is no orbit there.") }
            ship = ShipState(local: s, reference: id, attitude: .looking(along: s.velocity.normalizedOrZero, up: s.position.normalizedOrZero), propellant: ship.propellant)
            transfer = nil; voyage = nil; docking = nil
            surface = SurfaceState(); liftOutput = .zero
            plan(nil)
            hold = .stabilize
            systems.sensors.clear(); systems.shots = []; systems.selected = nil
        case .executeNode:
            guard !surface.isLanded, surface.assist == nil else { return .refused("Climb to orbit first.") }
            guard let n = node else { return .refused("Plan a burn first on Maneuver Planner.") }
            guard n.deltaV > 1e-6 else { return .refused("Give the burn some speed first.") }
            guard performance.maxThrust > 0 else { return .refused("The drive is out of action.") }
            executeNode()
        case .transfer(let id):
            guard id != ship.reference else { return .refused("The ship is already at \(id.name).") }
            guard !surface.isLanded, surface.assist == nil else { return .refused("Climb to orbit first.") }
            guard deltaVRemaining > 60 else { return .refused("Not enough propellant. Refuel on Ship Engineering.") }
            guard performance.maxThrust > specification.maxThrust * 0.1, systems.thermal.state != .shutdown else { return .refused("The drive is out of action. See Ship Engineering.") }
            isPaused = false
            // The torch needs its radiators, so the autopilot brings them out.
            if full, systems.thermal.command < 1 { autopilot(.radiators(1)) }
            beginTransfer(to: id)
        case .abortTransfer:
            abortTransfer()
            if voyage != nil { endVoyage(.voyageAborted) }
        case .refuel:
            refuel()
            systems.damage.spares = ShipDamage.fullSpares
        case .place(let id, let altitude):
            place(at: id, altitude: altitude)
            systems.sensors.clear(); systems.shots = []; systems.selected = nil
        case .placeAtPoint(let id):
            let base: BodyID = id.isLunar ? .earth : .sol, point = LagrangePoints.state(of: id, in: ephemeris), earth = ephemeris[.earth].position
            ship = ShipState(local: point - ephemeris[base], reference: base, attitude: .looking(along: (earth - point.position).normalizedOrZero, up: Vec3(0, 0, 1)), propellant: ship.propellant)
            transfer = nil; voyage = nil; docking = nil
            surface = SurfaceState(); liftOutput = .zero
            plan(nil)
            hold = .stabilize
            systems.sensors.clear(); systems.shots = []; systems.selected = nil
        case .jump(let date):
            guard date.seconds.isFinite, (2000...3000).contains(2000 + date.centuries * 100) else { return .refused("That date is outside the planets' tables.") }
            guard transfer == nil, !isBurningNode else { return .refused("The clock cannot jump during a transfer or a burn.") }
            plan(nil)
            setClock(date)
            holdAtBerth()
            requestedWarp = 1
            systems.sensors.clear(); systems.shots = []; systems.selected = nil
        case .newFlight(let rules):
            setTime(.campaignStart)
            fleet = nil; lastVoyage = nil
            place(at: .earth, altitude: 412, refuel: true)
            setTarget(.moon)
            requestedWarp = 1; isPaused = false
            setRules(rules)
        case .rules(let rules):
            guard rules != systems.rules else { break }
            if rules.hasSystems, full { systems.rules = rules } else { setRules(rules) }
        case .radiators(let share):
            guard full else { return .refused("Radiators stay out in Free Flight.") }
            guard share.isFinite else { return .refused("That radiator setting is not a number.") }
            guard transfer == nil || share >= 1 else { return .refused("The torch transfer needs the radiators out.") }
            moveRadiators(share.clamped(0, 1))
        case .radar(let on), .lidar(let on):
            guard full else { return .refused("Sensors are not used in Free Flight.") }
            guard !on || systems.damage.sensorFactor > 0 else { return .refused("Avionics are out of action.") }
            if case .radar = command { systems.sensors.radarOn = on } else { systems.sensors.lidarOn = on }
        case .track(let id):
            guard id == nil || systems.tracks.contains(where: { $0.id == id }) else { return .refused("That contact is no longer tracked.") }
            systems.selected = id
            if id == nil, hold == .contact { hold = .stabilize }
        case .fire(let mount): return fire(mount)
        case .launchDrone:
            guard full else { return .refused("Target drones need Full Systems.") }
            guard ship.reference != .sol || ship.local.velocity.length > 1 else { return .refused("There is no orbit to launch into.") }
            // Room for four. The oldest leaves first.
            let old = systems.contacts.filter { $0.kind == .targetDrone }
            if old.count >= 4 { remove(old[0].id) }
            systems.drones += 1
            systems.contacts.append(Traffic.drone(number: systems.drones, ship: ship.local, reference: ship.reference, at: time))
        case .isolate(let c, let sealed):
            guard full else { return .refused("Compartments are not used in Free Flight.") }
            guard systems.damage[c].isIsolated != sealed else { break }
            systems.damage[c].isIsolated = sealed
            refreshPerformance()
            emit(.compartmentSealed(c, sealed))
        case .repair(let c):
            guard full else { return .refused("There is no damage in Free Flight.") }
            if let c {
                guard systems.damage[c].integrity < 1 else { return .refused("\(c.title) needs no repair.") }
                guard systems.damage.spares > 0 else { return .refused("No spares left. Refuel to restock.") }
            }
            systems.damage.repairing = c
        case .damageDrill:
            guard full else { return .refused("Damage drills need Full Systems.") }
            let a = systems.roll() * 2 * .pi, z = systems.roll() * 2 - 1, w = (1 - z * z).squareRoot()
            strike(ImpactReport(energy: 1.5e9, direction: Vec3(cos(a) * w, sin(a) * w, z), kind: .kinetic), direction: Vec3(cos(a) * w, sin(a) * w, z))
        }
        return .applied
    }

    /// Why a command cannot run beside the voyage or the docking that is under way.
    private func conflict(_ command: ShipCommand) -> String? {
        guard voyage != nil || docking != nil else { return nil }
        let guided = docking?.isGuided == true
        switch command {
        case .throttle(let t) where t > 0:
            return isDocked ? "Undock first." : voyage != nil ? "The flight computer has the drive. Cancel the voyage to take over." : guided ? "Docking assist has the ship. Switch it off to take over." : nil
        case .hold: return isDocked ? "The latches hold the ship." : voyage != nil ? "The flight computer is steering. Cancel the voyage to take over." : guided ? "Docking assist is steering." : nil
        case .plan(let n): return n != nil && voyage != nil ? "A voyage is under way. Cancel it to plan a burn." : nil
        case .executeNode, .transfer, .hover(true), .land, .takeOff, .ascend:
            return isDocked ? "Undock first." : voyage != nil ? "A voyage is under way. Cancel it first." : guided ? "Docking assist has the ship. Switch it off first." : nil
        case .jump: return voyage != nil ? "The clock cannot jump during a voyage. Skip ahead instead." : guided ? "The clock cannot jump while docking." : nil
        default: return nil
        }
    }

    // MARK: Systems

    private func setRules(_ rules: FlightRules) {
        systems = FlightSystems()
        systems.rules = rules
        warnedHot = false
        if hold == .contact { hold = .stabilize }
        refreshPerformance()
        guard rules.hasSystems else { return }
        systems.contacts = Traffic.standard(at: time)
        systems.drones = 1
        systems.contacts.append(Traffic.drone(number: 1, ship: ship.local, reference: ship.reference, at: time))
    }

    private func moveRadiators(_ share: Double) {
        guard share != systems.thermal.command else { return }
        emit(.radiatorsMoving(out: share > systems.thermal.command))
        systems.thermal.command = share
    }

    private func remove(_ id: UUID) {
        systems.contacts.removeAll { $0.id == id }
        systems.sensors.forget(id)
        systems.shots.removeAll { $0.target == id }
        if systems.selected == id { systems.selected = nil; if hold == .contact { hold = .stabilize } }
    }

    func refreshPerformance() {
        let before = performance.maxThrust
        performance = systems.performance(of: specification)
        if performance.maxThrust <= 0, executeNodeArmed, !isBurningNode { plan(nil); hold = .stabilize }
        if voyage != nil, performance.maxThrust <= specification.maxThrust * 0.1 { endVoyage(.voyageAborted) }
        guard performance.maxThrust != before, let t = transfer else { return }
        // The flight plan assumed more thrust. Plan the rest again, or give up when little is left.
        guard performance.maxThrust > specification.maxThrust * 0.1 else { abortTransfer(); return }
        guard t.phase == .cruise, abs(performance.maxThrust / before - 1) > 0.02 else { return }
        var next = TorchTransfer.plan(from: shipState.position, target: t.target, at: time, ship: performance, propellant: ship.propellant)
        next.phase = .cruise
        transfer = next
    }

    /// Lets a hit in ship axes do its damage.
    func strike(_ hit: ImpactReport, direction: Vec3) {
        var hit = hit
        if hit.roll == nil { hit.roll = systems.roll() }
        for (c, now) in systems.damage.absorb(hit, direction: direction, roll: hit.roll!) { emit(.compartmentDamaged(c, now)) }
        systems.pendingHeat += hit.energy * 0.3
        refreshPerformance()
    }

    /// Why a mount cannot fire at the selected contact now, or nil when it can.
    public func fireProblem(_ id: String) -> String? {
        guard systems.rules.hasSystems else { return "Weapons are not used in Free Flight." }
        guard let mount = WeaponMount.stagedMounts.first(where: { $0.id == id }) else { return "There is no such mount." }
        guard let track = systems.selectedTrack else { return "Select a contact first." }
        guard track.classification == .hostile else { return "Only target drones may be fired on." }
        guard systems.damage[mount.compartment].performance > 0.2 else { return "The \(id) mount is out of action." }
        guard systems.thermal.state != .shutdown else { return "Weapons are off until the ship cools." }
        if let t = systems.ready[id], t > time { return "The \(id) mount is ready in \(Readout.duration((t - time).rounded(.up)))." }
        let d = track.state.position - shipState.position
        guard d.length < mount.reach else { return "Out of range. The \(id) mount reaches \(Readout.distance(mount.reach))." }
        guard ship.attitude.act(mount.boresight).dot(d.normalizedOrZero) > cos(mount.arc) else { return mount.arc < 0.2 ? "Point the nose at the contact first." : "The contact is outside the firing arc." }
        guard SensorSuite.occluder(from: shipState.position, to: track.state.position, bodies: ephemeris) == nil else { return "Something is in the way." }
        return nil
    }

    private func fire(_ id: String) -> CommandOutcome {
        if let why = fireProblem(id) { return .refused(why) }
        guard let mount = WeaponMount.stagedMounts.first(where: { $0.id == id }), let track = systems.selectedTrack,
              let solution = BallisticResolver(targetRadius: 0.05).solution(mount: mount, shooter: shipState, track: track) else { return .refused("No firing solution.") }
        let range = (track.state.position - shipState.position).length
        systems.shots.append(Shot(mount: id, kind: mount.kind, target: track.id, arrival: time + solution.flightTime, energy: mount.delivered(at: range), direction: solution.aim, probability: solution.hitProbability))
        systems.ready[id] = time + mount.cooldown
        systems.pendingHeat += mount.wasteHeat
        if mount.kind == .railgun {
            // The shell leaves with twice its energy divided by its speed as momentum.
            let push = 2 * mount.energy / (mount.muzzleVelocity * 1000) / (specification.dryMass + ship.propellant) / 1000
            ship.local.velocity -= solution.aim * push
        }
        emit(.shotFired(mount.kind))
        return .applied
    }

    private func settleShots() {
        guard systems.shots.contains(where: { $0.arrival <= time }) else { return }
        let landed = systems.shots.filter { $0.arrival <= time }
        systems.shots.removeAll { $0.arrival <= time }
        for shot in landed {
            guard let i = systems.contacts.firstIndex(where: { $0.id == shot.target }) else { continue }
            guard systems.roll() < shot.probability else { emit(.shotMissed(shot.target)); continue }
            let was = systems.contacts[i].isDisabled
            // Drones are lightly built, so they take four times the damage that ISV Meridian would.
            systems.contacts[i].receive(ImpactReport(energy: shot.energy * 4, direction: shot.direction, kind: shot.kind, roll: systems.roll()))
            emit(.shotHit(shot.target))
            if !was, systems.contacts[i].isDisabled { emit(.contactDisabled(shot.target)) }
        }
    }

    /// Heat, leaks and the drive limit over one physics step.
    private func stepThermal(seconds h: Double, throttle: Double) {
        let position = shipState.position, au = position.length / Astro.au, sun = ship.attitude.inverse.act((-position).normalizedOrZero)
        ship.radiatorTemperature = systems.thermal.step(temperature: ship.radiatorTemperature, throttle: throttle, sensorHeat: systems.sensors.heat * systems.damage.sensorFactor, extraHeat: systems.pendingHeat,
                                                        solarFlux: 1361 / max(au * au, 1e-6), sunDirection: sun, seconds: h, ship: performance, damage: systems.damage)
        systems.pendingHeat = 0
        let load = radiatorLoad, was = systems.thermal.state
        if let now = systems.thermal.judge(load: load) {
            switch now {
            case .nominal: emit(.heatRestored)
            case .warning: if was == .nominal { emit(.thermalWarning) }
            case .critical: emit(.thermalCritical)
            case .shutdown:
                emit(.heatShutdown)
                if transfer != nil { abortTransfer() }
                if voyage != nil { endVoyage(.voyageAborted) }
                ship.throttle = 0
            }
        }
        if load > 1.02 {
            // Past the limit the coolant boils and the panels start to fail.
            for c in Compartment.radiators { if let now = systems.damage.strain(c, by: min(0.05, (load - 1) * 0.01 * h)) { emit(.compartmentDamaged(c, now)) } }
        }
        if !systems.damage.isPristine {
            systems.damage.coolant = max(0, systems.damage.coolant - systems.damage.coolantLeakRate * h)
            ship.propellant = max(0, ship.propellant - systems.damage.leakRate * h)
        }
        refreshPerformance()
    }

    /// Repairs, shots and sensors, once for each call to advance.
    private func stepSystems(since start: SimulationTime) {
        guard systems.rules.hasSystems else { return }
        if let c = systems.damage.work(seconds: time - start) {
            emit(systems.damage[c].integrity >= 1 ? .compartmentRepaired(c) : .sparesEmpty)
        }
        refreshPerformance()
        settleShots()
        let events = systems.sensors.step(to: time, since: start, observer: shipState, contacts: systems.contacts, bodies: ephemeris, sensitivity: systems.damage.sensorFactor, delayed: systems.rules == .hardcore)
        events.forEach(emit)
        if let id = systems.selected, !systems.tracks.contains(where: { $0.id == id }) { systems.selected = nil; if hold == .contact { hold = .stabilize } }
    }

    /// Share of full throttle that heat allows now.
    public var throttleLimit: Double { systems.rules.hasSystems ? systems.thermal.throttleLimit(load: radiatorLoad) : 1 }
    /// Thrust the drive gives now, as a share of an undamaged ship at full throttle.
    public var driveThrottle: Double { min(ship.throttle, throttleLimit) * performance.maxThrust / specification.maxThrust }
    /// Infrared watts as seen from a heliocentric point.
    public func infraredSignature(from point: Vec3) -> Double {
        systems.thermal.signature(ship: performance, throttle: min(ship.throttle, throttleLimit), towards: ship.attitude.inverse.act((point - shipState.position).normalizedOrZero))
    }
    /// The brightest side, which sets how far away the ship can be found.
    public var infraredSignature: Double { systems.thermal.signature(ship: performance, throttle: min(ship.throttle, throttleLimit), towards: Vec3(0, 0, 1)) }

    // MARK: Direct control

    public func setThrottle(_ t: Double) { ship.throttle = ship.propellant > 0 ? t.clamped(0, 1) : 0 }

    public func setTarget(_ id: BodyID) {
        guard id != target else { return }
        target = id
        emit(.targetChanged(id))
    }

    public func plan(_ new: ManeuverNode?) {
        node = new
        nodeRemaining = nil; isBurningNode = false; executeNodeArmed = false
        if new != nil { emit(.nodePlanned) }
    }

    /// Hands the planned burn to the autopilot, which turns, waits and burns.
    public func executeNode() {
        guard node != nil else { return }
        abortTransfer()
        executeNodeArmed = true
        hold = .node
    }

    public func beginTransfer(to id: BodyID) {
        guard id != ship.reference || Catalog.body(id).parent == nil else { return }
        plan(nil)
        setTarget(id)
        transfer = TorchTransfer.plan(from: shipState.position, target: id, at: time, ship: specification, propellant: ship.propellant)
        emit(.transferStarted(id))
    }

    public func abortTransfer() {
        guard transfer != nil else { return }
        transfer = nil
        ship.throttle = 0
        hold = .stabilize
        emit(.transferAborted)
    }

    /// Puts the ship straight into a circular orbit. Used for mission starts and for the hull safeguard.
    public func place(at id: BodyID, altitude: Double, refuel: Bool = false) {
        let propellant = refuel ? specification.propellantCapacity : ship.propellant
        ship = Simulation.parked(at: id, altitude: altitude, ephemeris: ephemeris, propellant: propellant)
        transfer = nil; voyage = nil; docking = nil
        surface = SurfaceState(); liftOutput = .zero
        plan(nil)
        hold = .stabilize
    }
    func clearContacts() { systems.sensors.clear(); systems.shots = []; systems.selected = nil }

    public func refuel() { ship.propellant = specification.propellantCapacity; surface.gearHealth = 1 }
    public func setAttitude(_ q: simd_quatd) { ship.attitude = q.normalized; ship.angularVelocity = .zero }

    public func setTime(_ t: SimulationTime) { time = t; ephemeris = EphemerisSnapshot(time: t) }

    public func drainEvents() -> [SimulationEvent] { defer { pendingEvents.removeAll() }; return pendingEvents }

    public func restore(_ save: SavedFlight) {
        setTime(save.time)
        ship = save.ship
        target = save.target
        // A 1.0.0 save has no systems. It carries on as the Free Flight it was.
        systems = save.systems ?? FlightSystems()
        surface = save.surface ?? SurfaceState(); liftOutput = .zero
        input = FlightInput(); queue = CommandQueue()
        transfer = nil
        voyage = save.voyage; docking = save.docking; fleet = save.fleet; lastVoyage = nil
        perturbations = save.perturbations ?? .none
        plan(nil)
        if hold == .contact { hold = .stabilize }
        refreshPerformance()
        pendingEvents.removeAll()
    }
    public var saved: SavedFlight { SavedFlight(time: time, ship: ship, target: target, systems: systems, surface: surface == SurfaceState() ? nil : surface, voyage: voyage, docking: docking, fleet: fleet, perturbations: usedPerturbations) }
    private var usedPerturbations: Perturbations? { perturbations == .none ? nil : perturbations }

    public var snapshot: SimulationSnapshot {
        SimulationSnapshot(time: time, ship: ship, target: target, systems: systems, input: input, hold: hold, node: node, transfer: transfer, isBurningNode: isBurningNode, executeNodeArmed: executeNodeArmed,
                           requestedWarp: requestedWarp, effectiveWarp: effectiveWarp, isPaused: isPaused, nodeRemaining: nodeRemaining, warnedHot: warnedHot, surface: surface == SurfaceState() ? nil : surface, voyage: voyage, docking: docking, fleet: fleet, perturbations: usedPerturbations)
    }
    public convenience init(snapshot s: SimulationSnapshot, specification: ShipSpecification = .init()) {
        self.init(time: s.time, specification: specification)
        ship = s.ship; target = s.target; systems = s.systems; input = s.input; hold = s.hold; node = s.node; transfer = s.transfer
        isBurningNode = s.isBurningNode; executeNodeArmed = s.executeNodeArmed; requestedWarp = s.requestedWarp; effectiveWarp = s.effectiveWarp; isPaused = s.isPaused
        nodeRemaining = s.nodeRemaining; warnedHot = s.warnedHot
        surface = s.surface ?? SurfaceState()
        voyage = s.voyage; docking = s.docking; fleet = s.fleet
        perturbations = s.perturbations ?? .none
        // An observer does not run inside an initializer.
        shipField = ForceField(perturbations, perturbations.ship)
        performance = systems.performance(of: specification)
    }

    // MARK: Readouts

    /// Heliocentric ship state.
    public var shipState: StateVector { ephemeris[ship.reference] + ship.local }
    public var orbit: OrbitalElements { OrbitalElements(state: ship.local, mu: Catalog.body(ship.reference).mu) }
    public var altitude: Double { ship.local.position.length - Catalog.body(ship.reference).radius }
    public var deltaVRemaining: Double { specification.deltaV(propellant: ship.propellant) }
    public var radiatorLoad: Double { ThermalModel.load(temperature: ship.radiatorTemperature, ship: specification) }

    /// The ship's state at a planned node, by two-body motion.
    public func stateAtNode(_ n: ManeuverNode) -> StateVector {
        Kepler.propagate(ship.local, mu: Catalog.body(ship.reference).mu, seconds: max(0, n.time - time))
    }
    /// The ship at a later time in the full field, bulges and sunlight included. Long waits follow the slow turn of the orbit instead of every step.
    public func coasted(to t: SimulationTime) -> StateVector {
        let wait = t - time
        guard perturbations.isActive, wait > 0 else { return Kepler.propagate(ship.local, mu: Catalog.body(ship.reference).mu, seconds: max(0, wait)) }
        let el = orbit
        if el.isBound, wait > 4 * el.period { return carried(ship.local, seconds: wait) }
        let end = NBody.fly(FreeBody(local: ship.local, reference: ship.reference), from: time, to: t, fineness: 0.03, skySteps: 4, field: shipField)
        return end.reference == ship.reference ? end.local : Kepler.propagate(ship.local, mu: Catalog.body(ship.reference).mu, seconds: wait)
    }
    /// A state around the ship's reference body, moved along its orbit with the slow turn of the bulge.
    func carried(_ s: StateVector, seconds t: Double) -> StateVector {
        guard perturbations.oblateness, let drift = OrbitDrift(s, around: ship.reference) else { return Kepler.propagate(s, mu: Catalog.body(ship.reference).mu, seconds: t) }
        return drift.carry(s, seconds: t)
    }
    /// What the bulge and sunlight do to the ship now.
    public var perturbationReadout: PerturbationReadout { PerturbationReadout(ship.local, around: ship.reference, craft: perturbations.ship, in: ephemeris) }

    public func orbitAfterNode(_ n: ManeuverNode) -> OrbitalElements {
        var s = stateAtNode(n)
        s.velocity += n.vector(in: s)
        return OrbitalElements(state: s, mu: Catalog.body(ship.reference).mu)
    }

    // MARK: Stepping

    /// Advances by a slice of real time. The simulated time is that slice multiplied by the safe warp.
    public func step(realSeconds: Double) {
        applyQueue()
        if let r = recording, r.finalDigest == nil {
            // A full recording closes itself and stays valid.
            if r.frames.count < FlightRecording.frameLimit { recording!.frames.append(realSeconds) } else { recording!.finalDigest = snapshot.digest }
        }
        guard !isPaused, realSeconds > 0 else { return }
        let real = min(realSeconds, 0.1)
        let safe = safeWarp(frame: real), warp = min(requestedWarp, safe)
        if warp < requestedWarp * 0.999, effectiveWarp > warp * 1.5 { emit(.warpLimited(warp)) }
        effectiveWarp = warp
        advance(by: real * warp)
    }

    /// Highest warp that still resolves the local gravity, a running burn, and the next event.
    public func safeWarp(frame: Double) -> Double {
        if isDocked { return docking!.phase == .hard ? .infinity : 1 }
        if let near = surfaceWarp(frame: frame) { return near }
        let r = ship.local.position.length, mu = Catalog.body(ship.reference).mu
        let dynamical = sqrt(r * r * r / mu)
        var limit = 0.2 * dynamical / frame
        if let t = transfer {
            let left = max(t.arrival - time, 1)
            limit = t.phase == .cruise ? min(max(limit, 0.004 * left / frame), 0.01 * left / frame + 5) : min(limit, 0.03 * dynamical / frame)
        } else if ship.throttle > 0 || isBurningNode {
            limit = min(limit, 0.02 * dynamical / frame)
        }
        if let n = node, executeNodeArmed {
            let start = n.time - time - specification.burnTime(forDeltaV: n.deltaV, from: ship.propellant) / 2
            limit = min(limit, isBurningNode ? 50 : max(1, (start - 20) / frame / 12))
        }
        if voyage != nil { limit = min(limit, voyageWarp(frame: frame)) }
        if let near = dockingStep() { limit = min(limit, near < 0.1 ? 5 : near < 0.3 ? 20 : 50) }
        return max(1, limit)
    }

    /// Advances the simulated clock by exactly dt seconds.
    public func advance(by dt: Double) {
        guard dt > 0 else { return }
        let start = time
        var left = dt, guardCount = 0
        while left > 1e-9, guardCount < 4000 {
            guardCount += 1
            left -= substep(limit: left)
        }
        stepProbes(since: start)
        stepSystems(since: start)
        if eva.isActive { EVAPhysics.step(&eva, input: evaInput, dt: min(dt, 0.25)) }
        updateReadings()
        extensions.step(seconds: dt, simulation: self) { self.apply($0) }
    }

    private func apply(_ command: ExtensionCommand) {
        switch command {
        case .setTarget(let id): setTarget(id)
        case .post(let event): emit(event)
        case .applyImpulse(let dv): ship.local.velocity += dv
        case .addHeat(let joules): systems.pendingHeat += max(0, joules)
        case .damage(let hit): if systems.rules.hasSystems { strike(hit, direction: ship.attitude.inverse.act(hit.direction)) }
        case .spawn(let c): if systems.rules.hasSystems { remove(c.id); systems.contacts.append(c) }
        case .remove(let id): remove(id)
        case .command(let c): submit(c, from: .extensions)
        }
    }

    private func substep(limit: Double) -> Double {
        if let used = dockedStep(limit: limit) { return used }
        let guided = guideVoyage()
        if let used = surfaceStep(limit: limit) { return used }
        let mu = Catalog.body(ship.reference).mu, r = ship.local.position.length
        let dynamical = sqrt(r * r * r / mu)
        let powered = ship.throttle > 0 || transfer != nil || executeNodeArmed || !input.isIdle || voyage?.isBurning == true || docking?.isGuided == true
        // Coasting far from other bodies follows the exact conic, so long steps cost nothing.
        let coasting = !powered && limit > 1
        var h = min(limit, coasting ? dynamical * (shipField == nil ? 0.05 : 0.04) : dynamical * 0.01)
        if powered {
            if let t = transfer { h = min(h, max(0.05, 0.004 * (t.arrival - time)), 1200) } else { h = min(h, 10) }
            // Folded radiators heat up in seconds, so the balance is worked out in small steps.
            if systems.rules.hasSystems, systems.thermal.deployment < 0.99, ship.throttle > 0 { h = min(h, 0.5) }
        }
        if let n = node, executeNodeArmed, !isBurningNode {
            let start = n.time - time - specification.burnTime(forDeltaV: n.deltaV, from: ship.propellant) / 2
            if start > 0.02 { h = min(h, start) } else { startBurn(n) }
        }
        if let guided { h = min(h, guided) }
        if let near = dockingStep() { h = min(h, near) }
        h = max(min(h, limit), min(limit, 1e-3))

        steer(seconds: h)
        let thrust = thrustAcceleration(seconds: h)
        integrate(thrust, seconds: h, coasting: coasting)

        finishStep(seconds: h)
        if voyage != nil { trackPass() }
        if docking != nil { checkContact() }
        protectHull()
        return h
    }

    /// Heat, clock and frame at the end of a step.
    func finishStep(seconds h: Double) {
        if systems.rules.hasSystems { stepThermal(seconds: h, throttle: usedThrottle) } else {
            ship.radiatorTemperature = ThermalModel.step(temperature: ship.radiatorTemperature, throttle: ship.throttle, seconds: h, ship: specification)
            if radiatorLoad > 0.95, !warnedHot { warnedHot = true; emit(.radiatorOverheat) } else if radiatorLoad < 0.8 { warnedHot = false }
        }
        time = time + h
        ephemeris = EphemerisSnapshot(time: time)
        updateReference()
    }

    private func startBurn(_ n: ManeuverNode) {
        isBurningNode = true
        // The vector is fixed at the node, so the burn does not chase the turning prograde direction.
        nodeRemaining = n.vector(in: stateAtNode(n))
        emit(.nodeBurnStarted)
    }

    func gravity(at local: Vec3, bodies: [StateVector], reference: Int) -> Vec3 {
        let r = local.length
        var g = -Catalog.bodies[reference].mu / (r * r * r) * local
        let origin = bodies[reference].position, point = origin + local
        for (i, body) in Catalog.pulls.enumerated() where i != reference {
            let d = bodies[i].position - point, e = bodies[i].position - origin
            let dl = max(d.length, body.radius * 0.5), el = e.length
            g += body.mu * (d / (dl * dl * dl) - e / (el * el * el))
        }
        if let field = shipField {
            g += field.acceleration(at: local, bodies: bodies, reference: reference)
            // Stations keep round orbits, so beside one only the difference of the bulge's pull is felt.
            if field.oblateness { for s in Station.table where s.body == ship.reference { let p = s.local(at: time).position; if (p - local).length < 50 { g -= field.bulges(at: p, bodies: bodies, reference: reference) } } }
        }
        return g
    }

    /// Fourth-order step of the n-body field. The reference body's own motion is removed, so small orbits keep their precision.
    func integrate(_ thrust: Vec3, seconds h: Double, coasting: Bool) {
        let ref = Catalog.position(of: ship.reference), s = ship.local
        if coasting, h > 1, tidalRatio(ref) < 1e-6, shipField?.matters(at: s.position, bodies: ephemeris.states, reference: ref) != true {
            ship.local = Kepler.propagate(s, mu: Catalog.bodies[ref].mu, seconds: h)
            return
        }
        let start = ephemeris.states, middle = ephemeris.advanced(by: h / 2), end = ephemeris.advanced(by: h)
        func a(_ p: Vec3, _ b: [StateVector]) -> Vec3 { gravity(at: p, bodies: b, reference: ref) + thrust }
        let k1v = a(s.position, start), k1p = s.velocity
        let k2v = a(s.position + k1p * h / 2, middle), k2p = s.velocity + k1v * h / 2
        let k3v = a(s.position + k2p * h / 2, middle), k3p = s.velocity + k2v * h / 2
        let k4v = a(s.position + k3p * h, end), k4p = s.velocity + k3v * h
        ship.local.position = s.position + h / 6 * (k1p + 2 * k2p + 2 * k3p + k4p)
        ship.local.velocity = s.velocity + h / 6 * (k1v + 2 * k2v + 2 * k3v + k4v)
    }

    /// Strongest outside tide compared with the reference body's pull.
    private func tidalRatio(_ ref: Int) -> Double {
        let r = ship.local.position.length, own = Catalog.bodies[ref].mu / (r * r)
        let point = ephemeris.states[ref].position + ship.local.position
        var worst = 0.0
        for (i, body) in Catalog.pulls.enumerated() where i != ref {
            let near = min((ephemeris.states[i].position - point).length, (ephemeris.states[i].position - ephemeris.states[ref].position).length)
            // The Sun is the frame of its own planets, so only their direct pull matters there.
            worst = max(worst, ref == 0 ? body.mu / (near * near) : 2 * body.mu * r / (near * near * near))
        }
        return worst / own
    }

    private func updateReference() {
        let position = shipState.position, dominant = ephemeris.dominantBody(at: position)
        guard dominant != ship.reference else { return }
        // A small margin stops the frame from flickering at the boundary.
        if Catalog.body(dominant).id == Catalog.body(ship.reference).parent {
            let soi = Ephemeris.sphereOfInfluence[Catalog.position(of: ship.reference)]
            if ship.local.position.length < soi * 1.02 { return }
        }
        ship.local = shipState - ephemeris[dominant]
        ship.reference = dominant
        emit(.enteredSphere(dominant))
    }

    private func protectHull() {
        let body = Catalog.body(ship.reference)
        guard altitude < body.radius * 0.002 else { return }
        place(at: body.id, altitude: body.radius * 0.1)
        requestedWarp = 1
        emit(.safeOrbitRestored(body.id))
    }

    // MARK: Attitude

    private func holdDirection() -> Vec3? {
        let f = ManeuverNode.frame(ship.local)
        switch hold {
        case .free, .stabilize: return nil
        case .prograde: return f.prograde
        case .retrograde: return -f.prograde
        case .normal: return f.normal
        case .antinormal: return -f.normal
        case .radialOut: return f.radial
        case .radialIn: return -f.radial
        case .target: return (ephemeris[target].position - shipState.position).normalizedOrZero
        case .contact: return systems.selectedTrack.map { ($0.state.position - shipState.position).normalizedOrZero }
        case .node: return (nodeRemaining ?? node.map { $0.vector(in: stateAtNode($0)) })?.normalizedOrZero
        }
    }

    func steer(seconds h: Double) {
        if docking?.isGuided == true { rotationActivity = .zero; steerToBerth(seconds: h); return }
        var wanted = holdDirection()
        if voyage != nil, let heading = voyageHeading() { wanted = heading }
        if let t = transfer { wanted = transferDirection(t, seconds: h) }
        rotationActivity = .zero
        let limit = performance.angularAcceleration, uneven = systems.rules.hasSystems ? systems.damage.turnImbalance : .zero
        if let wanted, wanted.length > 0.5, input.rotation == .zero {
            if h > 2 {
                // One step is longer than a full turn takes, so the ship simply arrives on the new heading.
                let turn = simd_quatd(from: ship.forward, to: wanted)
                ship.attitude = (abs(turn.angle.isNaN ? .pi : turn.angle) > 3.13 ? .looking(along: wanted, up: ship.attitude.act(Vec3(0, 0, 1))) : turn * ship.attitude).normalized
                ship.angularVelocity = .zero
                return
            }
            let local = ship.attitude.inverse.act(wanted), axis = Vec3(1, 0, 0).cross(local)
            let angle = atan2(axis.length, local.x)
            let direction = axis.length > 1e-9 ? axis.normalizedOrZero : Vec3(0, 0, 1)
            // Approach speed that can still be stopped with the available torque.
            let speed = min(performance.maxSlewRate, sqrt(2 * 0.6 * limit * angle), angle * 1.6)
            turn(towards: direction * speed, seconds: h, limit: limit)
        } else if input.rotation != .zero {
            // Lost thrusters push the turn off its axis.
            let demand = (input.rotation + uneven * input.rotation.length) * limit
            ship.angularVelocity += demand * h
            rotationActivity = input.rotation
            let rate = ship.angularVelocity.length
            if hold != .free, rate > 0.6 { ship.angularVelocity *= 0.6 / rate }
        } else if hold != .free {
            turn(towards: .zero, seconds: h, limit: limit)
        }
        if input.rotation == .zero, uneven != .zero { ship.angularVelocity += uneven * (limit * min(h, 0.1) * rotationActivity.length) }
        let rate = ship.angularVelocity.length
        if rate > 1e-9 { ship.attitude = (ship.attitude * simd_quatd(angle: rate * h, axis: ship.angularVelocity / rate)).normalized }
    }

    func turn(towards rate: Vec3, seconds h: Double, limit: Double) {
        let change = rate - ship.angularVelocity, most = limit * h, size = change.length
        ship.angularVelocity = size <= most ? rate : ship.angularVelocity + change / size * most
        if size > 0.004 { rotationActivity = change / size * min(1, size / most) }
    }

    // MARK: Thrust

    private func transferDirection(_ t: TorchTransfer, seconds h: Double) -> Vec3? {
        let want = transferCommand(t)
        return want.length > 1e-12 ? want.normalizedOrZero : nil
    }

    private func transferCommand(_ t: TorchTransfer) -> Vec3 {
        switch t.phase {
        case .departure:
            return ship.local.velocity.normalizedOrZero * performance.acceleration(propellant: ship.propellant)
        case .cruise:
            // The well being left was already climbed out of, so only the Sun and the target are steered against.
            let g = gravity(at: ship.local.position, bodies: ephemeris.states, reference: Catalog.position(of: ship.reference))
            return t.command(state: shipState, gravity: g + frameAcceleration(), at: time)
        case .insertion:
            let body = ephemeris[t.target], rel = shipState - body
            let out = rel.position.normalizedOrZero, h = rel.position.cross(rel.velocity)
            let along = (h.length > 1e-6 ? h.normalizedOrZero : Vec3(0, 0, 1)).cross(out)
            return along * sqrt(Catalog.body(t.target).mu / rel.position.length) - rel.velocity
        }
    }

    /// How the reference body itself falls around its parents.
    private func frameAcceleration() -> Vec3 {
        var id = ship.reference, total = Vec3.zero
        while let parent = Catalog.body(id).parent {
            let d = ephemeris[id].position - ephemeris[parent].position, r = d.length
            total -= Catalog.body(parent).mu / (r * r * r) * d
            id = parent
        }
        return total
    }

    private func updateTransferPhase() {
        guard var t = transfer else { return }
        let before = t.phase
        switch t.phase {
        case .departure:
            let a = performance.acceleration(propellant: ship.propellant), mu = Catalog.body(ship.reference).mu
            let r = ship.local.position.length, energy = ship.local.velocity.lengthSquared / 2 - mu / r
            if ship.reference == .sol || mu / (r * r) < 0.12 * a && energy > 0 {
                t = TorchTransfer.plan(from: shipState.position, target: t.target, at: time, ship: performance, propellant: ship.propellant)
                t.phase = .cruise
            }
        case .cruise:
            if t.arrival - time < 30 { t.phase = .insertion }
        case .insertion:
            if transferCommand(t).length < 1e-4 {
                transfer = nil
                autopilot(.throttle(0)); autopilot(.hold(.stabilize)); autopilot(.warp(1))
                emit(.transferComplete(t.target))
                return
            }
        }
        transfer = t
        if t.phase != before { emit(.transferPhase(t.phase)) }
    }

    func thrustAcceleration(seconds h: Double) -> Vec3 {
        var total = Vec3.zero
        let mass = specification.dryMass + ship.propellant, most = max(performance.acceleration(propellant: ship.propellant), 1e-12)

        if transfer != nil {
            updateTransferPhase()
            if let t = transfer {
                let want = transferCommand(t), size = want.length, aligned = ship.forward.dot(want.normalizedOrZero) > 0.985
                let needed = t.phase == .insertion ? size / h : size
                ship.throttle = aligned && ship.propellant > 0 ? min(1, needed / most) : 0
            }
        }
        if isBurningNode, let left = nodeRemaining {
            let aligned = ship.forward.dot(left.normalizedOrZero) > 0.99
            ship.throttle = aligned && ship.propellant > 0 ? min(1, left.length / (most * h)) : 0
        }
        if let v = voyage {
            let want = v.isBurning ? voyageThrust(v) ?? .zero : .zero, aligned = ship.forward.dot(want.normalizedOrZero) > 0.985
            ship.throttle = aligned && ship.propellant > 0 ? min(voyageThrottle(v), want.length / (most * h)) : 0
        }
        usedThrottle = min(ship.throttle, throttleLimit)
        if usedThrottle > 0, performance.maxThrust > 0, ship.propellant > 0 {
            let flow = performance.massFlow * usedThrottle, used = min(flow * h, ship.propellant)
            // Exact rocket equation over the step, so the budget adds up at any step length.
            let dv = specification.exhaustVelocity * log(mass / (mass - used))
            total += ship.forward * (dv / h)
            ship.propellant -= used
            if ship.propellant <= 0 {
                ship.propellant = 0; ship.throttle = 0
                emit(.propellantDepleted)
                if transfer != nil { abortTransfer() }
                if voyage != nil { endVoyage(.voyageAborted) }
            }
            if var v = voyage {
                v.spent += dv
                if let left = v.correction {
                    let rest = left - ship.forward * dv
                    v.trimmed += dv
                    v.correction = rest.length < 1e-7 || rest.dot(left) <= 0 ? nil : rest
                    if v.correction == nil { ship.throttle = 0 }
                }
                voyage = v
            }
            if isBurningNode, let left = nodeRemaining {
                let rest = left - ship.forward * dv
                nodeRemaining = rest
                if rest.length < 1e-6 || rest.dot(left) <= 0 { finishBurn() }
            }
        } else if isBurningNode, ship.propellant <= 0 || performance.maxThrust <= 0 { finishBurn() }

        rcsActivity = .zero
        if input.translation != .zero, ship.propellant > 0 {
            let demand = input.translation, share = min(1, demand.length)
            rcsActivity = demand
            total += ship.attitude.act(demand.normalizedOrZero) * (share * performance.rcsThrust / mass / 1000)
            ship.propellant = max(0, ship.propellant - share * performance.rcsThrust / (specification.rcsExhaustVelocity * 1000) * h)
        }
        if let push = dockingCommand(seconds: h), ship.propellant > 0 {
            total += push
            rcsActivity = ship.attitude.inverse.act(push) / (performance.rcsThrust / mass / 1000)
            ship.propellant = max(0, ship.propellant - mass * push.length / specification.rcsExhaustVelocity * h)
        }
        properAcceleration = total.length
        return total
    }

    private func finishBurn() {
        isBurningNode = false; executeNodeArmed = false
        nodeRemaining = nil; node = nil
        autopilot(.throttle(0)); autopilot(.hold(.stabilize))
        emit(.nodeBurnComplete)
    }

    func emit(_ event: SimulationEvent) {
        if pendingEvents.count < 256 { pendingEvents.append(event) }
        extensions.broadcast(event)
    }
}

public struct SavedFlight: Codable, Hashable, Sendable {
    public var time: SimulationTime
    public var ship: ShipState
    public var target: BodyID
    /// Missing in 1.0.0 saves, which open as Free Flight.
    public var systems: FlightSystems?
    /// Only written near the ground. Older versions do not know it.
    public var surface: SurfaceState?
    /// Only written while they are in use, since 1.4.0.
    public var voyage: Voyage?
    public var docking: DockingState?
    public var fleet: ProbeFleet?
    /// Only written while the small forces are in play, since 1.5.0.
    public var perturbations: Perturbations?
    public init(time: SimulationTime, ship: ShipState, target: BodyID, systems: FlightSystems? = nil, surface: SurfaceState? = nil, voyage: Voyage? = nil, docking: DockingState? = nil, fleet: ProbeFleet? = nil, perturbations: Perturbations? = nil) {
        self.time = time; self.ship = ship; self.target = target; self.systems = systems; self.surface = surface; self.voyage = voyage; self.docking = docking; self.fleet = fleet; self.perturbations = perturbations
    }
}
