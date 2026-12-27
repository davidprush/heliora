import AppKit
import HelioraAudio
import HelioraCore
import HelioraMetal
import simd
import SwiftUI

// The flight deck's screens, the pilot's seat, walks outside the ship and the sound switch.
extension AppModel {
    // MARK: Screens

    /// The camera that shows the flight deck now, if any.
    var deckRig: CameraRig { deck == .flight ? flightCamera : run.rig }
    public var isInCockpit: Bool { !isOutside && deckRig.preset == .cockpit && (deck == .flight || deck.preset?.stage == .skim) }
    /// The pages of the three screens. An entry opens the air and heat page in the middle, and that choice ends with it.
    public var cockpitPages: [CockpitPage] {
        get { deck == .flight ? settings.cockpitPages : run.pages }
        set { if deck == .flight { settings.cockpitPages = newValue } else { run.pages = newValue; objectWillChange.send() } }
    }
    /// Moves one screen on to its next page.
    public func cyclePage(_ screen: Int) {
        guard isInCockpit else { show("The screens are on the flight deck. Choose the cockpit camera."); return }
        cockpitPages = CockpitPage.cycled(cockpitPages, screen: screen)
        sound.play(.page); refreshMachine()
    }
    /// A press on the glass turns the page. True when it hit a screen.
    func pressScreen(_ p: SIMD2<Double>, _ points: CGSize) -> Bool {
        guard isInCockpit, settings.graphics.showFlightDeck, points.height > 0, let i = CockpitFit.screen(at: p, aspect: points.width / points.height, rig: fitted(deckRig, points)) else { return false }
        cyclePage(i); return true
    }
    var showsMachinePage: Bool { tab == .flight && isInCockpit && cockpitPages.contains(.machine) }

    /// Moves the pilot's head with the load, and hands the deck its pages and readings.
    func updateCabin(_ dt: Double) {
        scenes.deckPages = cockpitPages
        let s = active, moves = settings.graphics.cabinMotion && !isStill && isInCockpit && !s.isPaused && s.effectiveWarp <= 1.01 && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if moves { scenes.cabin.step(dt, load: CabinMotion.load(s), shake: CabinMotion.shake(s)) } else if !scenes.cabin.isStill { scenes.cabin = CabinMotion() }
    }
    /// Copies the panel's readings to the deck.
    func fillDeckMachine(_ m: MachineReadings) {
        var d = CockpitMachine(), h = scenes.deckMachine.history
        d.engine = m.usesGPU ? "MLX GPU" : "Swift CPU"; d.framesPerSecond = m.framesPerSecond.rounded(); d.frame = (m.frame * 10).rounded() / 10; d.step = m.particleTime; d.particles = m.particles; d.bodies = m.bodies
        d.metal = m.metal; d.mlx = m.mlx
        if sweep.runs > 0 { d.solver = sweep.milliseconds; d.trips = sweep.evaluations }
        if m.frame > 0 { h.append(Float(m.frame)); if h.count > 60 { h.removeFirst(h.count - 60) } }
        d.history = h; scenes.deckMachine = d
    }

    // MARK: Outside

