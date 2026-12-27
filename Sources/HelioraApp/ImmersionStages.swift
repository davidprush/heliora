import Foundation
import HelioraCore
import HelioraMetal
import HelioraUI
import simd

/// The scenes that 1.9.0 adds, for pictures and timing without the interface.
enum ImmersionStages {
    /// The entries, the lights, the plumes and the tails without panels, from each seat, at moments that show them well.
    static func pictures() -> [(String, () -> AppModel)] {
        let list: [(String, ExplorationPreset, Int, Double)] = [
            ("40-earth-entry", .entryEarth, 0, 78), ("41-earth-entry-flight-deck", .entryEarth, 1, 78), ("42-earth-entry-alongside", .entryEarth, 2, 84),
            ("43-mars-entry", .entryMars, 0, 66), ("44-mars-entry-flight-deck", .entryMars, 1, 66), ("45-titan-entry", .entryTitan, 0, 80), ("46-venus-entry", .entryVenus, 0, 50), ("47-venus-entry-alongside", .entryVenus, 2, 50),
            ("50-earth-aurora", .auroras, 0, 0), ("51-jupiter-aurora", .auroras, 1, 0), ("52-saturn-aurora", .auroras, 2, 0),
            ("53-io-plumes", .volcanoes, 0, 0), ("54-io-pele", .volcanoes, 1, 0), ("55-enceladus-geysers", .volcanoes, 2, 0),
            ("56-67p-tails", .cometTails, 0, 0), ("57-67p-coma", .cometTails, 1, 0), ("58-67p-nucleus", .cometTails, 2, 0)
        ]
        return list.map { name, p, seat, t in ("v190-" + name, { let m = AppModel(still: true); m.explore(p); m.chooseView(seat); m.holdScene(at: t); for _ in 0..<30 { m.playDeck(1.0 / 60) }; return m }) }
    }

    /// A landing stopped a few metres over the ground, with the dust that the lift engines blow away.
    static func landing(_ id: BodyID, _ latitude: Double, _ longitude: Double, sun: Double, height: Double = 0.006) -> Simulation {
        let sim = Simulation()
        SurfaceScenes.stage(sim, .init("", id, latitude, longitude, height: 0.030, sun: sun, exact: true))
        sim.issue(.gear(down: true)); sim.issue(.land(nil))
        for _ in 0..<12_000 where !sim.surface.isLanded && sim.readings.clearance > height { sim.advance(by: 1.0 / 60) }
        return sim
    }
    static let landings: [(String, () -> Simulation, CameraRig)] = [
        ("v190-60-mars-touchdown", { landing(.mars, -14.5, 175.4, sun: 24) }, rig(0.8, 0.08, 78)), ("v190-61-moon-touchdown", { landing(.moon, 26.1, 3.6, sun: 18) }, rig(2.5, 0.10, 82)),
        ("v190-62-titan-touchdown", { landing(.titan, -10.6, 167.7, sun: 30) }, rig(0.7, 0.07, 78)), ("v190-63-earth-sea-hover", { landing(.earth, 8, 140, sun: 30, height: 0.010) }, rig(0.9, 0.10, 84))
    ]
    private static func rig(_ yaw: Double, _ pitch: Double, _ distance: Double) -> CameraRig { CameraRig(preset: .surface, yaw: yaw, pitch: pitch, distance: distance, fieldOfView: 52) }
}
