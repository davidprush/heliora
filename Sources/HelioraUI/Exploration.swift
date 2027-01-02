import AppKit
import Foundation
import HelioraCore
import HelioraInput
import HelioraMetal
import QuartzCore
import simd
import SwiftUI

/// What the Flight Deck shows: the crew's own flight, the showcase tour, or a preset.
public enum DeckScene: Hashable, Sendable {
    case flight, showcase, preset(ExplorationPreset)
    var preset: ExplorationPreset? { if case .preset(let p) = self { p } else { nil } }
}

/// The caption card of the showcase, sampled ten times a second.
struct TourCard {
    var stop = 0, total = 1, title = "", caption = "", time = ""
    var isTravelling = false, isPaused = false
    var elapsed = 0.0, remaining = 0.0, progress = 0.0
    /// Start and end of each stop as shares of the tour.
    var marks: [ClosedRange<Double>] = []
    var facts: [Fact] = []
    struct Fact: Identifiable { var name: String, value: String; var id: String { name } }
}

/// Values behind the science overlays, sampled ten times a second.
struct ScienceNow {
    var subject = BodyID.earth
    var orbit: OrbitReadout?, shadow: ShadowReadout?
    /// From the camera to the subject in km, with the subject's radius and the field of view in degrees.
    var range = 1.0, radius = 1.0, field = 46.0, scaleOf = ""
    /// Distance of the scale bar. Large discs are measured at the side that faces the camera.
    var barRange: Double { range < 4 * radius ? max(range - radius, radius * 0.02) : range }
    /// Camera distance in the orrery, whose distances are compressed. Nil in real space.
    var orreryDistance: Double?
    /// Each Lagrange point with its range from the viewer.
    var points: [Point] = []
    struct Point: Identifiable { var id: LagrangeID, range: Double }
    /// Directions of Io, Europa and Ganymede from Jupiter.
    var angles: [Double] = []
    var time = "", warp = 1.0, isPaused = false
    /// Numbers that go with a preset.
    var facts: [TourCard.Fact] = []
    /// The small forces on the ship, and on the chosen probe.
    var forces: PerturbationReadout?
    var probe: (name: String, telemetry: ProbeTelemetry)?
}

final class ExploreStore: ObservableObject {
    @Published var tour = TourCard()
    @Published var science = ScienceNow()
}

/// The parts of a tour or a preset that change with every frame. They are not published, so the interface stays light.
struct StageState {
    var director = TourDirector()
    /// The observer's camera, and the glide between two of them.
    var shot: ViewShot?, from: ViewShot?, blend = 1.0
    var view = 0
    var rig = CameraRig.flight(.surface), orrery = CameraRig.orrery
    /// Start of an orbit preset, and the seconds it still has to run ahead.
    var start: OrbitStart?, lapse = 0.0
    var isCutting = false
    /// The path of a skim and the seconds along it. The live sweep counts its seconds here too.
    var skim: SkimFlight?, skimTime = 0.0
    var hidesMachine = false
    /// Pages of the flight deck in a preset.
    var pages = CockpitPage.standard
}

extension AppModel {
    /// The flight that the Flight Deck shows and that commands go to. A tour or a preset flies a ship of its own, so the crew's flight stays as it was.
    var active: Simulation { deck == .flight || tab != .flight ? simulation : stage }
    public var isTouring: Bool { deck == .showcase }

    /// The overlays in use. A preset brings its own; everywhere else the crew's choice is kept.
    public var science: ScienceOverlays {
        get { deck.preset == nil ? settings.science : presetScience }
        set { if deck.preset == nil { settings.science = newValue } else { presetScience = newValue }; refresh() }
    }

    /// Constellations, grids and names on the sky, kept in the same way.
    public var sky: SkyOverlays {
        get { deck.preset == nil ? settings.sky : presetSky }
        set { if deck.preset == nil { settings.sky = newValue } else { presetSky = newValue }; refresh() }
    }

    // MARK: Showcase