    public var isOutside: Bool { excursion != nil && deck == .flight }
    private var isNearGround: Bool { let s = simulation.ship; return s.local.position.length - Catalog.body(s.reference).radius < 60 }
    /// Goes to a named place on its next morning, with the Sun low enough to show the shape of the ground.
    public func goByDay(_ p: Landmark) {
        let d = SurfacePoint(p).direction
        guard order(.jump(SunClock.time(p.body, d, sun: 24, evening: false, after: simulation.time))) else { return }
        visit(p)
    }
    /// Leaves the ship on foot or in the rover: at a named place, or beside the parked ship.
    public func goOutside(_ mode: Excursion.Mode = .walk, at place: Landmark? = nil) {
        let s = simulation
        if let place, place.body != s.ship.reference || !isNearGround || acos(SurfacePoint(place).direction.dot(s.readings.point.direction).clamped(-1, 1)) * Catalog.body(place.body).radius > 40 { visit(place) }
        guard HeightField.of(s.ship.reference) != nil, isNearGround else { show("Land first, or go to a named place."); sound.play(.refused); return }
        var d = s.readings.point.direction, heading = 0.0
        if let p = place { d = SurfacePoint(p).direction; heading = outlook(p) } else if s.readings.isLanded {
            // Off the port bow, looking back at the ship.
            let r = Catalog.body(s.ship.reference).radius, a = (s.readings.heading - 52).radians, north = (Vec3(0, 0, 1) - d * d.z).normalizedOrZero, east = north.cross(d), out = north * cos(a) + east * sin(a)
            d = (d + out * (0.072 / r)).normalizedOrZero; heading = a + .pi
        }
        guard let e = Excursion(s.ship.reference, at: d, heading: heading, mode: mode) else { return }
        if flightCamera.preset != .surface { flightCamera = .flight(.surface) }
        excursion = e; outsidePlace = place?.id
        input.release(); sound.play(.click); refresh()
    }
    /// Looks across the light, so that hills and stones show their shape.
    private func outlook(_ p: Landmark) -> Double {
        let q = Catalog.body(p.body).orientation(at: simulation.time).inverse, d = SurfacePoint(p).direction, sun = q.act(-simulation.ephemeris[p.body].position).normalizedOrZero, north = (Vec3(0, 0, 1) - d * d.z).normalizedOrZero, east = north.cross(d)
        return atan2(sun.dot(east), sun.dot(north)) + 2.2
    }
    public func goInside() { guard excursion != nil else { return }; excursion = nil; outsidePlace = nil; input.release(); sound.play(.click); refresh() }
    public func chooseOutside(_ m: Excursion.Mode) { excursion?.choose(m); sound.play(.click); refresh() }
    public func jumpOutside() { excursion?.jump() }
    /// Moves the walker with the keys or the sticks. The ship gets none of it.
    public func stepOutside(_ dt: Double, forward: Double, right: Double, turn: Double, fast: Bool) {
        guard var e = excursion else { return }
        guard e.body == simulation.ship.reference, isNearGround else { goInside(); return }
        e.step(dt, drive: [forward, right], turn: turn, fast: fast); excursion = e
    }
    /// The walker's view. The ground turns with its world, and so does the eye.
    var outsidePose: CameraPose? {
        guard isOutside, let e = excursion else { return nil }
        let q = Catalog.body(e.body).orientation(at: simulation.time), v = e.eye
        return CameraPose(position: simulation.ephemeris[e.body].position + q.act(v.position), forward: q.act(v.forward), up: q.act(v.up), fieldOfView: outsideField, near: 0.0004)
    }

    // MARK: Sound

    public var isSoundOn: Bool { settings.audio.isOn }
    public func toggleSound() {
        settings.audio.isOn.toggle()
        if settings.audio.isOn { sound.play(.sealed) }
        show(settings.audio.isOn ? (sound.isRunning || isStill || isQuiet ? "Sound on" : sound.status) : "Sound off")
    }
    /// Sound is a choice. Nothing opens the audio device until it is made, and pictures, tests and measurements stay silent.
    func applySound() {
        guard !isStill, !isQuiet else { return }
        if settings.audio.isOn { if !sound.isRunning { sound.start() } } else if sound.isRunning || sound.status != "Off" { sound.stop() }
        soundStatus = sound.status
    }
}

