import Foundation
import HelioraCore
import HelioraMetal
import QuartzCore
import simd

/// Where an orbit preset began, to measure what the small forces have done since.
struct OrbitStart {
    var time: SimulationTime, state: StateVector
    /// Turns of the node and the periapsis since then in radians, followed without a jump at a full circle.
    var node = 0.0, apsis = 0.0
    var last: OrbitalElements
}

extension ExplorationPreset {
    /// Names of the good seats of any preset.
    public var seats: [String] {
        switch self {
        case .sunSynchronous: ["Orbit", "Over the pole", "Beside the ship"]
        case .molniya: ["Orbit", "Over the north", "Beside the ship"]
        case .solarSail: ["Both paths", "Along the shadow", "Beside the ship"]
        case .ringSkim, .cloudDive, .canyonPass, .entryEarth, .entryMars, .entryTitan, .entryVenus: ["Chase", "Flight deck", "Alongside"]
        case .transferSweep: SweepRoute.featured.map(\.title)
        default: views.map(\.name)
        }
    }
    /// Cameras of an orbit preset. They keep their place among the stars, so a turning orbit can be seen to turn.
    func rig(_ seat: Int, in sky: EphemerisSnapshot, orbit s: StateVector) -> CameraRig {
        let sun = -sky[subject].position, high = -OrbitReport(local: s, around: subject).eccentricity, yaw = self == .molniya ? atan2(high.y, high.x) : atan2(sun.y, sun.x)
        func map(_ turn: Double, _ pitch: Double, _ distance: Double) -> CameraRig { CameraRig(preset: .map, yaw: yaw + turn, pitch: pitch, distance: distance) }
        switch (self, seat) {
        case (_, 1) where stage == .skim: return .flight(.cockpit)
        case (.entryEarth, 0): return CameraRig(preset: .chase, yaw: 0.62, pitch: 0.10, distance: 116, fieldOfView: 50)
        case (.entryMars, 0): return CameraRig(preset: .chase, yaw: -0.70, pitch: 0.12, distance: 116, fieldOfView: 50)
        case (.entryTitan, 0): return CameraRig(preset: .chase, yaw: 0.85, pitch: 0.06, distance: 116, fieldOfView: 50)
        case (.entryVenus, 0): return CameraRig(preset: .chase, yaw: -0.95, pitch: 0.14, distance: 120, fieldOfView: 50)
        case (_, _) where isEntry: return CameraRig(preset: .chase, yaw: self == .entryMars || self == .entryVenus ? -2.2 : 2.25, pitch: 0.02, distance: 104, fieldOfView: 50)
        case (.ringSkim, 0): return CameraRig(preset: .chase, yaw: 0.42, pitch: 0.10, distance: 104, fieldOfView: 52)
        case (.ringSkim, _): return CameraRig(preset: .chase, yaw: 2.35, pitch: 0.02, distance: 96, fieldOfView: 50)
        case (.cloudDive, 0): return CameraRig(preset: .chase, yaw: 0.36, pitch: 0.16, distance: 104, fieldOfView: 56)
        case (.cloudDive, _): return CameraRig(preset: .chase, yaw: 1.9, pitch: 0.08, distance: 96, fieldOfView: 52)
        case (.canyonPass, 0): return CameraRig(preset: .chase, yaw: -0.34, pitch: 0.13, distance: 104, fieldOfView: 56)
        case (.canyonPass, _): return CameraRig(preset: .chase, yaw: 2.2, pitch: 0.10, distance: 92, fieldOfView: 52)
        case (_, 2): return .flight(.chase)
        case (.sunSynchronous, 0): return map(-0.80, 0.38, 310)
        case (.sunSynchronous, _): return map(1.45, 1.5, 330)
        case (.molniya, 0): return map(0.42, 0.12, 330)
        case (.molniya, _): return map(-1.2, 1.2, 300)
        case (_, 0): return map(0.8, 0.85, 330)
        default: return map(1.45, 0.24, 290)
        }
    }
}

extension AppModel {
    /// The small forces on the ship in view. In Free Flight they are the crew's setting, which is kept. A preset has its own.
    var forces: Perturbations {
        get { deck.preset?.stage == .orbit ? stage.perturbations : settings.forces }
        set {
            guard newValue.isValid else { return }
            if deck.preset?.stage == .orbit { stage.issue(.perturbations(newValue)) } else { settings.forces = newValue }
            refresh()
        }
    }