    /// Starts the tour with a glide from the crew's own camera, or ends it.
    public func toggleShowcase() { isTouring ? returnToFlight() : startShowcase() }
    public func startShowcase() {
        guard !isTouring, !run.isCutting else { return }
        let start = deck == .flight && tab == .flight ? cameraFrame() : nil
        func begin() {
            run.director = TourDirector(from: start); run.director.loops = settings.loopsTour
            tab = .flight; deck = .showcase
            notice = nil
            placeStage(); keepAwake(); refresh()
        }
        // From another page there is no camera to glide from, so the tour opens at its first stop.
        if start == nil { cut(begin) } else { begin() }
        sound.play(.click)
    }
    /// The crew's camera and ship as the first frame of the tour.
    private func cameraFrame() -> TourFrame {
        let s = simulation, p = SceneBuilder.flightPose(flightCamera, simulation: s), q = simd_quatd.looking(along: p.forward, up: p.up)
        return TourFrame(time: s.time, anchor: s.ship.reference, offset: p.position - s.ephemeris[s.ship.reference].position, attitude: q, fieldOfView: p.fieldOfView,
                         ship: q.inverse.act(s.shipState.position - p.position), shipAttitude: q.inverse * s.ship.attitude, throttle: s.driveThrottle)
    }
    public func nextStop() { guard isTouring else { return }; run.director.next(); afterTourCommand() }
    public func previousStop() { guard isTouring else { return }; run.director.previous(); afterTourCommand() }
    public func goToStop(_ i: Int) { guard isTouring else { return }; run.director.go(to: i); afterTourCommand() }
    public func toggleTourPause() { guard isTouring else { return }; run.director.isPaused.toggle(); afterTourCommand() }
    public func toggleTourLoop() { settings.loopsTour.toggle(); run.director.loops = settings.loopsTour; refresh() }
    private func afterTourCommand() { sound.play(.click); keepAwake(); placeStage(); refresh() }

    /// Holds the tour at one place for a still picture. Share runs from 0 to 1 over the stay.
    public func holdShowcase(stop: Int, leg: Int = 0, share: Double = 0.5) {
        tab = .flight; deck = .showcase
        run.director = TourDirector(); run.director.cut(toStop: stop, leg: leg, share: share)
        placeStage(); refresh()
    }

    // MARK: Presets

    /// Sets the camera, the target, the date and the overlays for a preset.
    public func explore(_ p: ExplorationPreset) {
        guard deck != .preset(p) || tab != .flight, !run.isCutting else { return }
        sound.play(.click)
        cut { [self] in
            tab = .flight; deck = .preset(p); presetScience = p.overlays; presetSky = p.sky; notice = nil
            stage.restore(SavedFlight(time: p.date, ship: simulation.ship, target: p.target))
            stage.issue(.pause(false)); stage.hold = .stabilize
            run.shot = p.views.first?.shot; run.from = nil; run.blend = 1; run.view = 0
            switch p.stage {
            case .observer: break
            case .orrery:
                run.orrery = .orrery
                let e = stage.ephemeris[.earth].position
                if p == .transferSweep { break }
                if p == .marsWindow { run.orrery.distance = 62; run.orrery.pitch = 1.02 } else { run.orrery.distance = 58; run.orrery.pitch = 1.12; run.orrery.yaw = atan2(e.y, e.x) - .pi / 2 }
            case .surface:
                // South of Everest, with the high ridge ahead, or low over the sea.
                if let place = p.landmark { stage.issue(.placeOver(place.body, p == .himalaya ? SurfacePoint(latitude: 27.70, longitude: 86.72) : SurfacePoint(place), height: p == .himalaya ? 1.6 : 1)); stage.issue(.target(p.target)) }
                run.rig = .flight(.surface)
                run.rig.yaw = p == .himalaya ? 2.6 : 1.0; run.rig.distance = p == .himalaya ? 90 : 74
                for _ in 0..<4 { stage.advance(by: 1.0 / 60) }
            case .orbit: beginOrbit(p)
            case .skim: run.skim = p.skim; run.skimTime = 0; run.rig = p.rig(0, in: stage.ephemeris, orbit: stage.ship.local); if let s = run.skim { stage.follow(s, at: 0) }
            }
            if p == .transferSweep {
                run.orrery.distance = 66; run.orrery.pitch = 0.92; run.orrery.yaw = 0.6; run.skimTime = 0
                sweep.route = SweepRoute.featured[0]; sweep.span = sweep.route.span; sweep.pick = nil; sweep.wait = 0; advanceSweep(0)
            }
            run.pages = p.isEntry ? [.attitude, .thermal, .propulsion] : CockpitPage.standard; excursion = nil
            stage.issue(.warp(p.warp))
            _ = stage.drainEvents()
            placeStage(); keepAwake(); refresh()
        }
    }
    /// Moves an observer to another good seat.
    public func chooseView(_ i: Int) {
        guard let p = deck.preset, p.seats.indices.contains(i) else { return }
        if p == .transferSweep {
            sound.play(.click); run.view = i; sweep.route = SweepRoute.featured[i]; sweep.span = sweep.route.span; sweep.pick = nil; run.orrery.distance = [66, 66, 124, 210][i]
            advanceSweep(0); refresh()
            return
        }
        if p.stage == .orbit || p.stage == .skim {
            sound.play(.click)
            cut { [self] in run.view = i; run.rig = p.rig(i, in: stage.ephemeris, orbit: stage.ship.local); refresh() }
            return
        }
        let to = p.views[i].shot
        run.view = i; sound.play(.click)
        guard !isStill, let now = run.shot, now.anchor == to.anchor else { cut { [self] in run.shot = to; run.from = nil; run.blend = 1; refresh() }; return }
        run.from = now; run.shot = to; run.blend = 0
        refresh()
    }