/// Speed, air load and heat on the way down.
struct EntryCard: View {
    @ObservedObject var store: TelemetryStore
    var body: some View {
        let t = store.now, e = t.entry, r = t.readings, q = e.pressure / Aerodynamics.pressureLimit, h = e.heating / Aerodynamics.heatLimit
        VStack(alignment: .leading, spacing: 6) {
            HStack { Caption("Entry · \(t.reference.name)", gold: true); Spacer(); Text(e.regime.title).font(.system(size: 10.5, weight: .bold)).foregroundStyle(e.mach > 5 ? Theme.gold : Theme.ice).lineLimit(1) }
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(e.mach > 0.01 ? String(format: "%.1f", e.mach) : "–").font(.system(size: 27, weight: .bold)).monospacedDigit(); Text("Mach").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Text(Readout.speed(hypot(r.groundSpeed, r.verticalSpeed) / 1000)).font(.system(size: 14, weight: .bold)).monospacedDigit().lineLimit(1)
            }
            gauge("Dynamic pressure Q", String(format: e.pressure < 10 ? "%.2f kPa" : "%.1f kPa", e.pressure), q)
            gauge("Heat flow", String(format: "%.2f MW/m²", e.heating), h)
            gauge("Heat shield", String(format: "%.0f K", e.wall), e.wall / 2600)
            Divider().padding(.vertical, 1)
            VStack(spacing: 3) {
                SmallRow("Gas behind the shock", e.gas > 0 ? String(format: "%.0f K", e.gas) : "–")
                SmallRow("Shock cone, half angle", e.mach > 1 ? String(format: "%.1f°", e.cone) : "–")
                SmallRow("Braking", String(format: "%.2f g", e.braking))
                SmallRow("Air density", r.airDensity > 0 ? EntryCard.density(r.airDensity) : "–")
                SmallRow("Height over ground", Readout.height(r.clearance))
                SmallRow("Vertical speed", Readout.climb(r.verticalSpeed))
            }
        }.accessibilityElement(children: .contain).accessibilityLabel("Entry readings")
    }
    static func density(_ d: Double) -> String { d >= 0.1 ? String(format: "%.2f kg/m³", d) : d >= 1e-4 ? String(format: "%.2f g/m³", d * 1000) : String(format: "%.1f mg/m³", d * 1e6) }
    private func gauge(_ name: String, _ text: String, _ share: Double) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack { Text(name).font(.system(size: 11.5)).foregroundStyle(.secondary); Spacer(); Text(text).font(.system(size: 11.5, weight: .semibold)).monospacedDigit().foregroundStyle(share > 1 ? Theme.red : share > 0.7 ? Theme.gold : Color.primary) }
            Meter(value: share.clamped(0, 1), colors: share > 0.7 ? [Theme.gold, Theme.red] : [Theme.ice, Theme.gold])
        }
    }
}

/// Gravity, weather and light where the ship or the walker stands.
struct StationRows: View {
    let station: SurfaceStation
    static func air(_ bar: Double) -> String { bar <= 0 ? "None" : bar < 0.0001 ? String(format: "%.1f µbar", bar * 1e6) : bar < 0.1 ? String(format: "%.2f mbar", bar * 1000) : String(format: "%.2f bar", bar) }
    var body: some View {
        let s = station
        VStack(spacing: 5) {
            Row("Gravity", String(format: "%.2f m/s² · %.2f g", s.gravity, s.gravity / 9.80665))
            Row("Surface", String(format: "%.0f K · %.0f °C", s.temperature, s.temperature - 273.15).replacingOccurrences(of: "-", with: "−"))
            Row("Air pressure", StationRows.air(s.pressure))
            Row("Sun elevation", String(format: "%.1f°", s.sun).replacingOccurrences(of: "-", with: "−"), tint: s.sun > 0 ? Theme.gold : nil)
        }
    }
}

