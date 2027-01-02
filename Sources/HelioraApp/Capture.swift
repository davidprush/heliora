import AppKit
import HelioraCore
import HelioraMetal
import HelioraUI
import simd

/// Draws the real interface off screen at 2560 by 1600. It uses the CPU solver, plays no sound and saves nothing.
struct Capture {
    let folder: URL, only: String?, extras: Bool

    func run() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        // One place of the showcase, by stop number and share of the stay.
        if let n = Headless.value(after: "--showcase-stop").flatMap(Int.init) {
            let stops = ShowcaseTour.standard.stops
            guard stops.indices.contains(n - 1) else { throw RendererError.render("--showcase-stop runs from 1 to \(stops.count)") }
            let leg = min(max(Headless.value(after: "--leg").flatMap(Int.init) ?? 1, 1), stops[n - 1].legs.count), share = Headless.value(after: "--share").flatMap(Double.init) ?? 0.5, light = CommandLine.arguments.contains("--light")
            try page("showcase-stop-\(n)-\(leg)", dark: !light) { m in m.settings.appearance = light ? .light : .dark; m.holdShowcase(stop: n - 1, leg: leg - 1, share: share) }
            return
        }
        try page("01-solar-system-overview") { m in m.tab = .orrery; m.selected = .saturn }
        if wanted("02-earth-fresnel-closeup") {
            var o = RenderOptions()
            o.atmosphereSteps = 16
            let scene = SceneBuilder().portrait(.earth, size: [2560, 1600], options: o, clock: 40, longitude: -88, latitude: 14, sun: [-0.86, 0.36, -0.42], fill: 0.80, sky: true)
            try Headless.writePNG(try Renderer().image(scene, width: 2560, height: 1600), to: folder.appendingPathComponent("02-earth-fresnel-closeup.png"))
            print("wrote 02-earth-fresnel-closeup.png")
        }
        try page("03-isv-meridian-flight-hud") { m in m.tab = .flight; Capture.stageFlight(m) }
        try page("04-maneuver-planner") { m in m.tab = .planner; m.showPlan(from: .earth, to: .mars) }
        try page("05-settings-dark") { m in m.tab = .settings; m.settings.appearance = .dark }
        try page("06-settings-light", dark: false) { m in m.tab = .settings; m.settings.appearance = .light }
        try milestonePages()
        try simulatorPages()
        try surfacePages()
        try explorePages()
        try voyagePages()
        try perturbationPages()
        try observatoryPages()
        try cinemaPages()
        try immersionPages(); try showpiecePages(); try livingSolarPages(); try deepSpaceMasteryPages(); try orbitalFrontierPhaseAPages(); try surfaceOutpostPhaseBPages(); try orbitalFrontierFinalPages(); try frontiersPhaseAPages(); try frontiersFinalPages(); try jovian114Pages(); try jovian114r2Pages(); try jovian114r3Pages(); try jovian114r4Pages(); try jovian114r5Pages(); try v115Pages(); try v115r2Pages(); try v115r3Pages(); try v115r4Pages(); try v115r5Pages(); try v116b26Pages()
        guard extras else { return }
        try page("07-solar-atlas") { m in m.tab = .atlas; m.selected = .saturn }
        try page("08-ship-engineering") { m in m.tab = .engineering; Capture.stageFlight(m) }
        try page("09-solar-atlas-light", dark: false) { m in m.tab = .atlas }
        try page("10-maneuver-planner-light", dark: false) { m in m.tab = .planner; m.showPlan(from: .earth, to: .jupiter) }
        try page("11-solar-orrery-light", dark: false) { m in m.tab = .orrery; m.selected = .earth }
        try page("12-ship-engineering-light", dark: false) { m in m.tab = .engineering }
        try page("13-flight-start") { m in m.tab = .flight }
    }

    /// The 1.7.0 pages, each in both themes: the Flight Deck where light, exhaust and thrusters show best.
    private func cinemaPages() throws {
        for (i, name) in ["ship-earthshine", "ship-mars-fill", "ship-jupiter-glow", "ship-moonlight", "ship-rcs", "ship-night-drive"].enumerated() {
            guard let shot = CinemaStages.shots.first(where: { $0.name == name }) else { continue }
            for dark in [true, false] {
                try page("v170-0\(i + 1)-flight-deck-\(name)-\(dark ? "dark" : "light")", dark: dark) { m in
                    m.settings.appearance = dark ? .dark : .light; m.tab = .flight; _ = CinemaStages.stage(m.simulation, shot); m.sync()
                }
            }
        }
        for dark in [true, false] {
            try page("v170-07-ship-engineering-\(dark ? "dark" : "light")", dark: dark) { m in m.settings.appearance = dark ? .dark : .light; m.tab = .engineering; _ = CinemaStages.stage(m.simulation, CinemaStages.shots[0]); m.sync() }
        }
    }

    /// The 1.9.0 pages, each in both themes.
    private func immersionPages() throws {
        func both(_ name: String, measured: Bool = false, _ set: @escaping (AppModel) -> Void) throws {
            for dark in [true, false] where wanted("v190-\(name)-\(dark ? "dark" : "light")") {
                try page("v190-\(name)-\(dark ? "dark" : "light")", dark: dark) { m in m.settings.appearance = dark ? .dark : .light; set(m); m.sync(); if measured { try? m.measureMachine(frames: 60) } }
            }
        }
        try both("20-planner-aerobrake-orbit") { m in m.tab = .planner; m.setAerobrake(excess: 3.0); m.open(.aerobrake) }
        try both("21-planner-aerobrake-pass") { m in m.tab = .planner; m.setAerobrake(excess: 3.0); m.chooseAerobrakeSeat(.pass); m.open(.aerobrake) }
        try both("22-planner-aerobrake-titan") { m in m.tab = .planner; m.setAerobrake(world: .titan, excess: 2.4); m.open(.aerobrake) }
        try both("23-planner-grand-tour") { m in m.tab = .planner; m.setSweep(route: SweepRoute.tours[0]); m.open(.sweep) }
        try both("24-planner-gravity-assist") { m in m.tab = .planner; m.open(.assist) }
        // Entries, lights and plumes with their panels, and the pages of the flight deck.
        func scene(_ name: String, _ p: ExplorationPreset, _ seat: Int, at t: Double, _ then: @escaping (AppModel) -> Void = { _ in }) throws { try both(name, measured: true) { m in m.explore(p); m.chooseView(seat); m.holdScene(at: t); for _ in 0..<30 { m.playDeck(1.0 / 60) }; then(m); m.refreshNow() } }
        try scene("01-earth-entry", .entryEarth, 0, at: 78)
        try scene("02-earth-entry-cockpit", .entryEarth, 1, at: 78)
        try scene("03-mars-entry", .entryMars, 0, at: 66)
        try scene("04-titan-entry", .entryTitan, 0, at: 80)
        try scene("05-venus-entry", .entryVenus, 2, at: 50)
        try scene("06-earth-aurora", .auroras, 0, at: 0)
        try scene("07-jupiter-aurora", .auroras, 1, at: 0)
        try scene("08-saturn-aurora", .auroras, 2, at: 0)
        try scene("09-io-plumes", .volcanoes, 0, at: 0)
        try scene("10-enceladus-geysers", .volcanoes, 2, at: 0)
        try scene("11-67p-tails", .cometTails, 0, at: 0)
        func orbit(_ m: AppModel) { m.tab = .flight; m.simulation.issue(.place(.earth, altitude: 420)); m.simulation.issue(.hold(.prograde)); for _ in 0..<600 { m.simulation.step(realSeconds: 1.0 / 60) } }
        try both("12-flight-deck", measured: true) { m in orbit(m); m.settings.graphics.showMachine = true }
        try both("13-cockpit-thermal-mlx", measured: true) { m in orbit(m); m.chooseCamera(.cockpit); m.cockpitPages = [.thermal, .machine, .orbit] }
        try both("14-cockpit-standard", measured: true) { m in orbit(m); m.chooseCamera(.cockpit); m.simulation.issue(.throttle(0.6)); for _ in 0..<30 { m.simulation.step(realSeconds: 1.0 / 60) } }
        func ground(_ m: AppModel, _ id: BodyID, _ latitude: Double, _ longitude: Double, sun: Double) { m.tab = .flight; SurfaceScenes.stage(m.simulation, .init("", id, latitude, longitude, sun: sun, exact: true)); m.chooseCamera(.surface); m.showsSurface = true }
        try both("15-landed-mars") { m in ground(m, .mars, -14.57, 175.47, sun: 26); m.flightCamera.yaw = 0.8; m.flightCamera.pitch = 0.09; m.flightCamera.distance = 82 }
        try both("16-landed-titan-cockpit", measured: true) { m in ground(m, .titan, -10.6, 167.7, sun: 30); m.chooseCamera(.cockpit); m.cockpitPages = [.thermal, .attitude, .machine] }
        try both("17-on-foot-moon") { m in ground(m, .moon, 26.13, 3.63, sun: 18); m.goOutside(.walk); for _ in 0..<60 { m.stepOutside(1.0 / 60, forward: 0.6, right: 0, turn: 0, fast: false) } }
        try both("18-rover-mars") { m in ground(m, .mars, -14.57, 175.47, sun: 22); m.goOutside(.rover); for _ in 0..<150 { m.stepOutside(1.0 / 60, forward: 1, right: 0, turn: 0.34, fast: false) } }
        try both("19-landmark-on-foot") { m in m.tab = .flight; let p = Landmark.on(.mars).first { $0.name.contains("Coprates") || $0.name.contains("Marineris") } ?? Landmark.on(.mars)[0]; m.goByDay(p); m.goOutside(.walk, at: p) }
        try both("25-settings-sound") { m in m.tab = .settings; m.settings.audio.isOn = true }
        try both("26-settings-quiet") { m in m.tab = .settings }
    }

    /// The 1.8.0 pages, each in both themes. The readings on them are measured on this Mac while the scene plays at full size.
    private func showpiecePages() throws {
        func both(_ name: String, measured: Bool = true, _ set: @escaping (AppModel) -> Void) throws {
            for dark in [true, false] where wanted("v180-\(name)-\(dark ? "dark" : "light")") {
                try page("v180-\(name)-\(dark ? "dark" : "light")", dark: dark) { m in m.settings.appearance = dark ? .dark : .light; set(m); m.sync(); if measured { try? m.measureMachine(frames: 60) } }
            }
        }
        func scene(_ name: String, _ p: ExplorationPreset, _ seat: Int, at t: Double) throws { try both(name) { m in m.explore(p); m.chooseView(seat); m.holdScene(at: t) } }
        try scene("01-saturn-ring-skim", .ringSkim, 0, at: 20)
        try scene("02-earth-cloud-dive", .cloudDive, 0, at: 30)
        try scene("03-mars-canyon", .canyonPass, 0, at: 14)
        try scene("04-live-mlx-sweep", .transferSweep, 0, at: 9)
        try scene("05-flight-deck-clouds", .cloudDive, 1, at: 42)
        try scene("06-flight-deck-rings", .ringSkim, 1, at: 20)
        try both("07-planner-live-sweep") { m in m.tab = .planner; m.open(.sweep); for d in 0..<12 { m.setSweep(wait: 260 - Double(11 - d) * 4, span: 760) }; m.settings.graphics.showMachine = true }
        try both("08-flight-deck-3d-cockpit") { m in m.tab = .flight; m.simulation.issue(.place(.earth, altitude: 420)); m.simulation.issue(.hold(.prograde)); for _ in 0..<600 { m.simulation.step(realSeconds: 1.0 / 60) }; m.chooseCamera(.cockpit); m.settings.graphics.showMachine = true }
        try both("09-settings", measured: false) { m in m.tab = .settings }
    }

    /// The 1.6.0 pages, each in both themes.
    private func observatoryPages() throws {
        func both(_ name: String, _ set: @escaping (AppModel) -> Void) throws {
            for dark in [true, false] { try page("v160-\(name)-\(dark ? "dark" : "light")", dark: dark) { m in m.settings.appearance = dark ? .dark : .light; set(m); m.sync() } }
        }
        func preset(_ name: String, _ p: ExplorationPreset, _ seat: Int, _ set: @escaping (AppModel) -> Void = { _ in }) throws { try both(name) { m in m.explore(p); m.chooseView(seat); set(m) } }
        try preset("01-orion-milky-way", .orion, 0)
        try preset("02-orion-constellations", .orion, 0) { m in m.sky = SkyOverlays(constellations: true, names: true) }
        try preset("03-heart-of-the-milky-way", .orion, 2)
        try preset("04-andromeda-m31", .andromeda, 0)
        try preset("05-orion-nebula-m42", .andromeda, 1)
        try preset("06-pleiades-m45", .andromeda, 2)
        try preset("07-whirlpool-m51", .andromeda, 3)
        try preset("08-omega-centauri", .andromeda, 4)
        try preset("09-ecliptic-winter", .zodiac, 0)
        try preset("10-ecliptic-summer", .zodiac, 1)
        try preset("11-ecliptic-wide", .zodiac, 2)
        try preset("12-equatorial-grid", .orion, 0) { m in m.sky = SkyOverlays(constellations: true, equatorial: true, names: true) }
        // The Flight Deck far from any world, with the telescope on a deep-sky object.
        func deck(_ name: String, _ object: String, _ sky: SkyOverlays) throws {
            try both(name) { m in m.tab = .flight; Capture.stageDeepSpace(m); m.sky = sky; m.showsScience = !sky.isEmpty; m.turnTelescope(to: object) }
        }
        try deck("13-flight-deck-telescope-m31", "M31", .none)
        try deck("14-flight-deck-telescope-m42", "M42", .none)
        try deck("15-flight-deck-telescope-lmc", "LMC", .none)
        try deck("16-flight-deck-telescope-m13", "M13", .none)
        try deck("17-flight-deck-telescope-m1", "M1", .none)
        try deck("18-flight-deck-sky-switches", "M8", .all)
        try both("19-orrery-constellations") { m in m.tab = .orrery; m.sky = SkyOverlays(constellations: true, ecliptic: true) }
    }

    /// The 1.5.0 pages, each in both themes. Every orbit shown was flown there step by step.
    private func perturbationPages() throws {
        func both(_ name: String, _ set: @escaping (AppModel) -> Void) throws {
            for dark in [true, false] { try page("v150-\(name)-\(dark ? "dark" : "light")", dark: dark) { m in m.settings.appearance = dark ? .dark : .light; set(m); m.sync() } }
        }
        func orbit(_ m: AppModel, _ p: ExplorationPreset, days: Double, seat: Int = 0, until: ((Simulation) -> Bool)? = nil) {
            m.explore(p)
            m.lapse(days: days)
            if let until { for _ in 0..<4000 where !until(m.stage) { m.playDeck(1.0 / 60) } }
            m.chooseView(seat)
        }
        try both("01-sun-synchronous") { m in orbit(m, .sunSynchronous, days: 30) }
        try both("02-sun-synchronous-pole") { m in orbit(m, .sunSynchronous, days: 60, seat: 1) }
        try both("03-molniya-ground-track") { m in orbit(m, .molniya, days: 30) { $0.altitude > 38_500 } }
        try both("04-solar-sail-drift") { m in orbit(m, .solarSail, days: 12) { s in s.fleet?.probes.first.map { s.telemetry(of: $0).push ?? 0 > 0 && s.telemetry(of: $0).drift ?? 0 > 6000 } ?? true } }
        try both("05-solar-sail-shadow") { m in orbit(m, .solarSail, days: 3, seat: 1) { s in s.fleet?.probes.first.map { s.telemetry(of: $0).push == 0 } ?? true } }
        try both("06-force-overlay") { m in PerturbationStages.freeFlight(m) }
        try both("07-probe-drift") { m in PerturbationStages.probe(m) }
        try both("08-orbit-drift-rates") { m in m.simulation.issue(.placeInOrbit(.earth, DriftOrbit.sunSynchronous(around: .earth, altitude: 720, solarTime: 10.5, at: m.simulation.time)!)); m.simulation.advance(by: 1); m.tab = .planner; m.open(.orbit) }
        try both("09-all-overlays") { m in orbit(m, .molniya, days: 2); m.science = .all }
    }

    /// The 1.4.0 pages, each in both themes. Every flight shown was reached by commands.
    private func voyagePages() throws {
        func both(_ name: String, _ set: @escaping (AppModel) -> Void) throws {
            for dark in [true, false] { try page("v140-\(name)-\(dark ? "dark" : "light")", dark: dark) { m in m.settings.appearance = dark ? .dark : .light; set(m); m.sync() } }
        }
        try both("01-burn-handles") { m in
            m.tab = .planner; m.addNode()
            m.setNode(ManeuverNode(time: m.simulation.time + 1500, prograde: 1.35, normal: 0.9, radial: 0.35)); m.open(.burn)
        }
        try both("02-porkchop") { m in m.tab = .planner; m.choosePorkchop(from: .earth, to: .mars); m.open(.porkchop) }
        try both("03-gravity-assist") { m in m.tab = .planner; m.chooseRoute(3); m.open(.assist) }
        try both("04-hohmann-torch") { m in m.tab = .planner; m.open(.compare) }
        try both("05-orbit-ground-track") { m in m.tab = .planner; m.open(.orbit) }
        try both("06-docking-approach") { m in m.tab = .flight; VoyageStages.approach(m.simulation, .meridianDock); m.showsDocking = true; m.flightCamera = CameraRig(preset: .chase, yaw: 0.42, pitch: 0.24, distance: 105) }
        try both("07-docked-selene") { m in m.tab = .flight; VoyageStages.dock(m.simulation, .seleneGateway); m.showsDocking = true; m.stillPose = VoyageStages.beside(m.simulation, .seleneGateway, [0.085, 0.105, 0.045], field: 46) }
        try both("08-ares-spire") { m in m.tab = .flight; VoyageStages.approach(m.simulation, .aresSpire); m.showsDocking = true; m.stillPose = VoyageStages.beside(m.simulation, .aresSpire, [0.24, 0.26, 0.05], field: 50) }
        try both("09-probes") { m in m.tab = .flight; m.showsProbes = true; VoyageStages.releaseProbes(m.simulation); m.stillPose = VoyageStages.besideProbe(m.simulation) }
        try both("10-voyage-flown") { m in m.tab = .flight; VoyageStages.passVenus(m.simulation); m.flightCamera = CameraRig(preset: .planet, yaw: 0.42, pitch: 0.30, distance: 120) }
        try both("11-map-camera") { m in m.tab = .flight; VoyageStages.burn(m.simulation); m.showsCatalog = false; m.flightCamera = SceneBuilder().mapRig(for: m.simulation) }
        try both("12-showcase-overlays") { m in m.holdShowcase(stop: 2, leg: 0, share: 0.5); m.science = .all }
        try both("13-outer-assist") { m in m.tab = .planner; m.chooseRoute(2); m.open(.assist) }
    }

    /// Milestone 1 pictures. Each one is a real flight, flown by commands and then held still.
    private func milestonePages() throws {
        try page("m1-01-flight-deck-tracks") { m in m.tab = .flight; Capture.stageHunt(m) }
        try page("m1-02-flight-deck-heat") { m in m.tab = .flight; Capture.stageHeat(m) }
        try page("m1-03-ship-engineering-damage") { m in m.tab = .engineering; Capture.stageDamage(m) }
        try page("m1-04-ship-engineering-light", dark: false) { m in m.tab = .engineering; Capture.stageDamage(m, folded: true) }
        try page("m1-05-solar-orrery-contacts") { m in m.tab = .orrery; m.selected = .earth; m.focus = .earth; Capture.stageContacts(m)
            // Seen from the sunward side, so the planet is lit.
            let p = m.simulation.ephemeris[.earth].position
            m.orreryCamera.yaw = atan2(-p.y, -p.x) + 0.95; m.orreryCamera.pitch = 0.42; m.orreryCamera.distance = 8.5
        }
        try page("m1-06-solar-orrery-light", dark: false) { m in m.tab = .orrery; m.selected = .mars; Capture.stageContacts(m) }
        try page("m1-07-settings-dark") { m in m.tab = .settings; m.settings.appearance = .dark; Capture.stageContacts(m) }
    }

    /// Sim Phase 2 pictures: landings, skies, clouds, entry and rings, with and without the interface.
    private func surfacePages() throws {
        func surface(_ name: String, _ shot: String, dark: Bool = true) throws {
            guard let s = SurfaceScenes.shots.first(where: { $0.name == shot }) else { return }
            try page(name, dark: dark) { m in
                m.settings.appearance = dark ? .dark : .light
                m.tab = .flight; m.showsSurface = true; SurfaceScenes.stage(m.simulation, s); m.flightCamera = s.rig; m.sync()
            }
        }
        try surface("sim2-01-surface-hud-moon", "moon-tranquillity"); try surface("sim2-02-surface-hud-moon-light", "moon-tranquillity", dark: false)
        try surface("sim2-03-surface-hud-mars", "mars-landed"); try surface("sim2-04-surface-hud-himalaya-light", "earth-himalaya", dark: false)
        try surface("sim2-05-surface-hud-titan", "titan-kraken"); try surface("sim2-06-surface-hud-europa", "europa-landed")
        try page("sim2-07-flight-deck-entry") { m in
            m.tab = .flight; m.showsSurface = true; m.simulation.place(at: .earth, altitude: 63); for _ in 0..<4 { m.simulation.advance(by: 1.0 / 60) }
            m.flightCamera = SurfaceScenes.flights[0].2; m.sync()
        }
        try page("sim2-08-flight-deck-ring-ice") { m in
            m.tab = .flight; m.showsSurface = true; m.simulation.issue(.placeInRings(.saturn)); for _ in 0..<4 { m.simulation.advance(by: 1.0 / 60) }
            m.flightCamera = SurfaceScenes.flights[2].2; m.sync()
        }

        // Whole-frame views from the same renderer, without the interface.
        let ground = ["earth-clouds", "earth-canyon", "earth-himalaya", "earth-sunset", "earth-night", "mars-sunset", "jupiter-deck", "saturn-deck", "neptune-deck", "venus", "moon-tycho", "europa-landed", "enceladus"], size = SIMD2<Float>(2560, 1600)
        var o = RenderOptions()
        o.atmosphereSteps = 16
        let b = SceneBuilder(), start = SimulationTime.campaignStart, sky = Dictionary(uniqueKeysWithValues: Headless.skyScenes(b, size: size, options: o))
        var list: [(String, () -> RenderScene)] = [
            ("saturn-far", { b.closeUp(.saturn, at: start, phase: 38, tilt: 20, fill: 0.84, size: size, options: o, clock: 40) }), ("saturn-backlit", { sky["sky-saturn-backlit"]!(0) }),
            ("jupiter-rings-backlit", { sky["sky-jupiter-rings"]!(0) })
        ]
        list += SurfaceScenes.flights.map { f in (String(f.0.dropFirst(7)), { b.flight(f.1(), rig: f.2, size: size, options: o, clock: 40) }) }
        list += ground.map { n in (n, { let s = SurfaceScenes.shots.first { $0.name == n }!; return b.flight(SurfaceScenes.simulation(s), rig: s.rig, size: size, options: o, clock: 40) }) }
        guard list.indices.contains(where: { wanted("sim2-\(20 + $0)-" + list[$0].0) }) else { return }
        let renderer = try Renderer()
        for (i, (n, scene)) in list.enumerated() where wanted("sim2-\(20 + i)-" + n) {
            try Headless.writePNG(try renderer.image(scene(), width: 2560, height: 1600), to: folder.appendingPathComponent("sim2-\(20 + i)-\(n).png"))
            print("wrote sim2-\(20 + i)-\(n).png")
        }
    }

    /// Sim Phase 3 pictures: the showcase, the presets and the science overlays, in both themes.
    private func explorePages() throws {
        func tour(_ name: String, _ stop: Int, leg: Int = 0, share: Double = 0.7, dark: Bool = true, science: ScienceOverlays = .none) throws {
            try page("v130-" + name, dark: dark) { m in m.settings.appearance = dark ? .dark : .light; m.settings.science = science; m.holdShowcase(stop: stop, leg: leg, share: share) }
        }
        func preset(_ name: String, _ p: ExplorationPreset, view: Int = 0, dark: Bool = true, science: ScienceOverlays? = nil) throws {
            try page("v130-" + name, dark: dark) { m in m.settings.appearance = dark ? .dark : .light; m.explore(p); if view > 0 { m.chooseView(view) }; if let science { m.science = science } }
        }
        try tour("01-showcase-sol", 0, share: 0.85)
        try tour("02-showcase-earth", 1)
        try tour("03-showcase-moon-light", 1, leg: 1, dark: false)
        try tour("04-showcase-mars", 2)
        try tour("05-showcase-belt-lagrange", 3, leg: 1)
        try tour("06-showcase-jupiter-light", 4, dark: false)
        try tour("07-showcase-saturn", 5)
        try tour("08-showcase-saturn-backlit", 5, leg: 1)
        try tour("09-showcase-enceladus", 6)
        try tour("10-showcase-titan-light", 6, leg: 1, dark: false)
        try tour("11-showcase-uranus", 7)
        try tour("12-showcase-neptune-light", 7, leg: 1, dark: false)
        try tour("13-showcase-pluto", 8)
        try tour("14-showcase-halley", 8, leg: 1, share: 0.9)
        try tour("15-showcase-science", 5, share: 0.3, science: .all)
        try tour("16-showcase-science-light", 4, share: 0.3, dark: false, science: .all)
        try preset("20-preset-eclipse", .eclipse)
        try preset("21-preset-eclipse-cone-light", .eclipse, view: 1, dark: false)
        try preset("22-preset-eclipse-from-the-moon", .eclipse, view: 2)
        try preset("23-preset-saturn-ring-shadow", .saturnRings)
        try preset("24-preset-saturn-cassini-light", .saturnRings, view: 1, dark: false)
        try preset("25-preset-saturn-backlit", .saturnRings, view: 2)
        try preset("26-preset-galilean-io-shadow", .galilean)
        try preset("27-preset-galilean-moons-light", .galilean, view: 1, dark: false)
        try preset("28-preset-jupiter-backlit-rings", .galilean, view: 2)
        try preset("29-preset-mars-window", .marsWindow)
        try preset("30-preset-mars-window-light", .marsWindow, dark: false)
        try preset("31-preset-lagrange", .lagrange)
        try preset("32-preset-lagrange-light", .lagrange, dark: false)
        try preset("33-preset-himalaya", .himalaya)
        try preset("34-preset-kraken-light", .kraken, dark: false)
        try preset("35-all-overlays-dark", .saturnRings, science: .all)
        try preset("36-all-overlays-light", .galilean, dark: false, science: .all)
        for (name, dark) in [("40-free-flight-science-dark", true), ("41-free-flight-science-light", false)] {
            try page("v130-" + name, dark: dark) { m in m.settings.appearance = dark ? .dark : .light; m.tab = .flight; m.showsScience = true; m.settings.science = .all; Capture.stageFlight(m); m.sync() }
        }
    }

    /// Sim Phase 1 pictures: Free Flight at real moments found by the event finder.
    private func simulatorPages() throws {
        let start = SimulationTime.campaignStart, day = Astro.day
        func next(_ on: BodyID, _ by: BodyID) -> SimulationTime { SkyEvents.eclipse(on: on, by: by, after: start)?.time ?? start }
        let lunar = next(.moon, .earth), solar = SkyEvents.centralSolarEclipse(after: start), halley = SkyEvents.perihelion(of: .halley, after: start)?.time ?? start

        try page("sim1-01-flight-deck-telescope") { m in m.tab = .flight; Capture.stageFlight(m); m.simulation.setTarget(.saturn); m.sync() }
        try page("sim1-02-flight-deck-lunar-eclipse") { m in Capture.stageView(m, .moon, at: lunar + 2700, phase: 14, tilt: 4, fill: 0.56, target: .mars) }
        try page("sim1-03-flight-deck-solar-eclipse") { m in Capture.stageView(m, .earth, at: solar, phase: 24, tilt: 6, fill: 0.62, target: .sol) }
        try page("sim1-04-flight-deck-io-shadow") { m in Capture.stageView(m, .jupiter, at: next(.jupiter, .io), phase: 20, tilt: 3, fill: 0.60, target: .io) }
        try page("sim1-05-flight-deck-enceladus-plumes") { m in Capture.stageView(m, .enceladus, at: start, phase: 128, tilt: -8, fill: 0.36, target: .titan, lift: -0.03, south: true) }
        try page("sim1-06-flight-deck-earth-aurora") { m in Capture.stageView(m, .earth, at: start + 190 * day, phase: 152, tilt: 44, fill: 0.66, target: .jupiter) }
        try page("sim1-07-flight-deck-halley") { m in Capture.stageComet(m, .halley, at: halley + 18 * day) }
        try page("sim1-08-solar-atlas-catalog") { m in m.tab = .atlas; m.atlasMode = .catalog; m.selected = .ceres }
        try page("sim1-09-solar-atlas-catalog-light", dark: false) { m in m.tab = .atlas; m.atlasMode = .catalog; m.selected = .moon; m.pickedPoint = .earthSunL4 }
        try page("sim1-10-solar-atlas-events") { m in m.tab = .atlas; m.atlasMode = .events; m.selected = .moon; m.refreshEvents(); m.pickedEvent = m.events.first { $0.kind == .lunarEclipse } }
        try page("sim1-11-solar-atlas-events-light", dark: false) { m in m.tab = .atlas; m.atlasMode = .events; m.selected = .halley; m.refreshEvents(); m.pickedEvent = m.events.first { $0.kind == .shadowTransit } }
        try page("sim1-12-solar-atlas-planets") { m in m.tab = .atlas; m.selected = .vesta }
        try page("sim1-13-solar-orrery") { m in m.tab = .orrery; m.refreshEvents(); m.selected = .ceres }
        try page("sim1-14-solar-orrery-comet-light", dark: false) { m in
            // Halley on its way in, a few weeks before it passes the Sun.
            m.tab = .orrery; m.simulation.issue(.jump(halley + -24 * day)); m.refreshEvents(); m.selected = .halley
            m.orreryCamera.distance = 52; m.orreryCamera.pitch = 0.62; m.sync()
        }
        try page("sim1-15-solar-orrery-lagrange") { m in
            m.tab = .orrery; m.refreshEvents(); m.selected = .earth; m.focus = .earth
            let p = m.simulation.ephemeris[.earth].position
            m.orreryCamera.yaw = atan2(-p.y, -p.x) + .pi - 0.7; m.orreryCamera.pitch = 0.62; m.orreryCamera.distance = 11
        }
        try page("sim1-16-ship-engineering") { m in m.tab = .engineering; Capture.stageFlight(m); m.simulation.setTarget(.saturn); m.sync() }
        try page("sim1-17-settings-light", dark: false) { m in m.tab = .settings; m.settings.appearance = .light }
        try page("sim1-18-flight-deck-instruments-light", dark: false) { m in m.tab = .flight; m.showsCatalog = false; Capture.stageFlight(m); m.simulation.setTarget(.jupiter); m.sync() }

        // Whole-frame views from the same renderer, without the interface.
        let names = ["sky-lunar-eclipse", "sky-saturn-backlit", "sky-enceladus", "sky-europa", "sky-aurora-earth", "sky-aurora-jupiter", "sky-comet", "sky-comet-near", "sky-aurora-limb"]
        guard names.indices.contains(where: { wanted("sim1-\(20 + $0)-" + names[$0]) }) else { return }
        let renderer = try Renderer(), size = SIMD2<Float>(2560, 1600)
        var o = RenderOptions()
        o.atmosphereSteps = 16
        let scenes = Dictionary(uniqueKeysWithValues: Headless.skyScenes(SceneBuilder(), size: size, options: o))
        for (i, n) in names.enumerated() where wanted("sim1-\(20 + i)-" + n) {
            let file = "sim1-\(20 + i)-\(n).png"
            try Headless.writePNG(try renderer.image(scenes[n]!(0), width: 2560, height: 1600), to: folder.appendingPathComponent(file))
            print("wrote \(file)")
        }
    }

    /// The ship in front of a body. The viewer stands at an angle from the Sun as seen from the body.
    static func stageView(_ m: AppModel, _ id: BodyID, at time: SimulationTime, phase: Double, tilt: Double, fill: Double, target: BodyID, lift: Double = 0.055, south: Bool = false) {
        let body = Catalog.body(id), sky = EphemerisSnapshot(time: time), sun = (-sky[id].position).normalizedOrZero, pole = body.orientation(at: time).act([0, 0, 1])
        let side = pole.cross(sun).normalizedOrZero, high = sun.cross(side), a = phase.radians, b = tilt.radians
        let out = (sun * cos(a) + side * sin(a)) * cos(b) + high * sin(b)
        stage(m, id, offset: out * (body.radius * (body.ring.map { $0.opacity > 0.5 ? $0.outer : 1.2 } ?? 1) / sin(23.0.radians * fill)), up: south ? -pole : pole, at: time, target: target, lift: lift)
    }
    /// A comet from the side, far enough back to hold both tails.
    static func stageComet(_ m: AppModel, _ id: BodyID, at time: SimulationTime) {
        let sky = EphemerisSnapshot(time: time), s = sky[id], tails = CometTails(id, in: sky), along = tails.ion.normalizedOrZero, across = tails.dustPosition(1).cross(along).normalizedOrZero
        // Looking across the plane of the tails, with the comet at the left and the tails running to the right.
        let middle = tails.ion * 0.36, up = across.cross(along).dot(tails.dustPosition(1)) < 0 ? across.cross(along) : along.cross(across)
        stage(m, id, offset: middle + (across + along * 0.10).normalizedOrZero * 7.4e7, up: up, at: time, target: id, lift: 0.075, look: s.position + middle)
        m.telescopePower = nil
    }

    private static func stage(_ m: AppModel, _ id: BodyID, offset: Vec3, up: Vec3, at time: SimulationTime, target: BodyID, lift: Double, look at: Vec3? = nil) {
        let sim = m.simulation, sky = EphemerisSnapshot(time: time), far = offset.length > 5e6, look = ((at ?? sky[id].position) - (sky[id].position + offset)).normalizedOrZero
        let right = look.cross(up).normalizedOrZero, above = right.cross(look), nose = (right * 0.62 + look * 0.74 + above * 0.12).normalizedOrZero
        var ship = sim.ship
        ship.reference = far ? .sol : id
        let around = far ? sky[id].position + offset : offset, base = far ? StateVector(position: around, velocity: sky[id].velocity) : StateVector(position: around, velocity: right * (Catalog.body(id).mu / around.length).squareRoot())
        ship.local = base
        ship.attitude = .looking(along: nose, up: (above * 0.94 - look * 0.34).normalizedOrZero)
        ship.throttle = 0
        ship.propellant = 0.93 * sim.specification.propellantCapacity
        sim.restore(SavedFlight(time: time, ship: ship, target: target))
        sim.hold = .stabilize
        let eye = sim.shipState.position - look * 0.205 + above * 0.026 + right * 0.034
        m.stillPose = CameraPose(position: eye, forward: look - above * lift - right * 0.05, up: above, fieldOfView: 46, near: 0.002)
        m.selected = target; m.tab = .flight
        m.sync()
    }

    private static func fly(_ m: AppModel, _ seconds: Double) { for _ in 0..<Int(seconds * 60) { m.simulation.step(realSeconds: 1 / 60) }; _ = m.simulation.drainEvents() }

    /// Behind the ship in sunlight, with the planet below. The view turns until the contact is in the frame.
    private static func chase(_ m: AppModel, side: Double, up lift: Double, back: Double) {
        let s = m.simulation, nose = s.ship.forward, above = s.ship.local.position.normalizedOrZero, right = nose.cross(above).normalizedOrZero, top = right.cross(nose)
        let look = (nose * cos(side) + right * sin(side) - top * lift).normalizedOrZero, screenUp = (above - look * above.dot(look)).normalizedOrZero, across = look.cross(screenUp)
        m.stillPose = CameraPose(position: s.shipState.position - look * back + screenUp * 0.012 - across * 0.004, forward: look, up: screenUp, fieldOfView: 46, near: 0.002)
    }

    /// A drone held by radar and lidar, with the nose on it.
    static func stageHunt(_ m: AppModel) {
        let s = m.simulation
        m.newFlight(.fullSystems); m.notice = nil
        fly(m, 14)
        s.issue(.track(s.systems.tracks.first { $0.kind == .targetDrone }?.id)); s.issue(.radar(true)); s.issue(.lidar(true)); s.issue(.hold(.contact))
        fly(m, 24); s.issue(.throttle(0.35)); fly(m, 3)
        chase(m, side: 0.42, up: 0.16, back: 0.115)
        m.sync()
    }
    /// Folded radiators under thrust: the sink is filling and the advisor speaks up.
    static func stageHeat(_ m: AppModel) {
        let s = m.simulation
        m.newFlight(.fullSystems); m.notice = nil
        s.issue(.hold(.prograde)); s.issue(.radiators(0)); fly(m, 12)
        s.issue(.track(s.systems.tracks.first { $0.kind == .targetDrone }?.id)); s.issue(.throttle(1)); fly(m, 66)
        chase(m, side: -0.34, up: 0.20, back: 0.115)
        m.sync()
    }
    static func stageDamage(_ m: AppModel, folded: Bool = false) {
        let s = m.simulation
        m.newFlight(.fullSystems); m.notice = nil
        s.issue(.throttle(0.8)); s.issue(.hold(.prograde)); fly(m, 20)
        for _ in 0..<(folded ? 3 : 6) { s.issue(.damageDrill); fly(m, 2) }
        if let worst = s.systems.damage.worst { s.issue(.repair(worst)) }
        if let c = Compartment.radiators.filter({ s.systems.damage[$0].integrity < 0.9 }).first { s.issue(.isolate(c, true)) }
        if folded { s.issue(.throttle(0.35)); s.issue(.radiators(0.5)) }
        fly(m, 20); m.sync()
    }
    static func stageContacts(_ m: AppModel) {
        let s = m.simulation
        m.newFlight(.fullSystems); m.notice = nil
        s.issue(.place(.earth, altitude: 26_000)); s.issue(.launchDrone); s.issue(.radar(true)); fly(m, 30)
        s.issue(.track(s.systems.tracks.first { $0.name == "Corrigan Bay" }?.id)); fly(m, 1); m.sync()
    }


    private func v115Pages() throws {
        try page("v115-01-tailscale-coop-lobby-dark", dark: true) { m in
            m.settings.appearance = .dark
            m.tab = .flight; Capture.stageFlight(m); m.stage115LobbyPreview()
        }
        try page("v115-01-tailscale-coop-lobby-light", dark: false) { m in
            m.settings.appearance = .light
            m.tab = .flight; Capture.stageFlight(m); m.stage115LobbyPreview()
        }
        try page("v115-02-peer-pairing-dark", dark: true) { m in
            m.settings.appearance = .dark
            m.tab = .flight; Capture.stageFlight(m); m.stage115PairingPreview()
        }
        try page("v115-02-peer-pairing-light", dark: false) { m in
            m.settings.appearance = .light
            m.tab = .flight; Capture.stageFlight(m); m.stage115PairingPreview()
        }
        try page("v115-03-coop-challenges-dark", dark: true) { m in
            m.settings.appearance = .dark
            m.tab = .flight; Capture.stageFlight(m); m.stage115ChallengesPreview()
        }
        try page("v115-03-coop-challenges-light", dark: false) { m in
            m.settings.appearance = .light
            m.tab = .flight; Capture.stageFlight(m); m.stage115ChallengesPreview()
        }
        try page("v115-04-guided-tour-flight-log-dark", dark: true) { m in
            m.settings.appearance = .dark
            m.tab = .flight; Capture.stageFlight(m); m.stage115GuidedTourPreview()
        }
        try page("v115-04-guided-tour-flight-log-light", dark: false) { m in
            m.settings.appearance = .light
            m.tab = .flight; Capture.stageFlight(m); m.stage115GuidedTourPreview()
        }
    }

    private func wanted(_ name: String) -> Bool { only.map(name.contains) ?? true }

    private func page(_ name: String, dark: Bool = true, _ prepare: (AppModel) -> Void) throws {
        guard wanted(name) else { return }
        try autoreleasepool {
            let model = AppModel(still: true)
            prepare(model)
            let side = Headless.value(after: "--window")?.split(separator: "x").compactMap { Double($0) } ?? [], window = AppDelegate.makeWindow(model, size: side.count == 2 ? CGSize(width: side[0], height: side[1]) : CGSize(width: 1280, height: 800))
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.setFrameOrigin(CGPoint(x: -8000, y: 0))
            window.orderFront(nil)
            for _ in 0..<6 { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
            window.layoutIfNeeded()
            let frame = window.contentView!.superview!, bounds = frame.bounds
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(bounds.width * 2), pixelsHigh: Int(bounds.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { throw RendererError.render("no bitmap") }
            rep.size = bounds.size
            frame.cacheDisplay(in: bounds, to: rep)
            guard let image = rep.cgImage else { throw RendererError.render("no picture") }
            try Headless.writePNG(image, to: folder.appendingPathComponent(name + ".png"))
            print("wrote \(name).png \(image.width)x\(image.height)")
            window.close()
        }
    }

    /// The ship under thrust 23,000 km above the evening side of the Americas.
    /// The ship far above the planets, with the summer Milky Way beyond it and the Sun behind the camera.
    static func stageDeepSpace(_ m: AppModel) {
        let sim = m.simulation, look = SkyFrame.direction(ra: 276, dec: -12), north = SkyFrame.celestialPole
        let right = look.cross(north).normalizedOrZero, up = right.cross(look)
        let sun = (-look * 0.75 + up * 0.45 - right * 0.48).normalizedOrZero, nose = (right * 0.78 + up * 0.24 + look * 0.58).normalizedOrZero
        var ship = sim.ship
        ship.reference = .sol
        ship.local = StateVector(position: -sun * 1.4 * Astro.au, velocity: nose * 24)
        ship.attitude = .looking(along: nose, up: up * 0.9 - look * 0.45)
        ship.throttle = 0.3
        sim.restore(SavedFlight(time: sim.time, ship: ship, target: .saturn))
        sim.setThrottle(0.3)
        sim.step(realSeconds: 1 / 60)
        let centre = sim.shipState.position
        m.stillPose = CameraPose(position: centre - look * 0.112 + up * 0.012, forward: look, up: up, fieldOfView: 52, near: 0.002)
        m.sync()
    }

    static func stageFlight(_ m: AppModel) {
        let sim = m.simulation, earth = Catalog.body(.earth), lat = 12.0.radians, lon = (-82.0).radians
        let ground = Vec3(cos(lat) * cos(lon), cos(lat) * sin(lon), sin(lat))
        // Find the minute of the day when the Sun is 14 degrees below the horizon there.
        var time = SimulationTime.campaignStart, best = Double.infinity
        for minute in 0..<1440 {
            let t = SimulationTime.campaignStart + Double(minute) * 60
            sim.setTime(t)
            let up = earth.orientation(at: t).act(ground), sun = -sim.ephemeris[.earth].position.normalizedOrZero
            let later = earth.orientation(at: t + 600).act(ground).dot(sun) < up.dot(sun)
            let miss = abs(up.dot(sun) + 0.24)
            if later, miss < best { best = miss; time = t }
        }
        sim.setTime(time)
        let up = earth.orientation(at: time).act(ground), north = earth.orientation(at: time).act([0, 0, 1])
        // The planet stands to the right of the ship with north upward.
        let flat = (-up).cross(north).normalizedOrZero, across = flat * cos(34.0.radians) + north * sin(34.0.radians), turn = 19.5.radians
        let look = (-up * cos(turn) - across * sin(turn)).normalizedOrZero
        // A tilt towards the evening side lets sunlight fall on the back of the ship.
        let level = look.cross(north).normalizedOrZero, tilt = 34.0.radians
        let screenUp = level.cross(look) * cos(tilt) - level * sin(tilt), right = look.cross(screenUp)
        let r = 31_000.0, speed = (earth.mu / r).squareRoot()
        let nose = (right * 0.80 - screenUp * 0.16 - look * 0.50).normalizedOrZero
        var ship = sim.ship
        ship.reference = .earth
        ship.local = StateVector(position: up * r, velocity: nose * speed * 1.15)
        ship.attitude = .looking(along: nose, up: screenUp * 0.9 - look * 0.62)
        ship.throttle = 0.62
        ship.propellant = 0.814 * sim.specification.propellantCapacity
        ship.radiatorTemperature = ThermalModel.equilibrium(throttle: 0.62, ship: sim.specification)
        sim.restore(SavedFlight(time: time, ship: ship, target: .mars))
        sim.hold = .prograde
        sim.setThrottle(0.62)
        sim.step(realSeconds: 1 / 60)
        let centre = sim.shipState.position + right * 0.012 - screenUp * 0.001
        m.stillPose = CameraPose(position: centre - look * 0.112, forward: look, up: screenUp, fieldOfView: 42, near: 0.002)
        m.sync()
    }

    /// The 1.10.0 Living Solar System & Deep Space Photorealism pages, each in both Dark & Light themes.
    private func livingSolarPages() throws {
        func both(_ name: String, _ set: @escaping (AppModel) -> Void) throws {
            for dark in [true, false] where wanted("v110-\(name)-\(dark ? "dark" : "light")") {
                try page("v110-\(name)-\(dark ? "dark" : "light")", dark: dark) { m in
                    m.settings.appearance = dark ? .dark : .light
                    set(m)
                    m.sync()
                }
            }
        }
        try both("01-station-docking") { m in
            m.launchShowcasePreset(.dockingAlignment)
            m.activeShowcasePreset = nil
        }
        try both("02-saturn-eclipse") { m in
            m.launchShowcasePreset(.saturnEclipseCME)
            m.activeShowcasePreset = nil
        }
        try both("03-solar-cme") { m in
            m.tab = .flight
            m.simulation.place(at: .sol, altitude: 7_200_000)
            m.simulation.forcedSolarStorm = 1.0
            m.simulation.issue(.target(.sol))
            m.flightCamera = CameraRig(preset: .target, yaw: 0.36, pitch: -0.10, distance: 132)
        }
        try both("04-multihop-planner") { m in
            m.tab = .planner
            m.open(.multiHop)
            m.multiHopPreset = .grandOuterTour
            m.multiHopPreference = .balanced
            m.solveMultiHop()
        }
        try both("05-mars-rover") { m in
            m.deployRoverOutpost(.mars)
            m.activeShowcasePreset = nil
        }
        try both("06-showcase-director") { m in
            m.launchShowcasePreset(.saturnEclipseCME)
        }
    }

    private func deepSpaceMasteryPages() throws {
        func both(_ name: String, _ set: @escaping (AppModel) -> Void) throws {
            for dark in [true, false] where wanted("v111-\(name)-\(dark ? "dark" : "light")") {
                try page("v111-\(name)-\(dark ? "dark" : "light")", dark: dark) { m in
                    m.settings.appearance = dark ? .dark : .light
                    set(m)
                    m.sync()
                }
            }
        }
        try both("01-comet-dual-tail") { m in
            m.launchShowcasePreset(.cometDualTail)
            m.activeShowcasePreset = nil
        }
        try both("02-enceladus-plumes") { m in
            m.launchShowcasePreset(.enceladusPlumes)
            m.activeShowcasePreset = nil
        }
        try both("03-docking-cam") { m in
            m.launchShowcasePreset(.dockingAlignment)
            m.activeShowcasePreset = nil
        }
        try both("04-titan-rover") { m in
            m.launchShowcasePreset(.titanRoverOutpost)
            m.activeShowcasePreset = nil
        }
        try both("05-mlx-spectral-aerobrake") { m in
            m.launchShowcasePreset(.mlxSpectralAerobrake)
            m.activeShowcasePreset = nil
        }
        try both("06-showcase-director") { m in
            m.launchShowcasePreset(.saturnEclipseCME)
        }
        try both("07-luna-rover") { m in
            m.deployRoverOutpost(.luna)
            m.activeShowcasePreset = nil
        }
    }

    private func orbitalFrontierPhaseAPages() throws {
        func both(_ name: String, _ set: @escaping (AppModel) -> Void) throws {
            for dark in [true, false] where wanted("v112-\(name)-\(dark ? "dark" : "light")") {
                try page("v112-\(name)-\(dark ? "dark" : "light")", dark: dark) { m in
                    m.settings.appearance = dark ? .dark : .light
                    set(m)
                    m.sync()
                }
            }
        }
        try both("01-station-assembly") { m in
            m.stageModularStationShowcase()
        }
        try both("02-zero-g-eva") { m in
            m.deployEVA(at: .meridianDock)
            m.simulation.eva.rcsBurst = SIMD3(0.75, 0.30, 0.25)
        }
        try both("03-mlx-rendezvous") { m in
            m.stageRendezvousShowcase()
        }
    }

    private func surfaceOutpostPhaseBPages() throws {
        func both(_ name: String, _ set: @escaping (AppModel) -> Void) throws {
            for dark in [true, false] where wanted("v112-\(name)-\(dark ? "dark" : "light")") {
                try page("v112-\(name)-\(dark ? "dark" : "light")", dark: dark) { m in
                    m.settings.appearance = dark ? .dark : .light
                    set(m)
                    m.sync()
                }
            }
        }
        try both("04-europa-outpost") { m in
            m.stageSurfaceOutpostShowcase(.europa)
        }
        try both("05-mars-outpost") { m in
            m.stageSurfaceOutpostShowcase(.mars)
        }
        try both("06-titan-outpost") { m in
            m.stageSurfaceOutpostShowcase(.titan)
        }
    }

    private func orbitalFrontierFinalPages() throws {
        func both(_ name: String, _ set: @escaping (AppModel) -> Void) throws {
            for dark in [true, false] where wanted("v112-final-\(name)-\(dark ? "dark" : "light")") {
                try page("v112-final-\(name)-\(dark ? "dark" : "light")", dark: dark) { m in
                    m.settings.appearance = dark ? .dark : .light
                    set(m)
                    m.sync()
                }
            }
        }
        try both("01-showcase-tour-comet") { m in
            m.startAutopilotTour(at: .cometFlyby)
        }
        try both("02-cinema-mode-saturn") { m in
            m.stageCinemaSaturnShowcase()
        }
        try both("02b-cinema-mode-saturn") { m in
            m.stageCinemaSaturnShowcase()
        }
        try both("03-telemetry-lab-station") { m in
            m.stageTelemetryLabShowcase()
        }
        try both("04-europa-outpost-rover") { m in
            m.stageSurfaceOutpostShowcase(.europa)
        }
        try both("05-zero-g-eva-rendezvous") { m in
            m.stageEVARendezvousShowcase()
        }
    }

    private func frontiersPhaseAPages() throws {
        func both(_ name: String, _ set: @escaping (AppModel) -> Void) throws {
            for dark in [true, false] where wanted("v113-pA-\(name)-\(dark ? "dark" : "light")") {
                try page("v113-pA-\(name)-\(dark ? "dark" : "light")", dark: dark) { m in
                    m.settings.appearance = dark ? .dark : .light
                    set(m)
                    m.sync()
                }
            }
        }
        try both("01-mars-aerobraking-descent") { m in
            m.stageOrbitToSurfaceShowcase(.mars, phase: .atmosphericEntry)
        }
        try both("02-uranus-neptune-triton") { m in
            m.stageUranusNeptuneTritonShowcase()
        }
        try both("03-interstellar-comet") { m in
            m.stageInterstellarCometShowcase()
        }
        try both("04-cinema-flight-replay") { m in
            m.stageCinemaFlightReplayShowcase(world: .mars)
        }
    }

    private func frontiersFinalPages() throws {
        func both(_ name: String, _ set: @escaping (AppModel) -> Void) throws {
            for dark in [true, false] where wanted("v113-final-\(name)-\(dark ? "dark" : "light")") {
                try page("v113-final-\(name)-\(dark ? "dark" : "light")", dark: dark) { m in
                    m.settings.appearance = dark ? .dark : .light
                    set(m)
                    m.sync()
                }
            }
        }
        try both("01-lan-coop-wingman") { m in m.stageLANCoopShowcase() }
        try both("02-demo-director-saturn-skim") { m in m.launchDemoDirectorPreset(.saturnRingSkim) }
        try both("03-demo-director-mars-descent") { m in m.launchDemoDirectorPreset(.marsAerocaptureDescent) }
        try both("04-triton-geysers-interstellar") { m in m.stageUranusNeptuneTritonShowcase() }
        try both("05-cinema-replay-239") { m in m.stageCinemaFlightReplayShowcase(world: .mars) }
    }

    private func jovian114Pages() throws {
        func both(_ name: String, _ set: @escaping (AppModel) -> Void) throws {
            for dark in [true, false] where wanted("v114-\(name)-\(dark ? "dark" : "light")") {
                try page("v114-\(name)-\(dark ? "dark" : "light")", dark: dark) { m in
                    m.settings.appearance = dark ? .dark : .light
                    set(m)
                    m.sync()
                }
            }
        }
        try both("01-jupiter-aurora-grs") { m in m.stageJovianShowcase(mode: .auroraAndGRS, showHUD: false) }
        try both("02-galilean-shadow-transit") { m in m.stageJovianShowcase(mode: .shadowTransit, showHUD: false) }
        try both("03-io-plasma-torus") { m in m.stageJovianShowcase(mode: .ioPlasmaTorus, showHUD: false) }
        try both("04-jovian-events-hud") { m in m.stageJovianShowcase(mode: .shadowTransit, showHUD: true) }
        try both("05-performance-telemetry") { m in m.stagePerformanceTelemetryShowcase() }
    }

    private func jovian114r2Pages() throws {
        func both(_ name: String, _ set: @escaping (AppModel) -> Void) throws {
            for dark in [true, false] where wanted("v114r2-\(name)-\(dark ? "dark" : "light")") {
                try page("v114r2-\(name)-\(dark ? "dark" : "light")", dark: dark) { m in
                    m.settings.appearance = dark ? .dark : .light
                    set(m)
                    m.sync()
                }
            }
        }
        try both("01-jupiter-grs-hero") { m in m.stageJovianShowcase(mode: .auroraAndGRS, showHUD: false) }
        try both("02-faint-ring-backlit") { m in m.stageJovianShowcase(mode: .faintRingBacklit, showHUD: false) }
        try both("03-galilean-moons-closeup") { m in m.stageJovianShowcase(mode: .galileanMoons, showHUD: false) }
        try both("04-shadow-transit") { m in m.stageJovianShowcase(mode: .shadowTransit, showHUD: false) }
        try both("05-jovian-hud-context") { m in m.stageJovianShowcase(mode: .shadowTransit, showHUD: true) }

        // Run a real 30-frame M1 2560x1600 benchmark of the live Jovian scene so Telemetry Lab shows genuine measured p95 & FPS.
        var measuredTelemetry: (avgMs: Double, p95Ms: Double, fps: Double, ramMB: Double)? = nil
        if wanted("v114r2-06-performance-telemetry-dark") || wanted("v114r2-06-performance-telemetry-light") {
            let benchModel = AppModel(still: true)
            benchModel.stagePerformanceTelemetryShowcase()
            var opts = RenderOptions(); opts.samples = 4
            let benchScene = SceneBuilder().jovianShowcase(mode: .auroraAndGRS, at: benchModel.jovianShowcaseTime, size: [2560, 1600], options: opts, clock: 40)
            if let r = try? Renderer(), let stats = try? r.benchmark(name: "Jovian System", width: 2560, height: 1600, frames: 30, warmup: 10, scene: { _ in benchScene }) {
                measuredTelemetry = (avgMs: stats.average, p95Ms: stats.p95, fps: 1000.0 / max(stats.average, 0.1), ramMB: Double(PerformanceBudget.processFootprintBytes()) / (1024.0 * 1024.0))
            }
        }
        try both("06-performance-telemetry") { m in
            m.stagePerformanceTelemetryShowcase()
            m.benchmarkOverride = measuredTelemetry
        }
    }

    private func jovian114r3Pages() throws {
        func both(_ name: String, _ set: @escaping (AppModel) -> Void) throws {
            for dark in [true, false] where wanted("v114r3-\(name)-\(dark ? "dark" : "light")") {
                try page("v114r3-\(name)-\(dark ? "dark" : "light")", dark: dark) { m in
                    m.settings.appearance = dark ? .dark : .light
                    set(m)
                    m.sync()
                }
            }
        }
        try both("01-jupiter-grs-hero") { m in m.stageJovianShowcase(mode: .auroraAndGRS, showHUD: false) }
        try both("02-shadow-transit") { m in m.stageJovianShowcase(mode: .shadowTransit, showHUD: false) }
        try both("03-shadow-transit-hud") { m in m.stageJovianShowcase(mode: .shadowTransit, showHUD: true) }
    }

    private func jovian114r4Pages() throws {
        func both(_ name: String, _ set: @escaping (AppModel) -> Void) throws {
            for dark in [true, false] where wanted("v114r4-\(name)-\(dark ? "dark" : "light")") {
                try page("v114r4-\(name)-\(dark ? "dark" : "light")", dark: dark) { m in
                    m.settings.appearance = dark ? .dark : .light
                    set(m)
                    m.sync()
                }
            }
        }
        try both("01-jupiter-grs-hero") { m in m.stageJovianShowcase(mode: .auroraAndGRS, showHUD: false) }
        try both("02-shadow-transit") { m in m.stageJovianShowcase(mode: .shadowTransit, showHUD: false) }
        try both("03-shadow-transit-hud") { m in m.stageJovianShowcase(mode: .shadowTransit, showHUD: true) }
    }

    private func jovian114r5Pages() throws {
        func both(_ name: String, _ set: @escaping (AppModel) -> Void) throws {
            for dark in [true, false] where wanted("v114r5-\(name)-\(dark ? "dark" : "light")") {
                try page("v114r5-\(name)-\(dark ? "dark" : "light")", dark: dark) { m in
                    m.settings.appearance = dark ? .dark : .light
                    set(m)
                    m.sync()
                }
            }
        }
        try both("01-jupiter-grs-hero") { m in m.stageJovianShowcase(mode: .auroraAndGRS, showHUD: false) }
        try both("02-shadow-transit") { m in m.stageJovianShowcase(mode: .shadowTransit, showHUD: false) }
        try both("03-shadow-transit-hud") { m in m.stageJovianShowcase(mode: .shadowTransit, showHUD: true) }
    }

    private func v115r2Pages() throws {
        try page("v115r2-01-tailscale-coop-lobby-dark", dark: true) { m in
            m.settings.appearance = .dark
            m.tab = .flight; Capture.stageFlight(m); m.stage115LobbyPreview()
        }
        try page("v115r2-01-tailscale-coop-lobby-light", dark: false) { m in
            m.settings.appearance = .light
            m.tab = .flight; Capture.stageFlight(m); m.stage115LobbyPreview()
        }
        try page("v115r2-02-peer-pairing-dark", dark: true) { m in
            m.settings.appearance = .dark
            m.tab = .flight; Capture.stageFlight(m); m.stage115PairingPreview()
        }
        try page("v115r2-02-peer-pairing-light", dark: false) { m in
            m.settings.appearance = .light
            m.tab = .flight; Capture.stageFlight(m); m.stage115PairingPreview()
        }
        try page("v115r2-03-guided-tour-flight-log-dark", dark: true) { m in
            m.settings.appearance = .dark
            m.tab = .flight; Capture.stageFlight(m); m.stage115GuidedTourPreview()
        }
        try page("v115r2-03-guided-tour-flight-log-light", dark: false) { m in
            m.settings.appearance = .light
            m.tab = .flight; Capture.stageFlight(m); m.stage115GuidedTourPreview()
        }
        for dark in [true, false] {
            let suffix = dark ? "dark" : "light"
            if wanted("v115r2-ref-jupiter-grs-hero-\(suffix)") {
                try page("v115r2-ref-jupiter-grs-hero-\(suffix)", dark: dark) { m in
                    m.settings.appearance = dark ? .dark : .light
                    m.stageJovianShowcase(mode: .auroraAndGRS, showHUD: false)
                    m.sync()
                }
            }
            if wanted("v115r2-ref-shadow-transit-\(suffix)") {
                try page("v115r2-ref-shadow-transit-\(suffix)", dark: dark) { m in
                    m.settings.appearance = dark ? .dark : .light
                    m.stageJovianShowcase(mode: .shadowTransit, showHUD: false)
                    m.sync()
                }
            }
        }
    }

    private func v115r3Pages() throws {
        try page("v115r3-01-tailscale-coop-lobby-dark", dark: true) { m in
            m.settings.appearance = .dark
            m.tab = .flight; Capture.stageFlight(m); m.stage115LobbyPreview()
        }
        try page("v115r3-01-tailscale-coop-lobby-light", dark: false) { m in
            m.settings.appearance = .light
            m.tab = .flight; Capture.stageFlight(m); m.stage115LobbyPreview()
        }
        try page("v115r3-02-peer-pairing-dark", dark: true) { m in
            m.settings.appearance = .dark
            m.tab = .flight; Capture.stageFlight(m); m.stage115PairingPreview()
        }
        try page("v115r3-02-peer-pairing-light", dark: false) { m in
            m.settings.appearance = .light
            m.tab = .flight; Capture.stageFlight(m); m.stage115PairingPreview()
        }
        try page("v115r3-03-guided-tour-flight-log-dark", dark: true) { m in
            m.settings.appearance = .dark
            m.tab = .flight; Capture.stageFlight(m); m.stage115GuidedTourPreview()
        }
        try page("v115r3-03-guided-tour-flight-log-light", dark: false) { m in
            m.settings.appearance = .light
            m.tab = .flight; Capture.stageFlight(m); m.stage115GuidedTourPreview()
        }
    }

    private func v115r4Pages() throws {
        try page("v115r4-01-tailscale-coop-lobby-dark", dark: true) { m in
            m.settings.appearance = .dark
            m.tab = .flight; Capture.stageFlight(m); m.stage115LobbyPreview()
        }
        try page("v115r4-01-tailscale-coop-lobby-light", dark: false) { m in
            m.settings.appearance = .light
            m.tab = .flight; Capture.stageFlight(m); m.stage115LobbyPreview()
        }
        try page("v115r4-02-peer-pairing-dark", dark: true) { m in
            m.settings.appearance = .dark
            m.tab = .flight; Capture.stageFlight(m); m.stage115PairingPreview()
        }
        try page("v115r4-02-peer-pairing-light", dark: false) { m in
            m.settings.appearance = .light
            m.tab = .flight; Capture.stageFlight(m); m.stage115PairingPreview()
        }
        try page("v115r4-03-guided-tour-flight-log-dark", dark: true) { m in
            m.settings.appearance = .dark
            m.tab = .flight; Capture.stageFlight(m); m.stage115GuidedTourPreview()
        }
        try page("v115r4-03-guided-tour-flight-log-light", dark: false) { m in
            m.settings.appearance = .light
            m.tab = .flight; Capture.stageFlight(m); m.stage115GuidedTourPreview()
        }
        for dark in [true, false] {
            let suffix = dark ? "dark" : "light"
            if wanted("v115r4-ref-jupiter-grs-hero-\(suffix)") {
                try page("v115r4-ref-jupiter-grs-hero-\(suffix)", dark: dark) { m in
                    m.settings.appearance = dark ? .dark : .light
                    m.stageJovianShowcase(mode: .auroraAndGRS, showHUD: false)
                    m.sync()
                }
            }
            if wanted("v115r4-ref-shadow-transit-\(suffix)") {
                try page("v115r4-ref-shadow-transit-\(suffix)", dark: dark) { m in
                    m.settings.appearance = dark ? .dark : .light
                    m.stageJovianShowcase(mode: .shadowTransit, showHUD: false)
                    m.sync()
                }
            }
        }
    }

    private func v115r5Pages() throws {
        try page("v115r5-01-tailscale-coop-lobby-dark", dark: true) { m in
            m.settings.appearance = .dark
            m.tab = .flight; Capture.stageFlight(m); m.stage115LobbyPreview()
        }
        try page("v115r5-01-tailscale-coop-lobby-light", dark: false) { m in
            m.settings.appearance = .light
            m.tab = .flight; Capture.stageFlight(m); m.stage115LobbyPreview()
        }
        try page("v115r5-02-peer-pairing-dark", dark: true) { m in
            m.settings.appearance = .dark
            m.tab = .flight; Capture.stageFlight(m); m.stage115PairingPreview()
        }
        try page("v115r5-02-peer-pairing-light", dark: false) { m in
            m.settings.appearance = .light
            m.tab = .flight; Capture.stageFlight(m); m.stage115PairingPreview()
        }
        try page("v115r5-03-guided-tour-flight-log-dark", dark: true) { m in
            m.settings.appearance = .dark
            m.tab = .flight; Capture.stageFlight(m); m.stage115GuidedTourPreview()
        }
        try page("v115r5-03-guided-tour-flight-log-light", dark: false) { m in
            m.settings.appearance = .light
            m.tab = .flight; Capture.stageFlight(m); m.stage115GuidedTourPreview()
        }
        for dark in [true, false] {
            let suffix = dark ? "dark" : "light"
            if wanted("v115r5-ref-jupiter-grs-hero-\(suffix)") {
                try page("v115r5-ref-jupiter-grs-hero-\(suffix)", dark: dark) { m in
                    m.settings.appearance = dark ? .dark : .light
                    m.stageJovianShowcase(mode: .auroraAndGRS, showHUD: false)
                    m.sync()
                }
            }
            if wanted("v115r5-ref-shadow-transit-\(suffix)") {
                try page("v115r5-ref-shadow-transit-\(suffix)", dark: dark) { m in
                    m.settings.appearance = dark ? .dark : .light
                    m.stageJovianShowcase(mode: .shadowTransit, showHUD: false)
                    m.sync()
                }
            }
        }
    }

    private func v116b26Pages() throws {
        for dark in [true, false] {
            let s = dark ? "dark" : "light"
            if wanted("v116-b27-01-settings-graphics-\(s)") {
                try page("v116-b27-01-settings-graphics-\(s)", dark: dark) { m in
                    m.settings.appearance = dark ? .dark : .light
                    m.tab = .settings
                }
            }
            if wanted("v116-b27-02-expeditions-\(s)") {
                try page("v116-b27-02-expeditions-\(s)", dark: dark) { m in
                    m.settings.appearance = dark ? .dark : .light
                    m.tab = .flight; Capture.stageFlight(m)
                    m.showsExpeditionsPanel = true
                }
            }
            if wanted("v116-b27-03-photo-mode-\(s)") {
                try page("v116-b27-03-photo-mode-\(s)", dark: dark) { m in
                    m.settings.appearance = dark ? .dark : .light
                    m.tab = .flight; Capture.stageFlight(m)
                    m.enterPhotoMode()
                }
            }
            if wanted("v116-b27-04-high-earth-entry-\(s)") {
                try page("v116-b27-04-high-earth-entry-\(s)", dark: dark) { m in
                    m.settings.appearance = dark ? .dark : .light
                    m.settings.graphics.qualityTier = .high
                    m.explore(.entryEarth)
                }
            }
            if wanted("v116-b27-05-classic-ref-jupiter-\(s)") {
                try page("v116-b27-05-classic-ref-jupiter-\(s)", dark: dark) { m in
                    m.settings.appearance = dark ? .dark : .light
                    m.settings.graphics.qualityTier = .classic
                    m.stageJovianShowcase(mode: .auroraAndGRS, showHUD: false)
                    m.sync()
                }
            }
        }
    }
}