    // MARK: Leaving

    /// Goes back to the crew's own flight, exactly as it was left.
    public func returnToFlight() {
        guard deck != .flight, !run.isCutting else { return }
        sound.play(.click)
        cut { [self] in deck = .flight; keepAwake(); refresh() }
    }
    /// Leaves the tour or the preset and carries on flying from the place in the picture, at its date.
    public func flyFromHere() {
        guard deck != .flight, deck.preset?.isObservatory != true, !run.isCutting else { return }
        if deck == .preset(.transferSweep) { let days = sweep.wait; returnToFlight(); tab = .planner; sweep.wait = days; open(.sweep); return }
        let time = stage.time, preset = deck.preset, id = preset?.subject ?? run.director.current.subject, orbit = stage.ship.local, wanted = stage.perturbations, high = max(stage.readings.clearance, 0.3)
        cut { [self] in
            deck = .flight; keepAwake()
            guard order(.jump(time)) else { return }
            if let preset, preset.stage == .orbit {
                // The ship takes the same orbit, with the forces that make it work.
                forces = wanted
                guard order(.placeInOrbit(id, orbit)) else { return }
                if preset == .solarSail { order(.launchProbe(.prograde, speed: 0)) }
                flightCamera = .flight(.map); settings.science.forces = true
                order(.hold(.prograde)); order(.target(preset.target)); selected = preset.target
                show("On the \(preset.title.prefix(1).lowercased() + preset.title.dropFirst())")
                return
            }
            if preset == .ringSkim { visitRings(); return }
            if let p = preset, p.stage == .skim {
                let d = Catalog.body(id).orientation(at: time).inverse.act(orbit.position.normalizedOrZero)
                guard order(.placeOver(id, SurfacePoint(d), height: high)) else { return }
                flightCamera = .flight(.surface); order(.target(p.target)); selected = p.target; show("Over \(id.name). You have the ship."); return
            }
            if let place = preset?.landmark { visit(place) } else { visit(id) }
            order(.target(preset?.target ?? id)); selected = preset?.target ?? id
        }
    }
    /// A short fade to black around a change of scene. Still pictures change at once.
    private func cut(_ change: @escaping () -> Void) {
        guard !isStill, !isQuiet else { change(); return }
        run.isCutting = true
        withAnimation(.easeIn(duration: 0.24)) { curtain = 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.27) { [weak self] in
            guard let self else { return }
            self.run.isCutting = false
            change()
            withAnimation(.easeOut(duration: 0.7).delay(0.05)) { self.curtain = 0 }
        }
    }
    /// The display stays on while a tour plays.
    func keepAwake() {
        let wanted = isTouring && !run.director.isPaused && tab == .flight && !isStill && !isQuiet
        if wanted, awake == nil { awake = ProcessInfo.processInfo.beginActivity(options: [.idleDisplaySleepDisabled, .userInitiated], reason: "The showcase is playing") }
        if !wanted, let a = awake { ProcessInfo.processInfo.endActivity(a); awake = nil }
    }

    // MARK: Frames

    /// Moves the tour or the preset on by real seconds.
    func advanceStage(_ dt: Double) {
        switch deck {
        case .flight: return
        case .showcase:
            run.director.advance(by: dt)
            if run.director.isFinished { returnToFlight(); return }
        case .preset(let p):
            if run.blend < 1 { run.blend = min(1, run.blend + dt / 2.6) }
            // An observer only watches the clock. Near the ground the ship really flies.
            if p == .transferSweep { if !stage.isPaused { advanceSweep(dt) } } else if let s = run.skim, p.stage == .skim {
                if !stage.isPaused { run.skimTime += dt }
                // At its end the path starts again, behind a short fade.
                if run.skimTime >= s.seconds { if isStill || isQuiet { run.skimTime = 0 } else { run.skimTime = s.seconds; if !run.isCutting { cut { [self] in run.skimTime = 0 } } } }
                stage.follow(s, at: run.skimTime)
            } else if p.stage == .surface { stage.step(realSeconds: dt) } else if p.stage == .orbit { if !stage.isPaused { advanceOrbit(dt) } } else if !stage.isPaused { stage.setTime(stage.time + dt * stage.requestedWarp) }
        }
        placeStage()
    }
    /// The observer's camera now, with the glide from the last one.
    var currentShot: ViewShot? { run.shot.map { s in run.from.map { $0.mixed(with: s, Ease.quintic(run.blend)) } ?? s } }

