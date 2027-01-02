import AppKit
import Foundation
import HelioraCore
import HelioraMetal
import HelioraMLX
import HelioraUI
import ImageIO
import UniformTypeIdentifiers

/// Command-line work without a window. It always uses the CPU solver.
enum Headless {
    static func value(after flag: String) -> String? {
        let a = CommandLine.arguments
        guard let i = a.firstIndex(of: flag), i + 1 < a.count, !a[i + 1].hasPrefix("--") else { return nil }
        return a[i + 1]
    }

    static func writePNG(_ image: CGImage, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let d = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { throw RendererError.render("cannot write \(url.lastPathComponent)") }
        CGImageDestinationAddImage(d, image, [kCGImagePropertyDPIWidth: 144, kCGImagePropertyDPIHeight: 144] as CFDictionary)
        guard CGImageDestinationFinalize(d) else { throw RendererError.render("cannot write \(url.lastPathComponent)") }
    }

    /// Plain Metal scenes, without the interface around them.
    static func renderScenes(to folder: URL, only: String?) throws {
        let renderer = try Renderer(), builder = ShowcaseStages.builder(), size = SIMD2<Float>(2560, 1600)
        var options = RenderOptions()
        options.atmosphereSteps = 16
        func save(_ name: String, _ scene: @autoclosure () -> RenderScene) throws {
            if let only, !name.contains(only) { return }
            try writePNG(try renderer.image(scene(), width: 2560, height: 1600), to: folder.appendingPathComponent(name + ".png"))
            print("wrote \(name).png")
        }
        // Moments of a showcase that starts from Free Flight, in seconds from the start.
        if let list = value(after: "--showcase-times") {
            let m = AppModel(still: true)
            m.startShowcase()
            var now = 0.0
            for t in list.split(separator: ",").compactMap({ Double($0) }).sorted() {
                while now < t - 1e-9 { let d = min(1.0 / 60, t - now); m.playDeck(d); now += d }
                try save(String(format: "showcase-%06.1f", t), m.deckScene(size))
            }
            return
        }
        let sim = Simulation()
        try save("orrery", builder.orrery(sim, rig: .orrery, focus: .sol, size: size, options: options, clock: 40))
        try save("flight", builder.flight(sim, rig: .flight(.chase), size: size, options: options, clock: 40))
        try save("earth", builder.portrait(.earth, size: size, options: options, clock: 40, longitude: -88, latitude: 14, sun: [-0.86, 0.36, -0.42], fill: 0.80, sky: true))
        try save("ship", builder.shipPortrait(size: size, options: options, clock: 3, yaw: 0.75, pitch: 0.5, distance: 150, throttle: 1, heat: 0.5))
        for s in SurfaceScenes.shots {
            if let only, !("surface-" + s.name).contains(only) { continue }
            let sim = SurfaceScenes.simulation(s)
            try save("surface-" + s.name, builder.flight(sim, rig: s.rig, size: size, options: options, clock: 40))
        }
        for (name, sim, rig) in SurfaceScenes.flights + ShowcaseStages.cockpits + ImmersionStages.landings where only == nil || name.contains(only!) { let s = sim(); try save(name, builder.flight(s, rig: rig, size: size, options: options, clock: 40)) }
        for (name, scene) in skyScenes(builder, size: size, options: options) { try save(name, scene(0)) }
        for (name, model) in exploreScenes() where only == nil || name.contains(only!) { try save(name, model().deckScene(size)) }
        for (name, model) in ShowcaseStages.pictures() + ImmersionStages.pictures() where only == nil || name.contains(only!) { try save(name, model().deckScene(size)) }
        for (name, make) in VoyageStages.scenes(builder, size: size, options: options, only: only) { let scene = make(); try save(name, scene(0)) }
        for (name, make) in CinemaStages.scenes(builder, size: size, options: options, only: only) { let scene = make(); try save("cinema-" + name, scene(0)) }
        for (name, make) in ObservatoryStages.scenes(builder, size: size, options: options) where only == nil || name.contains(only!) { let scene = make(); try save(name.replacingOccurrences(of: " ", with: "-").replacingOccurrences(of: ",", with: ""), scene(0)) }
        let scope = Simulation()
        for id in [BodyID.saturn, .jupiter, .moon, .pluto] {
            let power = Telescope.fitting(arcseconds: SceneBuilder.telescopeWidth(id, from: scope.shipState.position, in: scope.ephemeris))
            try save("scope-" + id.rawValue, builder.telescope(scope, target: id, power: power, size: size, options: options, clock: 40))
        }
        for id in BodyID.allCases { try save("body-" + id.rawValue, builder.portrait(id, size: size, options: options, clock: 40, longitude: id == .moon || id == .pluto ? 180 : id == .jupiter ? 126 : id == .mars ? -70 : 20, sun: [-0.62, 0.32, 0.72])) }
    }

