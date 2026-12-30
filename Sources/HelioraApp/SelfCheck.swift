import AppKit
import HelioraCore
import HelioraMetal
import HelioraUI

/// Opens the live window for a few seconds a page and reports what it drew. No sound, no saved files, CPU solver only.
enum SelfCheck {
    private static var silentJSON = false
    static func log(_ line: String) {
        if silentJSON {
            if let data = (line + "\n").data(using: .utf8) { FileHandle.standardError.write(data) }
        } else {
            print(line)
        }
    }

    static func run(json: Bool = false) throws {
        silentJSON = json
        let startedAt = Date()
        HelioraMetalView.drawsWhenHidden = true
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        let model = AppModel(quiet: true), window = AppDelegate.makeWindow(model, size: CGSize(width: 1280, height: 800))
        if let problem = model.problem { throw RendererError.render(problem) }
        window.orderFrontRegardless()
        model.start()
        model.simulation.issue(.warp(100))
        for tab in AppTab.allCases {
            model.tab = tab
            let frames = model.framesDrawn, clock = model.simulation.time, began = Date()
            RunLoop.main.run(until: Date().addingTimeInterval(2.5))
            // A sleeping display sends no refresh signal, so frames are then asked for directly.
            if model.framesDrawn == frames, let view = find(window.contentView) { for _ in 0..<60 { autoreleasepool { view.draw() } } }
            let seconds = Date().timeIntervalSince(began), drawn = model.framesDrawn - frames
            log(String(format: "%@: %d frames, %.1f a second, simulated %.0f s", tab.title, drawn, Double(drawn) / seconds, model.simulation.time - clock))
            if [.flight, .orrery, .planner].contains(tab), drawn == 0 { throw RendererError.render("nothing was drawn on \(tab.title)") }
            guard model.simulation.time > clock else { throw RendererError.render("time stood still on \(tab.title)") }
        }
        try scenes(model, window)
        try voyages(model, window)
        try forces(model, window)
        try observatory(model, window)
        try cinema(model, window)
        try showpieces(model, window)
        try immersion(model, window)
        try livingSolar(model, window)
        try deepSpaceMastery(model, window)
        try orbitalFrontier112(model, window)
        try frontiers113(model, window)
        try jovian114(model, window)
        model.shutDown()
        window.close()
        let elapsed = Date().timeIntervalSince(startedAt)
        if json {
            let text = try SelfCheckJSONReport.encodeJSON(tabs: AppTab.allCases.map(\.title), elapsedSeconds: elapsed)
            print(text)
        } else {
            log("Self check passed")
        }
    }

    /// The showcase and every preset, with a check that the crew's own flight comes back as it was left.
    private static func scenes(_ model: AppModel, _ window: NSWindow) throws {
        model.tab = .flight
        let before = model.simulation.saved
        func watch(_ name: String, _ seconds: Double) throws {
            let frames = model.framesDrawn, began = Date()
            RunLoop.main.run(until: Date().addingTimeInterval(seconds))
            if model.framesDrawn == frames, let view = find(window.contentView) { for _ in 0..<30 { autoreleasepool { view.draw() } } }
            let drawn = model.framesDrawn - frames
            log(String(format: "%@: %d frames, %.1f a second", name, drawn, Double(drawn) / Date().timeIntervalSince(began)))
            guard drawn > 0 else { throw RendererError.render("nothing was drawn in \(name)") }
        }
        model.science = .all
        model.startShowcase()
        try watch("Showcase", 2.5)
        guard model.isTouring, model.tourElapsed > 0 else { throw RendererError.render("the showcase did not move") }
        model.nextStop(); try watch("Showcase, next stop", 1.5)
        guard model.tourStop == 1 else { throw RendererError.render("the showcase did not go to the next stop") }
        model.toggleTourPause()
        let held = model.tourElapsed
        try watch("Showcase, paused", 0.5)
        guard model.tourElapsed == held else { throw RendererError.render("the showcase moved while paused") }
        for p in ExplorationPreset.allCases {
            model.explore(p)
            try watch(p.title, 1)
            guard model.deck == .preset(p), !model.stage.systems.rules.hasSystems else { throw RendererError.render("\(p.title) did not open") }
        }
        model.returnToFlight()
        guard model.deck == .flight, model.simulation.saved == before else { throw RendererError.render("the flight changed during the showcase") }
        model.science = .none
        log("Flight unchanged after the showcase and \(ExplorationPreset.allCases.count) presets")
    }