/// The view on foot or from the rover: a compass, the weather and the way back.
struct OutsideHUD: View {
    @ObservedObject var model: AppModel
    @ObservedObject var store: TelemetryStore
    var body: some View {
        if let e = model.excursion {
            let t = store.now, sky = model.simulation.ephemeris, station = SurfaceStation(e.body, at: e.place, time: model.simulation.time, sky: sky), place = Landmark.on(e.body).first { $0.id == model.outsidePlace }
            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        Caption("\(e.body.name) · \(e.mode.title)", gold: true)
                        Text(place?.name ?? (t.surface.isLanded ? "Beside the ship" : "On the ground")).font(.system(size: 20, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                        if let place { Text(place.note).font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                        StationRows(station: station).padding(.top, 2)
                        Row("Ground height", station.groundText)
                        Row("Position", Readout.coordinates(e.point))
                    }.frame(width: 252).hudCard(padding: 13)
                    Spacer(minLength: 0)
                    VStack(alignment: .leading, spacing: 5) {
                        Caption("On the move")
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Text(String(format: "%.1f", e.speed)).font(.system(size: 25, weight: .bold)).monospacedDigit(); Text("m/s").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.secondary)
                            Spacer(minLength: 4)
                            Text("\(String(format: "%03.0f", e.compass))°").font(.system(size: 17, weight: .bold)).monospacedDigit().foregroundStyle(Theme.gold)
                        }
                        Row("Covered", walk(e.travelled))
                        if t.surface.isLanded { Row("Ship", walk(e.distance(to: t.readings.point.direction))) } else { Row("Ship", t.readings.clearance.isFinite ? "\(Readout.height(t.readings.clearance)) up" : "Overhead") }
                        if let place { Row("To the marker", walk(e.distance(to: SurfacePoint(place).direction))) }
                    }.frame(width: 212).hudCard(padding: 13)
                }
                Spacer(minLength: 0)
                VStack(spacing: 9) {
                    Compass(heading: e.compass, marks: marks(e, t)).frame(width: 520, height: 34)
                    HStack(spacing: 6) {
                        SceneChip("On foot", icon: "figure.walk", on: e.mode == .walk) { model.chooseOutside(.walk) }
                        SceneChip("Rover", icon: "car.side.fill", on: e.mode == .rover) { model.chooseOutside(.rover) }
                        SceneChip("Jump", icon: "arrow.up", help: "Jump (Space)") { model.jumpOutside() }.opacity(e.mode == .walk ? 1 : 0.4).disabled(e.mode == .rover)
                        Spacer(minLength: 10)
                        Text("W A S D to move · ⇧ faster · drag to look").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                        Spacer(minLength: 10)
                        SceneChip("Back to the ship", icon: "xmark", on: true, help: "Back to the ship (Escape)") { model.goInside() }
                    }
                }.frame(width: 700).hudCard(padding: 12)
            }
        }
    }
    private func walk(_ m: Double) -> String { m < 1000 ? String(format: "%.0f m", m) : String(format: "%.2f km", m / 1000) }
    private func marks(_ e: Excursion, _ t: Telemetry) -> [(String, Double)] {
        func way(_ d: Vec3) -> Double {
            let n = (Vec3(0, 0, 1) - e.place * e.place.z).normalizedOrZero, east = n.cross(e.place), to = d - e.place
            return atan2(to.dot(east), to.dot(n)).degrees
        }
        var out: [(String, Double)] = []
        if t.surface.isLanded { out.append(("Ship", way(t.readings.point.direction))) }
        out.append(("Sun", way(Catalog.body(e.body).orientation(at: model.simulation.time).inverse.act(-model.simulation.ephemeris[e.body].position).normalizedOrZero)))
        return out
    }
}

/// A strip of compass points under a fixed needle.
private struct Compass: View {
    let heading: Double, marks: [(String, Double)]
    var body: some View {
        Canvas { c, size in
            let half = 60.0, mid = size.width / 2
            func x(_ a: Double) -> Double? { let d = remainder(a - heading, 360); return abs(d) < half ? mid + d / half * (mid - 12) : nil }
            for a in stride(from: 0.0, to: 360, by: 5) {
                guard let p = x(a) else { continue }
                let big = a.truncatingRemainder(dividingBy: 45) == 0, fade = 1 - pow(abs(p - mid) / mid, 3)
                c.stroke(Path { $0.move(to: CGPoint(x: p, y: big ? 14 : 18)); $0.addLine(to: CGPoint(x: p, y: 22)) }, with: .color(.primary.opacity((big ? 0.8 : 0.35) * fade)), lineWidth: big ? 1.5 : 1)
                if big { c.draw(Text(["N", "NE", "E", "SE", "S", "SW", "W", "NW"][Int(a / 45)]).font(.system(size: 11, weight: .bold)).foregroundStyle(Color.primary.opacity(fade)), at: CGPoint(x: p, y: 7)) }
            }
            for m in marks {
                guard let p = x(m.1) else { continue }
                let tint = m.0 == "Sun" ? Theme.gold : Theme.ice
                c.fill(Path { $0.move(to: CGPoint(x: p, y: 23)); $0.addLine(to: CGPoint(x: p - 4, y: 29)); $0.addLine(to: CGPoint(x: p + 4, y: 29)); $0.closeSubpath() }, with: .color(tint))
                c.draw(Text(m.0).font(.system(size: 9, weight: .bold)).foregroundStyle(tint), at: CGPoint(x: p + 7, y: 28), anchor: .leading)
            }
            c.fill(Path { $0.move(to: CGPoint(x: mid, y: 16)); $0.addLine(to: CGPoint(x: mid - 5, y: 24)); $0.addLine(to: CGPoint(x: mid + 5, y: 24)); $0.closeSubpath() }, with: .color(Theme.red))
        }.accessibilityLabel("Compass, \(Int(heading)) degrees")
    }
}