    /// Puts the tour's or the observer's ship and clock where the picture needs them.
    private func placeStage() {
        if case .preset(let p) = deck, p.stage != .observer { return }
        guard let f = stageFrame() else { return }
        let sky = EphemerisSnapshot(time: f.time), local = f.offset + f.attitude.act(f.ship), warp = stage.requestedWarp, paused = stage.isPaused
        var ship = stage.ship
        ship.reference = f.anchor
        ship.local = StateVector(position: local, velocity: local.anyPerpendicular * (Catalog.body(f.anchor).mu / max(local.length, 1)).squareRoot())
        ship.attitude = (f.attitude * f.shipAttitude).normalized
        ship.throttle = f.throttle; ship.propellant = 0.9 * stage.specification.propellantCapacity; ship.radiatorTemperature = 620 + 260 * f.throttle
        stage.restore(SavedFlight(time: sky.time, ship: ship, target: stage.target))
        if stage.requestedWarp != warp { stage.issue(.warp(warp)) }
        if stage.isPaused != paused { stage.issue(.pause(paused)) }
    }
    private func stageFrame() -> TourFrame? {
        if isTouring { return run.director.frame() }
        guard let shot = currentShot else { return nil }
        let v = shot.viewpoint(in: stage.ephemeris)
        return TourFrame(time: stage.time, anchor: shot.anchor, offset: v.position - stage.ephemeris[shot.anchor].position, attitude: v.attitude, fieldOfView: v.fieldOfView)
    }
    /// The camera of the tour or of the observer. Nil when the ship's own camera is used.
    var stagePose: CameraPose? {
        guard deck != .flight, deck.preset.map({ $0.stage == .observer }) ?? true, let f = stageFrame() else { return nil }
        return CameraPose(position: f.position(in: stage.ephemeris), forward: f.forward, up: f.up, fieldOfView: f.fieldOfView, near: 0.002)
    }

    func fitted(_ rig: CameraRig, _ points: CGSize?) -> CameraRig {
        guard rig.preset == .cockpit, let points else { return rig }
        var r = rig; r.fieldOfView = CockpitFit.fieldOfView(rig.fieldOfView, width: points.width, height: points.height); return r
    }
    func stageScene(_ size: SIMD2<Float>, points: CGSize? = nil) -> RenderScene {
        var o = options
        let time = isStill ? stillClock : clock
        switch deck {
        case .preset(let p) where p.stage == .orrery:
            o.showOrbits = true; o.showMarkers = true; o.showTrajectory = true; o.showNavigation = false
            return scenes.orrery(stage, rig: run.orrery, focus: .sol, plan: p == .marsWindow ? ExplorationPreset.marsPlan : nil, voyage: p == .transferSweep ? sweep.plan : nil, nearby: p == .transferSweep ? sweep.nearby : [], size: size, options: o, clock: time)
        case .preset(let p) where p.stage == .skim:
            o.showNavigation = false; o.showSwarm = false; o.showOrbits = false; o.showTrajectory = false; o.showMarkers = false; o.showStations = false; o.showFlightDeck = true; o.showParticles = true
            return scenes.flight(stage, rig: fitted(run.rig, points), pose: stillPose, size: size, options: o, clock: time)
        case .preset(let p) where p.stage == .surface:
            return scenes.flight(stage, rig: run.rig, pose: stillPose, size: size, options: o, clock: time)
        case .preset(let p) where p.stage == .orbit:
            o.showSwarm = false; o.showOrbits = false; o.showStations = false; o.showTrajectory = true; o.showMarkers = true
            o.overlays.fixedOrbit = p == .sunSynchronous ? run.start?.state : nil
            scenes.groundTrackTurns = p == .molniya ? 2 : 0
            defer { scenes.groundTrackTurns = 0 }
            return scenes.flight(stage, rig: run.rig, pose: stillPose, size: size, options: o, clock: time)
        default:
            o.showNavigation = false; o.showSwarm = false; o.showTrajectory = false; o.showMarkers = true
            if isTouring {
                let glow = run.director.orbitGlow
                o.showOrbits = glow > 0.001; o.orbitGlow = 3 * glow
                if run.director.current.showsPoints, !run.director.isTravelling { o.overlays.points = true }
            } else if deck.preset?.isObservatory == true {
                // Only the sky, and the names of the worlds in it.
                o.showOrbits = false; o.showStations = false; o.showBelt = false; o.showMarkers = deck.preset == .zodiac
            } else if let p = deck.preset, [.auroras, .volcanoes, .cometTails].contains(p) {
                o.showOrbits = false; o.showStations = false; o.showBelt = false; o.showParticles = true
            } else { o.showOrbits = true; o.orbitGlow = 0.8 }
            return scenes.flight(stage, rig: .flight(.chase), pose: stagePose, size: size, options: o, clock: time)
        }
    }