    /// The views added in Sim Phase 1, each at the moment that shows it.
    static func skyScenes(_ builder: SceneBuilder, size: SIMD2<Float>, options: RenderOptions) -> [(String, (Double) -> RenderScene)] {
        let start = SimulationTime.campaignStart
        let lunar = SkyEvents.eclipse(on: .moon, by: .earth, after: start)?.time ?? start, solar = SkyEvents.eclipse(on: .earth, by: .moon, after: start)?.time ?? start, io = SkyEvents.eclipse(on: .jupiter, by: .io, after: start)?.time ?? start
        let halley = SkyEvents.perihelion(of: .halley, after: start)?.time ?? start
        return [
            ("sky-lunar-eclipse", { builder.closeUp(.moon, at: lunar + 2400, phase: 8, size: size, options: options, clock: 40 + $0) }),
            ("sky-solar-eclipse", { builder.closeUp(.earth, at: solar, phase: 25, tilt: 8, fill: 0.8, size: size, options: options, clock: 40 + $0) }),
            ("sky-io-shadow", { builder.closeUp(.jupiter, at: io, phase: 18, fill: 0.8, size: size, options: options, clock: 40 + $0) }),
            ("sky-saturn", { builder.closeUp(.saturn, at: start, phase: 48, tilt: 12, fill: 0.9, size: size, options: options, clock: 40 + $0) }),
            ("sky-saturn-backlit", { builder.closeUp(.saturn, at: start, phase: 158, tilt: 14, fill: 0.9, size: size, options: options, clock: 40 + $0) }),
            ("sky-jupiter-rings", { builder.closeUp(.jupiter, at: start, phase: 172, tilt: 3.2, fill: 0.62, size: size, options: options, clock: 40 + $0) }),
            ("sky-enceladus", { builder.closeUp(.enceladus, at: start, phase: 146, tilt: -6, fill: 0.42, size: size, options: options, clock: 40 + $0) }),
            ("sky-europa", { builder.closeUp(.europa, at: start, phase: 140, tilt: -8, fill: 0.74, size: size, options: options, clock: 40 + $0) }),
            ("sky-aurora-earth", { builder.closeUp(.earth, at: start + 190 * 86400, phase: 150, tilt: 38, fill: 0.8, size: size, options: options, clock: 40 + $0) }),
            ("sky-aurora-limb", { builder.closeUp(.earth, at: start + 190 * 86400, phase: 165, tilt: 62, distance: 7900, aim: Vec3(0, 0, 0), size: size, options: options, clock: 40 + $0, fieldOfView: 62) }),
            ("sky-aurora-jupiter", { builder.closeUp(.jupiter, at: start, phase: 125, tilt: 32, fill: 0.8, size: size, options: options, clock: 40 + $0) }),
            ("sky-aurora-saturn", { builder.closeUp(.saturn, at: start, phase: 130, tilt: 30, fill: 1.5, size: size, options: options, clock: 40 + $0) }),
            ("sky-aurora-uranus", { builder.closeUp(.uranus, at: start, phase: 120, tilt: 10, fill: 0.8, size: size, options: options, clock: 40 + $0) }),
            ("sky-comet", { builder.closeUp(.halley, at: halley + 18 * 86400, phase: 100, tilt: 50, distance: 7.0e7, aim: Vec3.zero + CometTails(.halley, in: EphemerisSnapshot(time: halley + 18 * 86400)).ion * 0.42, size: size, options: options, clock: 40 + $0, fieldOfView: 34) }),
            ("sky-comet-near", { builder.closeUp(.halley, at: halley + 18 * 86400, phase: 60, tilt: 20, distance: 2.5e6, size: size, options: options, clock: 40 + $0, fieldOfView: 40) }),
            ("sky-comet-nucleus", { builder.closeUp(.halley, at: halley + 18 * 86400, phase: 60, tilt: 10, fill: 0.5, size: size, options: options, clock: 40 + $0) })
        ]
    }

