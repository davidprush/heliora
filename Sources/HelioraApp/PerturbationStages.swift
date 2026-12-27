import AppKit
import HelioraCore
import HelioraMetal
import HelioraUI

/// Flights with the small forces, for pictures and the self check.
enum PerturbationStages {
    /// Low over Jupiter, where the bulge pulls hardest, with sunlight switched on.
    static func freeFlight(_ m: AppModel) {
        m.tab = .flight; m.showsScience = true
        m.settings.science = ScienceOverlays(scale: true, forces: true)
        m.settings.forces = Perturbations(oblateness: true, sunlight: true, ship: CraftSurface(areaToMass: 0.5, reflectivity: 1.6))
        m.simulation.issue(.perturbations(m.settings.forces))
        m.simulation.issue(.placeInOrbit(.jupiter, OrbitDrift.state(OrbitalElements(semiMajorAxis: 140_000, eccentricity: 0.25, inclination: 0.6, ascendingNode: 2.2, argumentOfPeriapsis: 1.2, trueAnomaly: 5.4, mu: Catalog.body(.jupiter).mu), around: Catalog.body(.jupiter))))
        m.simulation.issue(.hold(.prograde)); m.simulation.issue(.target(.jupiter)); m.simulation.advance(by: 600)
        for _ in 0..<200 where m.simulation.perturbationReadout.share < 1 { m.simulation.advance(by: 300) }
        let s = m.simulation.ship.local.position
        m.flightCamera = CameraRig(preset: .map, yaw: atan2(s.y, s.x) + 0.7, pitch: 0.4, distance: 270)
    }
    /// A light probe that sunlight has carried away for five days, on the probe page.
    static func probe(_ m: AppModel) {
        m.tab = .flight; m.showsProbes = true
        m.settings.science = ScienceOverlays(forces: true)
        m.settings.forces = Perturbations(oblateness: true, sunlight: true, probe: CraftSurface(areaToMass: 25, reflectivity: 1.8))
        let s = m.simulation
        s.issue(.perturbations(m.settings.forces)); s.issue(.placeInOrbit(.earth, DriftOrbit.throughShadow(around: .earth, radius: 26_000, tilt: 24, at: s.time))); s.issue(.launchProbe(.prograde, speed: 0)); s.issue(.hold(.prograde))
        for _ in 0..<5 * 144 { s.advance(by: 600) }
        m.flightCamera = CameraRig(preset: .map, yaw: 0.6, pitch: 0.95, distance: 280)
    }

    /// A preset flown through the window's own frames, then run ahead, with what it is known for checked against theory.
    static func check(_ m: AppModel, draw: (String) throws -> Void) throws {
        func fail(_ why: String) -> RendererError { .render(why) }
        func run(_ p: ExplorationPreset, _ days: Double) throws {
            m.explore(p); m.returnToFlight(); m.explore(p)
            guard m.deck == .preset(p), m.stage.perturbations == p.perturbations else { throw fail("\(p.title) did not open with its forces") }
            try draw(p.title)
            for seat in 0..<3 { m.chooseView(seat); try draw(p.title) }
            m.chooseView(0); m.lapse(days: days)
            let from = m.stage.time, end = Date().addingTimeInterval(90)
            while m.stage.time - from < days * 86400 { guard Date() < end else { throw fail("\(p.title) ran too slowly") }; try draw(p.title) }
        }
        try run(.sunSynchronous, 30)
        guard let a = m.flownRates, let theory = OrbitDrift(m.stage.ship.local, around: .earth), abs(a.node - 0.9856) < 0.01, abs(theory.nodePerDay - 0.9856) < 0.01 else { throw fail("the orbit does not keep up with the Sun: \(m.flownRates?.node ?? 0)") }
        SelfCheck.log(String(format: "Sun-synchronous orbit: plane turned %+.4f degrees a day over %.0f days, theory %+.4f, the Sun %+.4f", a.node, a.days, theory.nodePerDay, DriftOrbit.sunRate(.earth)))
        try run(.molniya, 30)
        guard let b = m.flownRates, abs(b.apsis) < 0.03 else { throw fail("the Molniya high point wandered: \(m.flownRates?.apsis ?? 0)") }
        SelfCheck.log(String(format: "Molniya orbit: high point turned %+.4f degrees a day over %.0f days, %+.4f at 45 degrees tilt, %.0f%% of each turn north of 45 degrees", b.apsis, b.days, OrbitDrift.perDay(around: .earth, a: 26_562, e: 0.74, inclination: 45)?.apsis ?? 0, DriftOrbit.dwell(m.stage.ship.local, around: .earth, north: 45) * 100))
        try run(.solarSail, 10)
        guard let p = m.stage.fleet?.probes.first, let drift = m.stage.telemetry(of: p).drift, drift > 500 else { throw fail("sunlight did not move the sail") }
        var dark = false, lit = false
        for _ in 0..<3000 where !(dark && lit) { m.stage.advance(by: 20); let push = m.stage.telemetry(of: m.stage.fleet!.probes[0]).push ?? 0; if push == 0 { dark = true } else if push > 3e-7 { lit = true } }
        guard dark, lit else { throw fail("the shadow did not cut the push of sunlight") }
        SelfCheck.log(String(format: "Solar sail: %.0f km from its twin after 10 days, push 0 in the Earth's shadow", drift))
        m.returnToFlight()

        // The crew's own flight with all of it, recorded and played again.
        let s = m.simulation
        s.issue(.newFlight(.freeFlight)); s.startRecording()
        s.issue(.perturbations(Perturbations(oblateness: true, sunlight: true, ship: CraftSurface(areaToMass: 3, reflectivity: 1.5), probe: CraftSurface(areaToMass: 40, reflectivity: 1.9))))
        for o in [DriftOrbit.sunSynchronous(around: .earth, altitude: 720, solarTime: 10.5, at: s.time)!, DriftOrbit.molniya(over: 90, at: s.time), DriftOrbit.throughShadow(around: .earth, radius: 20_000, tilt: 6, at: s.time)] {
            s.issue(.placeInOrbit(.earth, o)); s.issue(.launchProbe(.prograde, speed: 0)); s.issue(.warp(1000))
            for _ in 0..<900 { s.step(realSeconds: 1.0 / 60) }
            try draw("Small forces")
        }
        guard let q = s.fleet?.probes.last, s.telemetry(of: q).drift ?? 0 > 0.1 else { throw fail("the probe felt no sunlight") }
        s.issue(.warp(1))
    }
}