    /// The Flight Deck's picture without the interface, for still pictures and measurements.
    public func deckScene(_ size: SIMD2<Float>, clock: Double = 40) -> RenderScene {
        stillClock = clock
        updateCabin(0)
        if deck == .flight, let mode = activeJovianViewMode { return scenes.jovianShowcase(mode: mode, at: jovianShowcaseTime, size: size, options: outsideOptions, clock: clock) }
        var scene = deck == .flight ? scenes.flight(simulation, rig: flightCamera, pose: stillPose ?? outsidePose, size: size, options: outsideOptions, clock: clock) : stageScene(size)
        if scene.options.allowSceneDetailReduction {
            if case .preset(let p) = deck, p == .auroras || p == .entryEarth || p == .entryVenus {
                scene.detailScale = 0.84
            }
            if case .showcase = deck, ShowcaseTour.standard.stops.indices.contains(run.director.stop), ShowcaseTour.standard.stops[run.director.stop].title == "The outer frontier" {
                scene.detailScale = 0.84
            }
        }
        return scene
    }

    /// Puts a moving scene at a moment, for still pictures.
    public func holdScene(at seconds: Double) { run.skimTime = seconds; advanceStage(0); refresh() }
    /// Plays the tour or the preset on by real seconds without a window.
    public func playDeck(_ seconds: Double) { advanceStage(seconds) }
    /// Brings every number on the panels up to date, for still pictures.
    public func refreshNow() { refresh() }
    /// Seconds into the tour, with the flights between the stops.
    public var tourElapsed: Double { run.director.elapsed }
    public var tourStop: Int { run.director.stop }
    public var isTourPaused: Bool { run.director.isPaused }

    // MARK: Mouse

    func dragDeck(_ x: Double, _ y: Double) {
        switch deck {
        case .flight: if isOutside { excursion?.turn(-x * 0.0032, y * 0.0032) } else { flightCamera.drag(x: x, y: y) }
        case .showcase: break
        case .preset(let p):
            switch p.stage {
            case .observer: guard run.blend >= 1 else { return }; run.shot?.drag(yaw: -x * 0.005, pitch: y * 0.005)
            case .orrery: run.orrery.drag(x: x, y: y)
            case .surface, .orbit, .skim: run.rig.drag(x: x, y: y)
            }
        }
    }
    func zoomDeck(_ by: Double) {
        switch deck {
        case .flight: if isOutside { outsideField = (outsideField * by).clamped(18, 80) } else { flightCamera.zoom(by, in: 60...4000) }
        case .showcase: break
        case .preset(let p):
            switch p.stage {
            case .observer: guard run.blend >= 1 else { return }; run.shot?.zoom(by)
            case .orrery: run.orrery.zoom(by, in: 6...320)
            case .surface, .orbit, .skim: run.rig.zoom(by, in: 60...4000)
            }
        }
    }

    // MARK: Values

    /// The body whose numbers the science cards show.
    public var scienceSubject: BodyID {
        switch deck { case .flight: simulation.target == .sol ? simulation.ship.reference : simulation.target; case .showcase: run.director.current.subject; case .preset(let p): p.stage == .observer && !p.isObservatory && [.auroras, .volcanoes].contains(p) ? run.shot?.anchor ?? p.subject : p.subject }
    }
    /// The body whose orbit is shown. The resonance is about Io's orbit, not Jupiter's.
    private var orbitSubject: BodyID { deck == .preset(.galilean) ? .io : scienceSubject }
    /// What the 3D view draws for the chosen overlays.
    func sceneOverlays() -> SceneOverlays {
        let s = science, id = scienceSubject
        // The rings and the shadow cones belong to the body that the camera is at.
        let home = deck == .flight ? simulation.ship.reference : id
        return SceneOverlays(points: s.points, orbitOf: s.orbit && deck.preset?.stage != .orbit ? orbitSubject : nil, shadowsOf: s.shadow ? home : nil, forces: s.forces)
    }