    /// Every leg of the showcase near its start and its end, and every seat of every preset.
    static func exploreScenes() -> [(String, () -> AppModel)] {
        let tour = ShowcaseTour.standard
        var list: [(String, () -> AppModel)] = []
        for i in tour.legs.indices {
            let stop = tour.stopOfLeg[i], leg = i - tour.firstLeg(ofStop: stop)
            for (part, share) in [("a", 0.12), ("b", 0.92)] { list.append((String(format: "tour-%02d-%d%@", stop + 1, leg + 1, part), { let m = AppModel(still: true); m.holdShowcase(stop: stop, leg: leg, share: share); return m })) }
        }
        for p in ExplorationPreset.allCases {
            for v in 0..<max(1, p.views.count) { list.append(("preset-\(p.rawValue)-\(v + 1)", { let m = AppModel(still: true); m.explore(p); m.chooseView(v); return m })) }
        }
        return list
    }

    /// The app icon, 1024 pixels: the ship climbing past the Earth's limb.
    static func renderIcon(to url: URL) throws {
        let renderer = try Renderer(), builder = ShowcaseStages.builder(), size = SIMD2<Float>(1648, 1648)
        var o = RenderOptions()
        o.atmosphereSteps = 24; o.bloom = 0.5
        let planet = try renderer.image(builder.portrait(.earth, size: size, options: o, clock: 40, longitude: -92, latitude: 8, sun: [-0.80, 0.52, -0.12], fill: 1.22, shift: [0.30, -0.62], sky: true), width: 1648, height: 1648)
        let ship = try renderer.image(builder.shipPortrait(size: size, options: o, clock: 3, yaw: -0.62, pitch: 0.52, distance: 132, throttle: 0.9, heat: 0.3), width: 1648, height: 1648, transparent: true)
        guard let c = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw RendererError.render("no icon canvas") }
        c.interpolationQuality = .high
        let box = CGRect(x: 100, y: 100, width: 824, height: 824), shape = CGPath(roundedRect: box, cornerWidth: 185, cornerHeight: 185, transform: nil)
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: CGColor(gray: 0, alpha: 0.45))
        c.addPath(shape); c.setFillColor(CGColor(red: 0.01, green: 0.02, blue: 0.05, alpha: 1)); c.fillPath()
        c.restoreGState()
        c.addPath(shape); c.clip()
        c.draw(planet, in: box)
        c.saveGState()
        c.translateBy(x: 520, y: 540); c.rotate(by: 0.60)
        c.draw(ship, in: CGRect(x: -400, y: -400, width: 800, height: 800))
        c.restoreGState()
        c.addPath(CGPath(roundedRect: box.insetBy(dx: 2, dy: 2), cornerWidth: 183, cornerHeight: 183, transform: nil))
        c.setStrokeColor(CGColor(red: 0.6, green: 0.8, blue: 1, alpha: 0.35)); c.setLineWidth(4); c.strokePath()
        guard let image = c.makeImage() else { throw RendererError.render("no icon") }
        try writePNG(image, to: url)
        print("wrote \(url.lastPathComponent)")
    }

    /// Replays a recorded flight and checks that it ends in exactly the same state.
    static func verifyRecording(_ url: URL) throws {
        let recording = try JSONDecoder().decode(FlightRecording.self, from: Data(contentsOf: url))
        print("\(recording.frames.count) frames, \(recording.commands.count) commands")
        guard recording.verify() else { throw RendererError.render("The replay ended in a different state") }
        print("Replay matches: \(recording.finalDigest ?? "")")
    }

    /// Times whole frames on the GPU: finished pictures, one after another, with nothing shown on screen.
    static func benchmark(frames: Int, extended: Bool = false, format: String? = nil) throws {
        // The app draws on a thread of this quality, so the measurement does too.
        pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0)
        let renderer = try Renderer(), builder = ShowcaseStages.builder(), size = SIMD2<Float>(2560, 1600)
        let recordPath = value(after: "--record-frames")
        let spikeLimit = value(after: "--fail-on-spike").flatMap(Double.init)
        let spikeRepeat = max(1, value(after: "--spike-repeat").flatMap(Int.init) ?? 1)
        let profiler = try recordPath.map { try FrameProfiler(outputPath: $0) }
        renderer.profiler = profiler
        var worstInFlightMs = 0.0
        var worstInFlightScene = ""
        // Particle steps overlap the drawing, as they do in the app, and none is left out.
        builder.particles.runsAhead = true; builder.particles.nonBlockingInit = true
        let caps = DisplayPacing.detectCapabilities(device: renderer.device)
        let hw = HardwareProfile.detect(capabilities: caps)
        let tierArg = value(after: "--tier")?.lowercased() ?? "classic"
        let profile: RenderQualityProfile = {
            switch tierArg {
            case "auto", "automatic": return RenderQualityProfile.forTier(hw.defaultTier)
            case "essential": return .essential
            case "balanced": return .balanced
            case "high": return .high
            case "high120": return .high120
            default: return .classic
            }
        }()
        let backendArg = value(after: "--backend")?.lowercased() ?? "cpu"
        if backendArg == "mlx" {
            builder.particles.engine = ComputeBackends.particles(.gpu)
        }
        renderer.applyQualityProfile(profile)
        let options = GraphicsSettings().options(showOrbits: true, showTrajectory: true, showMarkers: true, profile: profile)
        print("Heliora Metal benchmark · \(renderer.device.name) · 2560x1600 · \(frames) frames a scene · \(profile.samples)x MSAA · tier \(profile.name) (auto \(hw.defaultTier.title)) · particles and sweeps on \(builder.particles.engine.name)")
        renderer.passClock?.isOn = !CommandLine.arguments.contains("--no-pass-times")
        let sim = Simulation()
        let fmt = format?.lowercased()
        if fmt == "csv" { print(BenchmarkRecord.csvHeader) }
        func emit(_ stats: FrameStatistics, set: BenchmarkRecord.SceneSet, ramMB: Double, terrainMB: Double, passes: [FramePass: Double]) throws {
            let rec = BenchmarkRecord(
                scene: stats.name, set: set, device: stats.device, width: stats.width, height: stats.height, frames: stats.frames,
                avgMs: stats.average, p50Ms: stats.p50, p95Ms: stats.p95, p99Ms: stats.p99, maxMs: stats.worst,
                gpuAvgMs: stats.gpuAverage, fps: stats.framesPerSecond, ramMB: ramMB, terrainMB: terrainMB
            )
            if fmt == "json" {
                print(try rec.jsonLine())
            } else if fmt == "csv" {
                print(rec.csvLine)
            } else {
                print(stats.line + String(format: " | ram %.0f MB | terrain %.1f MB | ", ramMB, terrainMB) + FramePass.allCases.compactMap { p in passes[p].map { String(format: "%@ %.2f", p.rawValue, $0) } }.joined(separator: ", "))
            }
        }
        func run(_ name: String, _ scene: @escaping (Int) -> RenderScene, warmup: Int = 30, set: BenchmarkRecord.SceneSet = .extended) throws {
            for rep in 0..<spikeRepeat {
                let label = spikeRepeat > 1 ? "\(name) [run \(rep + 1)]" : name
                renderer.passClock?.reset()
                let stats = try renderer.benchmark(name: label, width: 2560, height: 1600, frames: frames, warmup: warmup, scale: profile.internalScale, scene: scene)
                if stats.worst > worstInFlightMs { worstInFlightMs = stats.worst; worstInFlightScene = label }
                let t = renderer.passClock?.times.passes ?? [:]
                let ramMB = Double(PerformanceBudget.processFootprintBytes()) / (1024 * 1024)
                let terrainMB = Double(renderer.terrainCacheBytes) / (1024 * 1024)
                try emit(stats, set: set, ramMB: ramMB, terrainMB: terrainMB, passes: t)
            }
        }
        func core(_ name: String, _ scene: @escaping (Int) -> RenderScene) throws {
            if value(after: "--only").map(name.contains) ?? true {
                let s: BenchmarkRecord.SceneSet = BenchmarkCatalog.coreScenes.contains(name) ? .core : .extended
                try run(name, scene, set: s)
            }
        }
        try core("Flight, low Earth orbit") { i in sim.step(realSeconds: 1 / 60); var rig = CameraRig.flight(.chase); rig.yaw += Double(i) * 0.004; return builder.flight(sim, rig: rig, size: size, options: options, clock: Double(i) / 60) }
        try core("Solar Orrery") { i in var rig = CameraRig.orrery; rig.yaw += Double(i) * 0.002; return builder.orrery(sim, rig: rig, focus: .sol, size: size, options: options, clock: Double(i) / 60) }
        // The same views with full systems: folded and moving radiators, damage, radar and a dozen tracks.
        let game = Simulation()
        game.issue(.newFlight(.fullSystems)); game.issue(.radar(true)); game.issue(.lidar(true)); game.issue(.launchDrone)
        for _ in 0..<1500 { game.step(realSeconds: 1 / 60) }
        game.issue(.track(game.systems.tracks.first?.id)); game.issue(.damageDrill); game.issue(.throttle(0.6))
        try core("Flight, full systems") { i in if i % 240 == 0 { game.issue(.radiators(i % 480 == 0 ? 0 : 1)) }; game.step(realSeconds: 1 / 60); var rig = CameraRig.flight(.chase); rig.yaw += Double(i) * 0.004; return builder.flight(game, rig: rig, size: size, options: options, clock: Double(i) / 60) }
        try core("Solar Orrery with contacts") { i in game.step(realSeconds: 1 / 60); var rig = CameraRig.orrery; rig.yaw += Double(i) * 0.002; return builder.orrery(game, rig: rig, focus: .sol, size: size, options: options, clock: Double(i) / 60) }
        try core("Earth, full screen") { i in builder.portrait(.earth, size: size, options: options, clock: Double(i) / 60, longitude: Double(i) * 0.1, sun: [-0.62, 0.32, 0.72], fill: 0.9, sky: true) }
        try core("Saturn and its rings") { i in builder.portrait(.saturn, size: size, options: options, clock: Double(i) / 60, longitude: Double(i) * 0.1, latitude: 18, sun: [-0.62, 0.32, 0.72], fill: 0.95, sky: true) }
        try core("Jovian System (GRS, Aurora & Io Torus)") { i in builder.jovianShowcase(mode: .auroraAndGRS, at: SimulationTime(seconds: SimulationTime.campaignStart.seconds + 3.2 * 3600 + Double(i) * 12), size: size, options: options, clock: Double(i) / 60) }
        try core("Jovian System (Io Plasma Torus)") { i in builder.jovianShowcase(mode: .ioPlasmaTorus, at: SimulationTime(seconds: SimulationTime.campaignStart.seconds + 11.4 * 3600 + Double(i) * 12), size: size, options: options, clock: Double(i) / 60) }
        // Sim Phase 2.
        for (name, scene) in SurfaceScenes.timed(builder, size: size, options: options) {
            if let only = value(after: "--only"), !name.contains(only) { continue }
            try run(name, scene, warmup: 220)
        }
        // Voyages, docking and probes.
        for (name, make) in VoyageStages.timed(builder, size: size, options: options) {
            if let only = value(after: "--only"), !name.contains(only), only != "1.4.0" { continue }
            try run(name, make(), warmup: 60)
        }
        // Light on the hull, exhaust, entry gas and close views of the worlds.
        for (name, make) in CinemaStages.scenes(builder, size: size, options: options) {
            if let only = value(after: "--only"), !("cinema-" + name).contains(only) { continue }
            let scene = make()
            try run("cinema " + name) { i in scene(Double(i) / 60) }
        }
        // The real sky.
        for (name, make) in ObservatoryStages.scenes(builder, size: size, options: options) {
            if let only = value(after: "--only"), !name.contains(only) { continue }
            let scene = make()
            try run(name) { i in scene(Double(i) / 60) }
        }
        if value(after: "--only").map("Jupiter's rings, backlit".contains) ?? true { try run("Jupiter's rings, backlit") { i in builder.closeUp(.jupiter, at: SimulationTime.campaignStart, phase: 172, tilt: 3.2, fill: 0.62, size: size, options: options, clock: Double(i) / 60) } }
        // Sim Phase 3: the tour in real time at its heavier stops, the whole tour in fast motion, every preset, and all overlays at once.
        var drive: AppModel?
        func deck(_ name: String, step: Double = 1 / 60, _ prepare: (AppModel) -> Void) throws {
            if let only = value(after: "--only"), !name.contains(only) { return }
            let m = AppModel(still: true)
            m.settings.graphics.qualityTier = QualityTierChoice(rawValue: profile.tier.rawValue) ?? .automatic
            m.settings.graphics.samples = profile.samples
            // The app draws the plot beside the scene on another thread, so it is not part of a frame.
            m.sweep.drawsPlot = false; m.overlapCompute()
            prepare(m)
            try run(name) { i in if let d = drive { d.stepOutside(step, forward: 1, right: 0, turn: 0.2, fast: false) }; m.playDeck(step); return m.deckScene(size, clock: Double(i) / 60) }
            if let c = m.computeLine { print("  " + c) }
        }
        let tour = ShowcaseTour.standard
        try deck("Showcase, whole tour in fast motion", step: tour.duration / Double(frames + 30)) { $0.holdShowcase(stop: 0, share: 0) }
        try deck("Showcase, Earthrise") { $0.holdShowcase(stop: 1, leg: 1, share: 0.1) }
        for (stop, leg, share) in [(1, 0, 0.1), (2, 0, 0.1), (4, 0, 0.98), (5, 0, 0.1), (6, 0, 0.1), (8, 1, 0.2)] { try deck("Showcase, \(tour.stops[stop].title.lowercased().replacingOccurrences(of: "earth", with: "Earth"))") { $0.holdShowcase(stop: stop, leg: leg, share: share) } }
        for p in ExplorationPreset.allCases { try deck("Preset, \(p.title)") { $0.explore(p) } }
        // The showpieces from their other seats, and the flight deck in every kind of place.
        for p in ExplorationPreset.showpieces { for seat in 1...2 { try deck("Preset, \(p.title), seat \(seat + 1)") { $0.explore(p); $0.chooseView(seat) } } }
        for p in [ExplorationPreset.auroras, .volcanoes, .cometTails] { for seat in p.seats.indices.dropFirst() { try deck("Preset, \(p.title), seat \(seat + 1)") { $0.explore(p); $0.chooseView(seat) } } }
        // Landings that blow the dust away while they are timed, a drive over the ground and the arrival through the air.
        for (name, sim, rig) in ImmersionStages.landings { let s = sim(); try core(name.replacingOccurrences(of: "v190-", with: "")) { i in s.step(realSeconds: 1 / 60); return builder.flight(s, rig: rig, size: size, options: options, clock: Double(i) / 60) } }
        for mode in Excursion.Mode.allCases { try deck("Outside, \(mode.title.lowercased())") { m in SurfaceScenes.stage(m.simulation, .init("", .mars, -14.57, 175.47, sun: 22, exact: true)); m.goOutside(mode); drive = m } }
        drive = nil
        for seat in AerobrakeView.Seat.allCases {
            let load = Aerodynamics.loading(mass: 420_000, angle: 40), pass = AerobrakePass(.mars, height: 44, excess: 3, loading: load); var view = AerobrakeView(pass: pass, corridor: 40...48, goal: 450); view.seat = seat
            try core("Aerobraking, \(seat.title.lowercased())") { i in view.yaw = Double(i) * 0.002; return builder.aerobrake(view, at: sim.time, size: size, options: options, clock: Double(i) / 60) }
        }
        for (name, sim, rig) in ShowcaseStages.cockpits { let s = sim(); try core(name) { i in s.step(realSeconds: 1 / 60); return builder.flight(s, rig: rig, size: size, options: options, clock: Double(i) / 60) } }
        // The orbit presets on their other seats, with every overlay, and while a month runs past.
        for p in [ExplorationPreset.sunSynchronous, .molniya, .solarSail] {
            for seat in 1...2 { try deck("Preset, \(p.title), seat \(seat + 1)") { $0.explore(p); $0.chooseView(seat) } }
            try deck("Preset, \(p.title), all overlays") { $0.explore(p); $0.science = .all }
            var ahead: AppModel?
            try deck("Preset, \(p.title), 30 days ahead") { $0.runsLapseLive = true; $0.explore(p); $0.lapse(days: 30); ahead = $0 }
            print(String(format: "  %.0f of 30 days flown in these frames", ahead?.flownRates?.days ?? 0))
        }
        try deck("Orbit map with J2, sunlight and a drifting probe") { PerturbationStages.probe($0) }
        try deck("Showcase, Saturn with all overlays") { $0.settings.science = .all; $0.holdShowcase(stop: 5, share: 0.1) }
        try deck("Preset, Galilean moons with all overlays") { $0.explore(.galilean); $0.chooseView(1); $0.science = .all }
        let ground = renderer.terrainUse
        print(String(format: "terrain cache %.0f MB, %d tiles held | sky and clouds %.0f MB", Double(ground.bytes) / 1048576, ground.held, Double(renderer.skyBytes) / 1048576))
        if value(after: "--only") != nil && !extended { return }
        // Sim Phase 1.
        let sky = Dictionary(uniqueKeysWithValues: skyScenes(builder, size: size, options: options))
        for (name, key) in [("Lunar eclipse", "sky-lunar-eclipse"), ("Io shadow on Jupiter", "sky-io-shadow"), ("Saturn, backlit rings", "sky-saturn-backlit"), ("Enceladus plumes", "sky-enceladus"), ("Earth aurora", "sky-aurora-earth"), ("Halley, both tails", "sky-comet"), ("Halley, near the coma", "sky-comet-near")] {
            if let only = value(after: "--only"), !name.contains(only) { continue }
            try run(name) { i in sky[key]!(Double(i) / 60) }
        }
        let scope = SIMD2<Float>(452, 290), saturn = Telescope.fitting(arcseconds: SceneBuilder.telescopeWidth(.saturn, from: sim.shipState.position, in: sim.ephemeris))
        if value(after: "--only").map("Telescope, full screen".contains) ?? true {
            try run("Telescope, full screen") { i in builder.telescope(sim, target: .saturn, power: saturn, size: size, options: options, clock: Double(i) / 60) }
        }
        if value(after: "--only").map("Flight Deck with telescope inset".contains) ?? true {
            let stats = try renderer.benchmark(name: "Flight Deck with telescope inset", width: 2560, height: 1600, frames: frames, inset: (SIMD2(452, 290), { i in builder.telescope(sim, target: .saturn, power: saturn, size: scope, options: options, clock: Double(i) / 60) })) { i in
                sim.step(realSeconds: 1 / 60)
                var rig = CameraRig.flight(.chase)
                rig.yaw += Double(i) * 0.004
                return builder.flight(sim, rig: rig, size: size, options: options, clock: Double(i) / 60)
            }
            let ramMB = Double(PerformanceBudget.processFootprintBytes()) / (1024 * 1024)
            let terrainMB = Double(renderer.terrainCacheBytes) / (1024 * 1024)
            try emit(stats, set: .extended, ramMB: ramMB, terrainMB: terrainMB, passes: [:])
        }
        // The orrery with Halley's tails and the Lagrange points on show.
        if value(after: "--only").map("Solar Orrery with comet tails".contains) ?? true {
            let comet = Simulation()
            comet.issue(.jump((SkyEvents.perihelion(of: .halley, after: comet.time)?.time ?? comet.time) + -24 * 86400)); comet.step(realSeconds: 1 / 60)
            try run("Solar Orrery with comet tails") { i in var rig = CameraRig.orrery; rig.distance = 52; rig.yaw += Double(i) * 0.002; return builder.orrery(comet, rig: rig, focus: .sol, size: size, options: options, clock: Double(i) / 60) }
        }
        if let profiler {
            profiler.flush()
            let s = profiler.summary(rendererInitMs: renderer.initMilliseconds, framePathPipelineCompiles: renderer.framePathPipelineCompiles, budgetMs: spikeLimit ?? 16.7)
            let msg = String(format: "cold-start summary: init=%.2f ms firstFrame=%.2f ms warmupWorst=%.2f ms inFlightWorst=%.2f ms pipelineCompiles=%d spikes=%d\n", s.rendererInitMs, s.firstFrameMs, s.warmupWorstMs, s.inFlightWorstMs, s.framePathPipelineCompiles, s.spikesOverBudget)
            FileHandle.standardError.write(Data(msg.utf8))
        }
        if let spikeLimit, worstInFlightMs >= spikeLimit {
            throw RendererError.render(String(format: "Spike regression: %@ reached %.2f ms (limit %.2f ms)", worstInFlightScene, worstInFlightMs, spikeLimit))
        }
    }
}