    func beginOrbit(_ p: ExplorationPreset) {
        guard let s = p.orbit(at: stage.time) else { return }
        stage.issue(.perturbations(p.perturbations)); stage.issue(.placeInOrbit(p.subject, s)); stage.issue(.hold(.prograde))
        if p == .solarSail { stage.issue(.launchProbe(.prograde, speed: 0)) }
        run.rig = p.rig(0, in: stage.ephemeris, orbit: s); run.lapse = 0
        run.start = OrbitStart(time: stage.time, state: s, last: OrbitDrift.equatorial(s, around: Catalog.body(p.subject)))
    }
    /// Runs the orbit ahead by a number of days, a part in every frame. The flight is worked out step by step as always.
    public func lapse(days: Double) {
        guard deck.preset?.stage == .orbit else { return }
        sound.play(.click)
        run.lapse = days * Astro.day
        if isStill, !runsLapseLive { while run.lapse > 0 { advanceLapse(budget: .infinity) } }
        refresh()
    }
    func advanceOrbit(_ dt: Double) {
        guard run.lapse > 0 else { stage.step(realSeconds: dt); followOrbit(); return }
        // A steady four seconds for a month, or longer on a slow or busy Mac: the picture always comes first.
        advanceLapse(budget: 0.0010, most: 30 * Astro.day * dt / 4)
    }
    private func advanceLapse(budget: Double, most: Double = .infinity) {
        let end = CACurrentMediaTime() + budget
        var left = min(most, run.lapse)
        while left > 0, run.lapse > 0 {
            let h = min(600, left)
            stage.advance(by: h)
            left -= h; run.lapse = run.lapse - h < 1e-6 ? 0 : run.lapse - h
            followOrbit()
            if CACurrentMediaTime() > end { break }
        }
    }
    private func followOrbit() {
        guard var s = run.start else { return }
        let el = OrbitDrift.equatorial(stage.ship.local, around: Catalog.body(stage.ship.reference))
        s.node += remainder(el.ascendingNode - s.last.ascendingNode, 2 * .pi); s.apsis += remainder(el.argumentOfPeriapsis - s.last.argumentOfPeriapsis, 2 * .pi)
        s.last = el; run.start = s
    }
    /// Turns since the start in degrees per day, once enough time has passed to tell.
    public var flownRates: (node: Double, apsis: Double, days: Double)? {
        guard let s = run.start else { return nil }
        let d = (stage.time - s.time) / Astro.day
        return d >= 1 ? (s.node.degrees / d, s.apsis.degrees / d, d) : nil
    }

    func orbitFacts(_ p: ExplorationPreset, _ sky: EphemerisSnapshot) -> [TourCard.Fact] {
        func fact(_ n: String, _ v: String) -> TourCard.Fact { .init(name: n, value: v) }
        let r = stage.perturbationReadout, flown = flownRates, wait = "after one day", out = Readout.duration(run.start.map { stage.time - $0.time } ?? 0)
        guard let d = r.drift else { return [fact("Flown for", out)] }
        let on = stage.perturbations.oblateness
        switch p {
        case .sunSynchronous:
            return [fact("Altitude · tilt", String(format: "%.0f km · %.2f°", d.elements.semiMajorAxis - Catalog.body(.earth).radius, d.elements.inclination.degrees)), fact("Sol moves", Readout.turnRate(r.sunRate)), fact("Plane, in theory", on ? Readout.turnRate(d.nodePerDay) : "Held still"),
                    fact("Plane, as flown", flown.map { Readout.turnRate($0.node) } ?? wait), fact("Solar time at node", r.nodeTime.map(Readout.clock) ?? "—"), fact("Flown for", out)]
        case .molniya:
            let steep = OrbitDrift.perDay(around: .earth, a: d.elements.semiMajorAxis, e: d.elements.eccentricity, inclination: 45)
            return [fact("Tilt · eccentricity", String(format: "%.2f° · %.3f", d.elements.inclination.degrees, d.elements.eccentricity)), fact("Period", Readout.duration(d.elements.period)), fact("High point, theory", on ? Readout.turnRate(d.apsisPerDay) : "Held still"),
                    fact("High point, as flown", flown.map { Readout.turnRate($0.apsis) } ?? wait), fact("The same at 45° tilt", steep.map { Readout.turnRate($0.apsis) } ?? "—"), fact("North of 45°", "\(Int((DriftOrbit.dwell(stage.ship.local, around: .earth, north: 45, samples: 240) * 100).rounded()))% of each turn"), fact("Flown for", out)]
        default:
            guard let probe = stage.fleet?.probes.first else { return [fact("Flown for", out)] }
            guard probe.isActive else { return [fact("Sail", "Fell to the \(probe.impact?.name ?? "ground")"), fact("Flown for", out)] }
            let t = stage.telemetry(of: probe), el = OrbitalElements(state: probe.free.local, mu: Catalog.body(probe.free.reference).mu)
            return [fact("Area to mass", String(format: "%g m²/kg", stage.perturbations.probe.areaToMass)), fact("Push now", t.push.map { $0 > 0 ? Readout.push($0) : "None, in shadow" } ?? "Off"), fact("From its twin", t.drift.map(Readout.distance) ?? "—"),
                    fact("Path of the sail", String(format: "e %.3f", el.eccentricity)), fact("Low point", Readout.distance(el.periapsis - Catalog.body(probe.free.reference).radius)), fact("Flown for", out)]
        }
    }
}