    func refreshExploration() {
        let wants = science
        guard deck != .flight || !wants.isEmpty else { return }
        let s = active, sky = s.ephemeris, id = scienceSubject
        var now = ScienceNow()
        now.subject = id; now.time = s.time.label; now.warp = s.requestedWarp; now.isPaused = isTouring ? run.director.isPaused : s.isPaused
        let pose = deck == .flight ? stillPose ?? SceneBuilder.flightPose(flightCamera, simulation: s) : stagePose ?? SceneBuilder.flightPose(run.rig, simulation: s), eye = pose.position
        if wants.orbit {
            now.orbit = OrbitReadout(orbitSubject, in: sky)
            if deck.preset?.stage == .orbit {
                // These scenes are about the ship's own orbit, measured from the equator that bends it.
                var o = OrbitReadout(ship: s.ship.local, around: s.ship.reference, in: sky)
                o.inclination = OrbitDrift.equatorial(s.ship.local, around: Catalog.body(s.ship.reference)).inclination.degrees; o.plane = "to the equator"; o.name = "Ship"
                now.orbit = o
            }
        }
        if wants.forces, s.ship.reference != .sol || deck == .flight {
            now.forces = s.perturbationReadout
            if let p = s.fleet?.probes.first(where: { $0.id == s.fleet?.selected && $0.isActive }), deck == .flight || deck.preset?.stage == .orbit { now.probe = (p.name, s.telemetry(of: p)) }
        }
        if wants.shadow { now.shadow = deck == .flight || deck.preset?.stage == .orbit ? ShadowReadout(ship: s.shipState.position, near: s.ship.reference, in: sky) : ShadowReadout(on: id, in: sky) }
        if wants.points || deck == .preset(.lagrange) {
            let from = deck.preset?.stage == .orrery ? sky[.earth].position : eye
            now.points = LagrangeID.allCases.map { ScienceNow.Point(id: $0, range: (LagrangePoints.state(of: $0, in: sky).position - from).length) }
        }
        now.field = pose.fieldOfView
        if s.readings.regime != .space {
            // Close to the ground the ship is the only thing with a clear size.
            now.range = (s.shipState.position - eye).length; now.radius = s.specification.length / 2000; now.scaleOf = "ISV Meridian"
        } else {
            let near = deck == .flight ? s.ship.reference : id
            now.range = (sky[near].position - eye).length; now.radius = Catalog.body(near).radius; now.scaleOf = near.name
        }
        if deck == .flight { now.subject = id }
        if let p = deck.preset, p.stage == .orrery { now.orreryDistance = run.orrery.distance; now.field = run.orrery.fieldOfView }
        if deck == .preset(.galilean) { now.angles = LaplaceResonance.angles(in: sky) }
        if let p = deck.preset { now.facts = presetFacts(p, sky) }
        explore.science = now
        if isTouring { explore.tour = tourCard(sky, eye: eye) }
    }