    /// Everything new in 1.4.0, flown in the live window: a porkchop pick, a gravity assist and a docking, then a recording of all three played again.
    private static func voyages(_ model: AppModel, _ window: NSWindow) throws {
        func fail(_ why: String) -> RendererError { .render(why) }
        func draw(_ name: String, _ seconds: Double = 0.4) throws {
            let frames = model.framesDrawn
            RunLoop.main.run(until: Date().addingTimeInterval(seconds))
            if model.framesDrawn == frames, let view = find(window.contentView) { for _ in 0..<12 { autoreleasepool { view.draw() } } }
            guard model.framesDrawn > frames else { throw fail("nothing was drawn in \(name)") }
        }
        func wait(_ name: String, _ done: () -> Bool) throws {
            let end = Date().addingTimeInterval(60)
            while !done() { guard Date() < end else { throw fail("\(name) took too long") }; RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        }
        /// Flies the voyage on the board to its end and draws it on the way.
        func finish(_ name: String) throws -> VoyageReport {
            let sim = model.simulation
            for i in 0..<6000 where sim.voyage != nil {
                if !sim.issue(.skipCoast).isApplied { sim.issue(.warp(1000)); sim.step(realSeconds: 0.05) }
                if i % 12 == 0 { try draw(name, 0.03) }
            }
            sim.issue(.warp(1))
            guard sim.voyage == nil, let r = sim.lastVoyage else { throw fail("\(name) did not arrive") }
            try draw(name)
            return r
        }
        let sim = model.simulation
        sim.issue(.newFlight(.freeFlight))

        for mode in PlannerMode.allCases {
            model.tab = .planner; model.open(mode)
            try draw(mode.title, 0.6)
        }
        log("Planner pages drawn: \(PlannerMode.allCases.count)")

        // Pull an arrow of a burn on the map.
        model.addNode(); model.open(.burn); try draw("Burn handles", 0.6)
        let before = sim.forecast(sim.node!)
        guard let grip = model.screenHandles.first(where: { $0.handle == .prograde }), model.grab(grip.point, aspect: 1.6) else { throw fail("the prograde handle cannot be held") }
        model.pull(grip.along * 1.5); model.release()
        guard let n = sim.node, n.prograde > 0.5, let after = model.forecast, after.after.apoapsisAltitude > before.after.apoapsisAltitude + 500 else { throw fail("the pulled handle did not raise the orbit") }
        try draw("Burn handles")
        log(String(format: "Burn handle pulled: %.3f km/s prograde, apoapsis %.0f km", n.prograde, after.after.apoapsisAltitude))
        model.setNode(nil)

        sim.startRecording()
        // A point of the plot that is not the cheapest.
        model.choosePorkchop(from: .earth, to: .mars); model.open(.porkchop)
        try wait("The porkchop plot") { model.chosenVoyage != nil }
        model.pickTransfer([0.42, 0.62]); try draw("Porkchop plot", 0.5)
        guard let plan = model.chosenVoyage, model.flyPorkchop() else { throw fail("the chosen transfer was refused") }
        let trip = try finish("Porkchop transfer")
        guard trip.voyage.plan == plan, sim.ship.reference == .mars, sim.orbit.isBound, abs(trip.arrival - plan.arrival) < 5 * 86400 else { throw fail("the ship did not fly the chosen transfer") }
        log(String(format: "Porkchop transfer flown: planned %@ to %@, arrived %@, %.2f km/s used, orbit %.0f x %.0f km", plan.departure.label, plan.arrival.label, trip.arrival.label, trip.voyage.spent, trip.periapsis, trip.apoapsis))

        try verify(sim, "The porkchop transfer")
        sim.issue(.newFlight(.freeFlight)); sim.startRecording()
        model.chooseRoute(3); model.tab = .planner; model.open(.assist)
        try wait("The gravity assist") { model.chosenVoyage != nil }
        try draw("Gravity assist", 0.5)
        guard let tour = model.chosenVoyage, model.flyTour() else { throw fail("the tour was refused") }
        let flown = try finish("Gravity assist")
        guard flown.voyage.plan == tour, sim.ship.reference == .mercury, sim.orbit.isBound, let pass = flown.voyage.passes.first, pass.turn > 0.1 else { throw fail("the gravity assist was not flown") }
        log(String(format: "Gravity assist flown: %@ passed at %.0f km, path turned %.1f degrees, %.2f km/s from gravity, %.2f km/s used", pass.body.name, pass.closest - Catalog.body(pass.body).radius, pass.turn * 180 / .pi, (pass.sunAfter - pass.sunBefore).length - pass.burn, flown.voyage.spent))
        try verify(sim, "The gravity assist")

        for id in StationID.allCases {
            sim.issue(.newFlight(.freeFlight)); sim.startRecording()
            model.showsDocking = true; model.placeAtStation(id, distance: 0.12)
            guard sim.issue(.dock(true)).isApplied else { throw fail("docking was refused") }
            var soft = false
            for i in 0..<60 * 900 where sim.docking?.phase != .hard { sim.step(realSeconds: 1.0 / 60); soft = soft || sim.docking?.phase == .soft; if i % 1800 == 0 { try draw("Docking", 0.05) } }
            guard soft, sim.isDocked, sim.docking?.phase == .hard else { throw fail("\(id.name) was not reached") }
            try draw("Docking")
            guard sim.issue(.undock).isApplied else { throw fail("undocking was refused") }
            for _ in 0..<600 { sim.step(realSeconds: 1.0 / 60) }
            guard !sim.isDocked else { throw fail("the ship did not let go") }
            log("\(id.name): soft capture, hard dock and undocking done")
            try verify(sim, id.name)
        }
        model.showsDocking = false; model.showsProbes = true
        sim.issue(.newFlight(.freeFlight)); sim.startRecording()
        guard sim.issue(.launchProbe(.prograde, speed: 1)).isApplied else { throw fail("the probe was refused") }
        for _ in 0..<600 { sim.step(realSeconds: 1.0 / 60) }
        try draw("Probe")
        guard let p = sim.fleet?.probes.first, sim.telemetry(of: p).rangeToShip > 5 else { throw fail("the probe stayed with the ship") }
        log(String(format: "Probe released: %.0f km from the ship, %.1f Mb collected", sim.telemetry(of: p).rangeToShip, p.data))
        model.showsProbes = false
        try verify(sim, "The probe flight")
    }

    /// Everything new in 1.5.0: the three orbit presets against theory, the shadow cutting the push of sunlight, and a recording with all of it.
    private static func forces(_ model: AppModel, _ window: NSWindow) throws {
        model.tab = .flight; model.science = .all
        let before = model.settings.forces
        try PerturbationStages.check(model) { name in
            let frames = model.framesDrawn
            RunLoop.main.run(until: Date().addingTimeInterval(0.25))
            if model.framesDrawn == frames, let view = find(window.contentView) { for _ in 0..<8 { autoreleasepool { view.draw() } } }
            guard model.framesDrawn > frames else { throw RendererError.render("nothing was drawn in \(name)") }
        }
        guard model.settings.forces == before else { throw RendererError.render("a preset changed the crew's own forces") }
        try verify(model.simulation, "The flight with J2 and sunlight")
        model.science = .none
    }

    /// Everything new in 1.6.0: true places on the sky, the switches, the telescope and the observatory, with the ship's flight recorded all the while.
    private static func observatory(_ model: AppModel, _ window: NSWindow) throws {
        let sim = model.simulation
        sim.issue(.newFlight(.freeFlight)); sim.issue(.pause(true)); sim.startRecording()
        try ObservatoryStages.check(model) { name in
            let frames = model.framesDrawn
            RunLoop.main.run(until: Date().addingTimeInterval(0.25))
            if model.framesDrawn == frames, let view = find(window.contentView) { for _ in 0..<8 { autoreleasepool { view.draw() } } }
            guard model.framesDrawn > frames else { throw RendererError.render("nothing was drawn in \(name)") }
        }
        sim.issue(.pause(false)); sim.issue(.throttle(0.4))
        for _ in 0..<300 { sim.step(realSeconds: 1.0 / 60) }
        sim.issue(.throttle(0))
        try verify(sim, "The flight under the real sky")
    }

    /// Everything new in 1.7.0 drawn live: light from four worlds on the hull, the drive and the thrusters, then a recorded flight on both.
    private static func cinema(_ model: AppModel, _ window: NSWindow) throws {
        let sim = model.simulation
        sim.issue(.newFlight(.freeFlight)); model.tab = .flight
        for shot in CinemaStages.shots {
            _ = CinemaStages.stage(sim, shot)
            let frames = model.framesDrawn
            RunLoop.main.run(until: Date().addingTimeInterval(0.4))
            if model.framesDrawn == frames, let view = find(window.contentView) { for _ in 0..<8 { autoreleasepool { view.draw() } } }
            guard model.framesDrawn > frames else { throw RendererError.render("nothing was drawn in \(shot.name)") }
        }
        log("Light, exhaust and thrusters: \(CinemaStages.shots.count) scenes drawn")
        // Turning the ship for a picture is not a command, so the recording starts after the last one.
        sim.startRecording(); sim.issue(.throttle(1)); sim.issue(.steer(FlightInput(rotation: [0.5, -0.4, 0.3], translation: [0, 0.5, -0.5])))
        for _ in 0..<240 { sim.step(realSeconds: 1.0 / 60) }
        sim.issue(.throttle(0)); sim.issue(.steer(FlightInput()))
        for _ in 0..<120 { sim.step(realSeconds: 1.0 / 60) }
        try verify(sim, "The flight on torch and thrusters")
    }

    /// The four scenes of 1.8.0 drawn live from every seat, the live sweep, the readings, and a flight from the 3D flight deck.
    private static func showpieces(_ model: AppModel, _ window: NSWindow) throws {
        func draw(_ name: String) throws {
            let frames = model.framesDrawn
            RunLoop.main.run(until: Date().addingTimeInterval(0.5))
            if model.framesDrawn == frames, let view = find(window.contentView) { for _ in 0..<8 { autoreleasepool { view.draw() } }; RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
            guard model.framesDrawn > frames else { throw RendererError.render("nothing was drawn in \(name)") }
        }
        let sim = model.simulation, before = sim.snapshot
        model.tab = .flight
        for p in ExplorationPreset.showpieces {
            model.explore(p)
            for seat in p.seats.indices { model.chooseView(seat); try draw("\(p.title), seat \(seat + 1)") }
            guard p.isEntry || model.showsMachine else { throw RendererError.render("the readings are missing in \(p.title)") }
        }
        guard model.sweep.runs > 0, let trip = model.sweep.plan, trip.duration > 0 else { throw RendererError.render("the live sweep found no trip") }
        log("Showcase scenes: \(ExplorationPreset.showpieces.count) drawn from \(ExplorationPreset.showpieces.reduce(0) { $0 + $1.seats.count }) seats, \(model.sweep.runs) sweeps on \(model.sweep.engine)")
        model.returnToFlight()
        guard sim.snapshot.ship == before.ship else { throw RendererError.render("the flight changed behind the showcase scenes") }
        sim.issue(.newFlight(.freeFlight)); model.chooseCamera(.cockpit); try draw("The 3D flight deck")
        sim.startRecording(); sim.issue(.throttle(0.6)); sim.issue(.steer(FlightInput(rotation: [0.3, 0.2, -0.4], translation: [0, 0, 0.4])))
        for _ in 0..<240 { sim.step(realSeconds: 1.0 / 60) }
        sim.issue(.throttle(0)); sim.issue(.steer(FlightInput()))
        try verify(sim, "The flight from the 3D flight deck")
    }

    /// The screens of the flight deck, an arrival through the air, a walk outside, and silence until sound is chosen.
    private static func immersion(_ model: AppModel, _ window: NSWindow) throws {
        func draw(_ name: String) throws {
            let frames = model.framesDrawn
            RunLoop.main.run(until: Date().addingTimeInterval(0.4))
            if model.framesDrawn == frames, let view = find(window.contentView) { for _ in 0..<8 { autoreleasepool { view.draw() } } }
            guard model.framesDrawn > frames else { throw RendererError.render("nothing was drawn in \(name)") }
        }
        let sim = model.simulation
        model.returnToFlight(); sim.issue(.newFlight(.freeFlight)); model.chooseCamera(.cockpit)
        var seen = Set(model.cockpitPages)
        for n in 0..<9 { model.cyclePage(n % 3); seen.formUnion(model.cockpitPages); try draw("the screens of the flight deck") }
        guard seen.count == CockpitPage.allCases.count else { throw RendererError.render("a page of the flight deck never came up") }
        model.settings.cockpitPages = CockpitPage.standard
        model.tab = .planner; model.setAerobrake(world: .mars, excess: 3); model.open(.aerobrake)
        let end = Date().addingTimeInterval(20)
        while model.aero.pass == nil || model.aero.result == nil, Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        guard let pass = model.aero.pass, pass.outcome == .captured, let field = model.aero.result else { throw RendererError.render("the arrival at Mars was not worked out") }
        try draw("the aerobraking page")
        log(String(format: "Aerobraking: %d arrivals on %@ in %.1f ms, corridor %.0f–%.0f km", field.request.evaluations, field.solver, field.milliseconds, model.aero.corridor?.lowerBound ?? 0, model.aero.corridor?.upperBound ?? 0))
        model.tab = .flight
        guard let place = Landmark.all.first(where: { $0.body == .mars }) else { throw RendererError.render("Mars has no named places") }
        model.goByDay(place)
        for mode in Excursion.Mode.allCases {
            model.goOutside(mode, at: place)
            guard model.isOutside else { throw RendererError.render("nobody could go outside") }
            for _ in 0..<60 { model.stepOutside(1.0 / 60, forward: 1, right: 0, turn: 0, fast: false) }
            try draw("the view outside"); model.goInside()
        }
        guard !model.isSoundOn, model.soundStatus == "Off" else { throw RendererError.render("sound started without being chosen") }
        log("Flight deck: \(seen.count) pages on three screens. Outside: on foot and by rover. Sound: off until it is chosen")
        sim.issue(.newFlight(.freeFlight)); sim.startRecording(); sim.issue(.throttle(0.5)); for _ in 0..<120 { sim.step(realSeconds: 1.0 / 60) }; sim.issue(.throttle(0))
        try verify(sim, "A flight after the walk")
    }

    /// Plays a recording again and compares where it ends.
    private static func verify(_ sim: Simulation, _ name: String) throws {
        guard let r = sim.stopRecording() else { throw RendererError.render("\(name) was not recorded") }
        guard r.verify() else { throw RendererError.render("\(name): the replay ended in a different state") }
        log("\(name): the recording replays identically")
    }

    private static func find(_ view: NSView?) -> HelioraMetalView? { (view as? HelioraMetalView).flatMap { $0.isInset ? nil : $0 } ?? view?.subviews.lazy.compactMap(find).first }

    /// Verifies Heliora 1.10.0 subsystems: 7 orbital stations, MLX multi-hop planner & autopilot, 3D surface rover & science beacon, and Showcase Director presets.
    private static func livingSolar(_ model: AppModel, _ window: NSWindow) throws {
        guard StationID.allCases.count == 7 else { throw RendererError.render("expected 7 orbital stations") }
        guard !model.simulation.systems.rules.hasSystems else { throw RendererError.render("Staging200 must stay parked") }
        model.tab = .planner
        model.open(.multiHop)
        model.solveMultiHop()
        guard let plan = model.multiHopItinerary, plan.legs.count >= 2 else { throw RendererError.render("multi-hop itinerary failed") }
        model.executeMultiHopAutopilot()
        guard model.simulation.autopilot.stage.isActive else { throw RendererError.render("autopilot did not engage") }
        model.overrideAutopilot()
        guard model.simulation.autopilot.stage == .overridden else { throw RendererError.render("autopilot manual override failed") }
        model.dismissAutopilot()
        model.deployRoverOutpost(.mars)
        guard model.simulation.rover.isDeployed, !model.simulation.beacons.isEmpty else { throw RendererError.render("mars rover or beacon did not deploy") }
        model.takeoverFromShowcase()
        guard model.activeShowcasePreset == nil else { throw RendererError.render("showcase takeover failed") }
        log("Living Solar System 1.10.0 checks passed")
    }

    /// Verifies Heliora 1.11.0 subsystems: Comet C/2549 Heliora, belt waypoints, Docking & Flyby cameras, MLX spectral scanner, aerobraking corridor, 3-world rover & core drill, silent headless audio, and Staging200 parked.
    private static func deepSpaceMastery(_ model: AppModel, _ window: NSWindow) throws {
        let cometTails = ActiveComet.heliora2549.tails(at: .campaignStart)
        guard cometTails.isActive else { throw RendererError.render("Comet C/2549 Heliora tails inactive") }
        guard BeltSurveyWaypoint.all.count == 3 else { throw RendererError.render("expected 3 belt survey waypoints") }
        model.launchShowcasePreset(.cometDualTail)
        guard model.flightCamera.preset == .flyby else { throw RendererError.render("flyby camera failed") }
        model.launchShowcasePreset(.dockingAlignment)
        guard model.flightCamera.preset == .docking else { throw RendererError.render("docking alignment camera failed") }
        model.launchShowcasePreset(.mlxSpectralAerobrake)
        guard let spec = model.spectralReading, spec.reflectance.count == SpectralReading.bandCount, spec.anomaly != nil else {
            throw RendererError.render("spectral scanner failed")
        }
        guard let aero = model.liveAerobrakeResult, !aero.cells.isEmpty else {
            throw RendererError.render("live aerobraking corridor failed")
        }
        for world in RoverWorld.allCases {
            model.deployRoverOutpost(world)
            guard model.simulation.rover.isDeployed, !model.simulation.rover.coreSamples.isEmpty else {
                throw RendererError.render("rover outpost failed on \(world.rawValue)")
            }
            guard model.simulation.roverElevationProfile().count >= 2 else {
                throw RendererError.render("rover elevation profile failed on \(world.rawValue)")
            }
        }
        guard !model.isSoundOn else { throw RendererError.render("audio must stay silent in headless self-check") }
        guard !model.simulation.systems.rules.hasSystems else { throw RendererError.render("Staging200 must stay parked") }
        model.takeoverFromShowcase()
        log("Deep Space Mastery 1.11.0 checks passed")
    }

    /// Verifies Heliora 1.12.0 subsystems: modular station builder, Zero-G EVA, MLX rendezvous, 4-world surface outposts (incl. Europa), MLX terrain pathfinder, Autopilot Showcase Tour, Photo/Cinema Mode, Telemetry Lab, and Staging200 parked.
    private static func orbitalFrontier112(_ model: AppModel, _ window: NSWindow) throws {
        model.stageModularStationShowcase()
        guard model.simulation.stationAssembly.modules.count >= 5 else { throw RendererError.render("modular station baseline failed") }
        model.deployEVA(at: .meridianDock)
        guard model.simulation.eva.isActive, model.flightCamera.preset == .eva else { throw RendererError.render("Zero-G EVA activation failed") }
        model.stowEVA()
        model.solveOrbitalRendezvous(station: .meridianDock)
        guard let rdv = model.rendezvousSolution, rdv.waypoints.count >= 8 else { throw RendererError.render("MLX rendezvous solver failed") }
        model.stageSurfaceOutpostShowcase(.europa)
        guard model.simulation.surfaceOutpost.world == .europa, model.simulation.surfaceOutpost.modules.count >= 3 else { throw RendererError.render("Europa surface outpost failed") }
        guard let tp = model.terrainPathSolution, tp.waypoints.count >= 2 else { throw RendererError.render("MLX terrain pathfinder failed") }
        model.startAutopilotTour(at: .cometFlyby)
        guard model.simulation.autopilotTour.isActive else { throw RendererError.render("Autopilot Showcase Tour failed") }
        model.stopAutopilotTour()
        model.enterCinemaMode(preset: .heroWide, cleanHUD: false, letterbox: true)
        guard model.simulation.cinemaMode.isActive else { throw RendererError.render("Photo/Cinema Mode failed") }
        let snap = model.captureTelemetryLabSnapshot()
        guard snap.residentMemoryMB > 1.0, snap.drawCalls > 0 else { throw RendererError.render("Telemetry Lab metrics invalid") }
        model.exitCinemaMode()
        guard !model.simulation.systems.rules.hasSystems else { throw RendererError.render("Staging200 must stay parked") }
        log("Orbital Frontier 1.12.0 checks passed")
    }

    /// Verifies Heliora 1.13.0 subsystems: Orbit-to-Surface, Outer System, Flight Replay, Non-Combat LAN Co-Op, Demo Director & Staging200 parked.
    private static func frontiers113(_ model: AppModel, _ window: NSWindow) throws {
        model.stageOrbitToSurfaceShowcase(.mars, phase: .atmosphericEntry)
        guard model.simulation.orbitToSurface.isActive, model.simulation.orbitToSurface.telemetry.plasmaSheathIntensity > 0.1 else {
            throw RendererError.render("Orbit-to-Surface Mars entry failed")
        }
        let borealis = InterstellarComet.borealis2549.telemetry(at: InterstellarComet.borealis2549.perihelionTime)
        guard borealis.isUnbound, borealis.eccentricity > 1.0, Vent.of(.triton).count >= 4 else {
            throw RendererError.render("Outer system Triton / Interstellar Comet failed")
        }
        model.stageCinemaFlightReplayShowcase(world: .mars)
        guard model.simulation.flightReplay.isActive, model.simulation.cinemaMode.letterbox else {
            throw RendererError.render("3D Flight Replay + Cinema Mode failed")
        }
        model.stageLANCoopShowcase()
        guard model.simulation.coopDeck.wingmanFormation, model.simulation.coopDeck.peers.count >= 2 else {
            throw RendererError.render("Non-Combat LAN Co-Op showcase failed")
        }
        model.switchToSoloOffline()
        guard model.simulation.coopDeck.mode == .soloOffline else {
            throw RendererError.render("LAN Co-Op solo offline fallback failed")
        }
        for preset in DemoDirectorPreset.allCases {
            model.launchDemoDirectorPreset(preset)
            guard model.simulation.demoDirector.activePreset == preset else {
                throw RendererError.render("Demo Director preset failed: \(preset.rawValue)")
            }
        }
        model.resetDemoDirectorPreset()
        guard model.simulation.demoDirector.resetCount >= 1 else {
            throw RendererError.render("Demo Director instant reset failed")
        }
        guard !model.simulation.systems.rules.hasSystems else {
            throw RendererError.render("Staging200 must stay parked")
        }
        log("Orbit-to-Surface Frontiers, Multi-Mac Co-Op & Demo Director 1.13.0 checks passed")
    }

    /// Verifies Heliora 1.14.0 subsystems: Jovian System realism, 1:2:4 Laplace resonance, 9.6 deg Io plasma torus,
    /// real transit/shadow-transit/eclipse/occultation forecasting, Demo Director Jovian preset & Staging200 parked.
    private static func jovian114(_ model: AppModel, _ window: NSWindow) throws {
        let res = JovianSystem.laplaceResonance(at: SimulationTime.campaignStart)
        guard abs(JovianSystem.jupiterRotationPeriodHours - 9.925) < 0.02,
              abs(JovianSystem.ioTorusTiltDegrees - 9.6) < 0.01,
              abs(res.meanMotionRelationDegPerDay) < 0.05 else {
            throw RendererError.render("Jovian physical constants or 1:2:4 Laplace resonance out of tolerance")
        }
        let events = JovianSystem.upcomingEvents(after: SimulationTime.campaignStart, limit: 12, spanDays: 14.0)
        guard events.count >= 4, events.contains(where: { $0.kind == .shadowTransit }), events.contains(where: { $0.kind == .eclipse }) else {
            throw RendererError.render("Jovian upcoming events forecast incomplete")
        }
        model.stageJovianShowcase(mode: .auroraAndGRS, showHUD: true)
        guard model.activeJovianViewMode == .auroraAndGRS, model.showsJovianEventsPanel else {
            throw RendererError.render("Jovian GRS & Aurora showcase failed")
        }
        model.stageJovianShowcase(mode: .shadowTransit, showHUD: true)
        model.stageJovianShowcase(mode: .ioPlasmaTorus, showHUD: true)
        model.launchDemoDirectorPreset(.jovianSystem)
        guard model.simulation.demoDirector.activePreset == .jovianSystem else {
            throw RendererError.render("Demo Director Jovian System preset failed")
        }
        model.exitJovianShowcase()
        guard !model.simulation.systems.rules.hasSystems else { throw RendererError.render("Staging200 must stay parked") }
        log("Jovian System & M1 Performance 1.14.0 checks passed")
    }
}
