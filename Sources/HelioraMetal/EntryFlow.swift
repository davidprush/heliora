import Foundation
import HelioraCore
import simd

/// Shape and strength of the glowing air around a ship that falls through an atmosphere, from its speed, the density of the air and the heating.
struct EntryFlow {
    var mach: Double
    /// Density over that of air at sea level.
    var density: Double
    /// Heating at the nose in MW/m².
    var heating: Double

    /// Gap between the nose and the shock in nose radii, for a blunt body after Billig (1967). It closes up as the ship gets faster.
    var standoff: Double { 0.143 * exp(3.24 / max(mach * mach, 1.2)) }
    /// Share of the glow that comes from gas torn into ions.
    var ions: Double { smooth(9, 24, mach) * smooth(0.02, 0.5, heating) }
    /// Strength of the glow from 0 to 1.
    var level: Double { heating <= 0.02 ? 0 : min(1, pow(heating / 1.1, 0.55)) }
    /// The trail glows until its ions have met their electrons again, which takes longer in thin air. Length in km.
    var trail: Double { mach < 6 ? 0 : level * (0.45 + 0.75 * ions) * (1 + 0.25 * min(2, max(0, -log10(max(density, 1e-9)) - 3))) }
    /// How strongly hot air bends the view.
    var shimmer: Double { min(1, level * 1.2) }

    private func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double { let t = min(1, max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t) }
}