    private func facts(of o: DeepSkyObject) -> [TourCard.Fact] {
        [("Object", o.fullName), ("Type", o.type), ("Right ascension", SkyFrame.text(ra: o.ra)), ("Declination", SkyFrame.text(dec: o.dec)), ("Constellation", o.constellation), ("Magnitude", String(format: "%.1f", o.magnitude)), ("Width", o.sizeText), ("Distance", o.distanceText)].map { TourCard.Fact(name: $0.0, value: $0.1) }
    }
    private func presetFacts(_ p: ExplorationPreset, _ sky: EphemerisSnapshot) -> [TourCard.Fact] {
        func fact(_ n: String, _ v: String) -> TourCard.Fact { .init(name: n, value: v) }
        func day(_ t: SimulationTime) -> String { String(t.label.prefix { $0 != "·" }).trimmingCharacters(in: .whitespaces) }
        switch p {
        case .orion:
            let stars = SkyData.stars, seat = run.view
            if seat == 1, let o = DeepSkyObject.find("M42") { return facts(of: o) }
            func star(_ n: String) -> TourCard.Fact? { stars?.star(named: n).map { fact(n, String(format: "mag %.2f", $0.magnitude).replacingOccurrences(of: "-", with: "−") + " · " + Readout.grouped(($0.temperature / 100).rounded() * 100) + " K") } }
            return [fact("Stars in the sky", Readout.grouped(Double(stars?.stars.count ?? 0)) + " to magnitude 7")] + (seat == 0 ? ["Rigel", "Betelgeuse", "Sirius"] : ["Antares", "Shaula", "Nunki"]).compactMap(star)
        case .andromeda: return ExplorationPreset.sights.indices.contains(run.view) ? facts(of: ExplorationPreset.sights[run.view]) : []
        case .zodiac:
            func at(_ id: BodyID) -> String { let e = SkyFrame.ecliptic(sky[id].position - sky[.earth].position); return String(format: "λ %.1f°  β %+.1f°", e.longitude, abs(e.latitude) < 0.05 ? 0 : e.latitude).replacingOccurrences(of: "-", with: "−") }
            return [fact("Tilt of the equator", String(format: "%.4f°", SkyFrame.obliquity)), fact("Sol", at(.sol)), fact("Moon", at(.moon)), fact("Jupiter", at(.jupiter)), fact("Constellations", "\(SkyData.constellations.count)")]
        case .eclipse:
            let far = (sky[.moon].position - sky[.earth].position).length, near = far - Catalog.body(.earth).radius
            return [fact("Moon's range", Readout.distance(far)), fact("Moon's width at noon", Readout.arc(Observation.angularDiameter(radius: Catalog.body(.moon).radius, range: near))), fact("Sol's width", Readout.arc(Observation.angularDiameter(radius: Catalog.body(.sol).radius, range: sky[.earth].position.length)))]
        case .saturnRings:
            let h = RingLight.sunHeight(at: sky.time), slope = max(0.01, sin(abs(h).radians))
            func through(_ r: Double) -> String { "\(Int((exp(-RingBands.saturn(at: r).depth / slope) * 100).rounded()))% gets through" }
            return [fact("Sol over the rings", String(format: "%.1f° %@", abs(h), h < 0 ? "south" : "north")), fact("B ring", through(106_000)), fact("Cassini Division", through(118_800)), fact("A ring", through(128_000))]
        case .galilean:
            return LaplaceResonance.moons.enumerated().map { i, id in fact("\(id.name), \(String(format: "%.2f", LaplaceResonance.laps[i])) laps", String(format: "%.2f days", Catalog.body(id).periodDays)) }
        case .marsWindow:
            guard let m = ExplorationPreset.marsPlan else { return [] }
            let e = sky[.earth].position, q = sky[.mars].position, lead = remainder(atan2(q.y, q.x) - atan2(e.y, e.x), 2 * .pi).degrees, a = Catalog.body(.earth), b = Catalog.body(.mars)
            let ideal = HohmannTransfer(from: a.semiMajorAxis, to: b.semiMajorAxis, mu: Astro.sunMu)
            return [fact("Mars ahead now", String(format: "%.0f°", lead)), fact("Hohmann angle", String(format: "%.1f°", ideal.phaseAngle.degrees)), fact("Leaves", day(m.departure)), fact("Arrives", day(m.arrival)), fact("Flight · Hohmann", "\(Int(m.timeOfFlight / Astro.day)) · \(Int(ideal.timeOfFlight / Astro.day)) days"),
                    fact("Departure Δv", Readout.speed(m.departureDeltaV)), fact("Arrival Δv", Readout.speed(m.arrivalDeltaV)), fact("Total Δv", Readout.speed(m.total)), fact("Window repeats", "\(Int((1 / (1 / a.periodDays - 1 / b.periodDays)).rounded())) days")]
        case .lagrange:
            return LagrangeID.allCases.filter { !$0.isLunar }.map { id in fact(id.shortName, [.earthSunL1: "Sunward, unstable", .earthSunL2: "Night side, unstable", .earthSunL3: "Behind Sol, unstable", .earthSunL4: "60° ahead, stable", .earthSunL5: "60° behind, stable"][id]!) }
        case .himalaya, .kraken:
            let r = stage.readings
            return [fact("Over the ground", Readout.distance(r.clearance.isFinite ? r.clearance : stage.altitude)), fact("Ground speed", Readout.speed(r.groundSpeed / 1000)), fact("Air pressure", String(format: "%.2f bar", r.pressure)), p == .himalaya ? fact("Mount Everest", "8,849 m") : fact("Sea", "Liquid methane")]
        case .sunSynchronous, .molniya, .solarSail: return orbitFacts(p, sky)
        case .ringSkim:
            let world = Catalog.body(.saturn), local = stage.ship.local, lift = local.position.dot(world.pole) * 1000, r = local.position.length
            return [fact("Over the ring plane", String(format: "%.0f m", abs(lift))), fact("Against the ice", String(format: "%.0f m/s", (local.velocity.length - sqrt(world.mu / r)) * 1000)), fact("Orbital speed", Readout.speed(local.velocity.length)), fact("Lumps in flight", ParticleKind.ice.count.formatted())]
        case .cloudDive, .canyonPass:
            let r = stage.readings
            return [fact(p == .cloudDive ? "Over the sea" : "Over the floor", Readout.distance(r.clearance)), fact("Ground speed", Readout.speed(r.groundSpeed / 1000)), fact("Vertical speed", String(format: "%.0f m/s", r.verticalSpeed)), fact("Air", String(format: "%.3g bar · Mach %.1f", r.pressure, r.mach))]
        case .entryEarth, .entryMars, .entryTitan, .entryVenus:
            let r = stage.readings, e = EntryReadout(readings: r, mass: stage.specification.dryMass + stage.ship.propellant, around: p.subject)
            return [fact("Height", Readout.distance(r.clearance)), fact("Speed · Mach", Readout.speed(hypot(r.groundSpeed, r.verticalSpeed) / 1000) + String(format: " · %.1f", r.mach)), fact("Air load Q", String(format: "%.1f kPa", r.dynamicPressure)), fact("Heating", String(format: "%.2f MW/m²", r.heating)), fact("Heat shield", String(format: "%.0f K", e.wall)), fact("Braking", String(format: "%.2f g", e.braking))]
        case .auroras:
            let id = [BodyID.earth, .jupiter, .saturn][min(run.view, 2)], w = SolarWind.around(id, in: sky)
            return [fact("Solar wind at \(id.name)", String(format: "%.0f km/s", w.speed)), fact("State", w.title), fact("Particles", String(format: w.density < 1 ? "%.2f /cm³" : "%.1f /cm³", w.density)), fact("Pressure", String(format: w.pressure < 0.1 ? "%.3f nPa" : "%.2f nPa", w.pressure)), fact("Strength", String(format: "%.0f%%", w.activity * 100))] + (id == .earth ? [fact("Kp index", String(format: "%.0f", w.kp))] : [])
        case .volcanoes:
            let id: BodyID = run.view == 2 ? .enceladus : .io, vents = Vent.of(id), best = vents.max { $0.speed < $1.speed }!
            return [fact("Vents", "\(vents.count)"), fact("Fastest", "\(best.name.replacingOccurrences(of: " Sulcus", with: "")), \(Int((best.speed * 1000).rounded())) m/s"), fact("Rises to", best.reach(on: id).map(Readout.distance) ?? "Escapes"), fact("Escape speed", String(format: "%.0f m/s", sqrt(2 * Catalog.body(id).mu / Catalog.body(id).radius) * 1000)), fact("Grains in flight", ParticleKind.fountain.count.formatted())]
        case .cometTails:
            let t = CometTails(.churyumov, in: sky), w = SolarWind.around(.churyumov, in: sky)
            return [fact("From Sol", Readout.distance(sky[.churyumov].position.length)), fact("Coma", Readout.distance(t.coma)), fact("Ion tail", Readout.distance(t.ion.length)), fact("Dust tail", Readout.distance(t.dustPosition(1).length)), fact("Solar wind", String(format: "%.0f km/s", w.speed)), fact("Water given off", String(format: "%.1f of 1 AU rate", t.activity))]
        case .transferSweep:
            return [fact("Belt rocks", ParticleKind.belt.count.formatted()), fact("Sweeps so far", sweep.runs.formatted())]
        }
    }

