import Foundation
import HelioraCore
import HelioraMetal
import HelioraMLX
import HelioraUI
import simd

/// The scenes that 1.8.0 adds, for pictures and timing without the interface.
enum ShowcaseStages {
    /// A builder whose particles run on the engine of this run, and which waits for them, so their cost counts.
    static func builder() -> SceneBuilder {
        let b = SceneBuilder()
        b.particles.engine = ComputeBackends.particles(ComputePreference.automatic.resolved())
        return b
    }

    /// The four scenes of 1.8.0 without panels, from each seat, at moments that show them well.
    static func pictures() -> [(String, () -> AppModel)] {
        let list: [(String, ExplorationPreset, Int, Double)] = [
            ("20-saturn-ring-skim", .ringSkim, 0, 20), ("21-saturn-ring-skim-flight-deck", .ringSkim, 1, 20), ("22-saturn-ring-skim-alongside", .ringSkim, 2, 60),
            ("23-earth-cloud-dive-above", .cloudDive, 0, 0), ("24-earth-cloud-dive", .cloudDive, 0, 40), ("25-earth-cloud-dive-flight-deck", .cloudDive, 1, 44), ("26-earth-cloud-dive-alongside", .cloudDive, 2, 50),
            ("27-mars-canyon", .canyonPass, 0, 15), ("28-mars-canyon-flight-deck", .canyonPass, 1, 45), ("29-mars-canyon-alongside", .canyonPass, 2, 45), ("30-mars-canyon-wall", .canyonPass, 0, 75),
            ("31-live-sweep-mars", .transferSweep, 0, 9), ("32-live-sweep-venus-pass", .transferSweep, 1, 9), ("33-live-sweep-jupiter", .transferSweep, 2, 9)
        ]
        return list.map { name, p, seat, t in ("v180-" + name, { let m = AppModel(still: true); m.sweep.drawsPlot = false; m.explore(p); m.chooseView(seat); m.holdScene(at: t); for _ in 0..<30 { m.playDeck(1.0 / 60) }; return m }) }
    }

    static let cockpits: [(String, () -> Simulation, CameraRig)] = [
        ("cockpit-orbit", { let s = Simulation(); s.issue(.place(.earth, altitude: 420)); s.issue(.hold(.prograde)); for _ in 0..<600 { s.advance(by: 1.0 / 60) }; return s }, .flight(.cockpit)),
        ("cockpit-rings", SurfaceScenes.rings, .flight(.cockpit)),
        ("cockpit-canyon", { SurfaceScenes.simulation(SurfaceScenes.shots.first { $0.name == "mars-walls" }!) }, .flight(.cockpit)),
        ("cockpit-clouds", { SurfaceScenes.simulation(SurfaceScenes.shots.first { $0.name == "earth-clouds" }!) }, .flight(.cockpit)),
        ("cockpit-side", { SurfaceScenes.simulation(SurfaceScenes.shots.first { $0.name == "mars-landed" }!) }, { var r = CameraRig.flight(.cockpit); r.yaw = 0.7; r.pitch = -0.25; return r }())
    ]
}