    private func tourCard(_ sky: EphemerisSnapshot, eye: Vec3) -> TourCard {
        let d = run.director, t = d.tour, leg = d.current, id = leg.subject, body = Catalog.body(id)
        var c = TourCard()
        c.stop = d.stop; c.total = t.stops.count; c.title = t.stops[d.stop].title; c.caption = leg.caption; c.time = stage.time.label
        c.isTravelling = d.isTravelling; c.isPaused = d.isPaused; c.elapsed = d.elapsed; c.remaining = d.remaining; c.progress = d.progress
        c.marks = t.stops.indices.map { let a = t.start(ofStop: $0) / t.duration; return a...min(1, a + t.stops[$0].seconds / t.duration) }
        func light(_ a: BodyID, _ b: BodyID) -> String { Readout.lightTime((sky[a].position - sky[b].position).length / Observation.speedOfLight) }
        c.facts = [.init(name: "\(body.name) range", value: Readout.distance((sky[id].position - eye).length))]
        if let o = OrbitReadout(id, in: sky) {
            c.facts.append(.init(name: "Orbital speed", value: Readout.speed(o.speed)))
            c.facts.append(id == .earth ? .init(name: "Light from Sol", value: light(.sol, id)) : .init(name: "Light to Earth", value: light(id, .earth)))
            c.facts.append(o.host == .sol ? .init(name: "From Sol", value: Readout.distance(o.sunDistance)) : .init(name: "From \(o.host.name)", value: Readout.distance(o.hostDistance)))
        } else {
            c.facts.append(.init(name: "Escape speed", value: Readout.speed((2 * body.mu / body.radius).squareRoot())))
            c.facts.append(.init(name: "Light to Earth", value: light(id, .earth)))
            c.facts.append(.init(name: "Across", value: Readout.distance(2 * body.radius)))
        }
        return c
    }

    // MARK: Keys

    /// Keys and buttons during a tour or a preset. True when the press was used here.
    func performOnDeck(_ a: ControlAction) -> Bool {
        if a == .showcase { toggleShowcase(); return true }
        guard deck != .flight, tab == .flight else { return [.nextStop, .previousStop, .leaveScene].contains(a) }
        if a == .leaveScene { returnToFlight(); return true }
        if isTouring, a != .machine {
            switch a {
            case .pause, .toggleSAS: toggleTourPause()
            case .nextStop, .nextTarget: nextStop()
            case .previousStop, .previousTarget: previousStop()
            case .cutThrottle: returnToFlight()
            default: break
            }
            return true
        }
        if a == .machine { return false }
        guard let p = deck.preset else { return true }
        if p.isShowpiece, [.warpUp, .warpDown].contains(a) { return true }
        switch a {
        case .nextStop where !p.seats.isEmpty, .cycleCamera where !p.seats.isEmpty: chooseView((run.view + 1) % p.seats.count); return true
        case .previousStop where !p.seats.isEmpty: chooseView((run.view + p.seats.count - 1) % p.seats.count); return true
        case .cycleCamera where p.stage == .surface:
            let all = CameraPreset.allCases.filter { $0 != .map }
            run.rig = .flight(all[(all.firstIndex(of: run.rig.preset)! + 1) % all.count]); return true
        case .nextStop, .previousStop: return true
        case .pause, .warpUp, .warpDown: return false
        case .toggleSAS where p.stage != .surface: togglePause(); return true
        default: return p.stage != .surface
        }
    }
}
