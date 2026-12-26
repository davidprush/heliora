import HelioraCore
import SwiftUI

/// The bulge of the planet and the push of sunlight: switches, live numbers and the surface that the light pushes on.
struct ForcesCard: View {
    @ObservedObject var model: AppModel
    let now: ScienceNow
    @Binding var onProbes: Bool
    var controls = true

    var body: some View {
        let p = model.forces
        VStack(alignment: .leading, spacing: 3) {
            Caption(now.forces.map { "Perturbations · \(Catalog.body($0.body).name)" } ?? "Perturbations", gold: true)
            HStack(spacing: 5) {
                force("J2 bulge", "globe", p.oblateness, "Gravity of the bulge around the equator") { model.forces.oblateness.toggle() }
                force("Sunlight", "sun.max.fill", p.sunlight, "Push of sunlight on ship and probes") { model.forces.sunlight.toggle() }
            }.padding(.vertical, 3)
            if let r = now.forces {
                SmallRow("J2 pull", p.oblateness ? Readout.push(r.bulge) : "Off")
                SmallRow("Sunlight push", p.sunlight ? Readout.push(r.light) : "Off")
                SmallRow("Solar flux", flux(r.flux))
                HStack(spacing: 6) {
                    Text("Light").foregroundStyle(.secondary)
                    Spacer(minLength: 2)
                    Image(systemName: r.region == .sunlit ? "sun.max.fill" : r.region == .umbra ? "moon.fill" : "circle.lefthalf.filled").foregroundStyle(ScienceTint())
                    Text("\(r.region.title) · \(percent(r.share))").fontWeight(.semibold).monospacedDigit()
                }.font(.system(size: 11.5)).accessibilityElement(children: .combine)
                if let d = r.drift {
                    SmallRow("Node dΩ/dt", p.oblateness ? Readout.turnRate(d.nodePerDay) : "Off")
                    SmallRow("Periapsis dω/dt", p.oblateness ? Readout.turnRate(d.apsisPerDay) : "Off")
                    SmallRow("Sol moves", Readout.turnRate(r.sunRate))
                    if let h = r.nodeTime { SmallRow("Solar time at node", Readout.clock(h)) }
                }
                if let q = now.probe, let push = q.telemetry.push, let drift = q.telemetry.drift {
                    SmallRow("\(q.name), push", push > 0 ? Readout.push(push) : "None, in shadow")
                    SmallRow("\(q.name), carried", Readout.distance(drift))
                }
            }
            if controls {
                Divider().padding(.vertical, 3)
                Choice(options: [(false, "Ship"), (true, "Probes")], selection: $onProbes, stretch: true).padding(.bottom, 2)
                // The areas run over five powers of ten, so the slider is even in powers.
                slider("Area to mass", area(surface.wrappedValue.areaToMass), Binding(get: { log10(surface.wrappedValue.areaToMass) }, set: { surface.wrappedValue.areaToMass = rounded(pow(10, $0)).clamped(CraftSurface.areas.lowerBound, CraftSurface.areas.upperBound) }), -3...2)
                slider("Reflectivity Cr", String(format: "%.2f", surface.wrappedValue.reflectivity), Binding(get: { surface.wrappedValue.reflectivity }, set: { surface.wrappedValue.reflectivity = (($0 * 100).rounded() / 100).clamped(1, 2) }), CraftSurface.reflectivities)
            }
        }
    }
    private var surface: Binding<CraftSurface> { onProbes ? $model.forces.probe : $model.forces.ship }
    private func rounded(_ x: Double) -> Double { let u = pow(10, floor(log10(x)) - 1); return (x / u).rounded() * u }
    private func area(_ x: Double) -> String { (x < 0.0995 ? String(format: "%.4f", x) : x < 9.95 ? String(format: "%.2f", x) : String(format: "%.0f", x)) + " m²/kg" }
    private func flux(_ w: Double) -> String { w >= 100 ? Readout.grouped(w) + " W/m²" : String(format: "%.2f W/m²", w) }
    private func percent(_ v: Double) -> String { v > 0 && v < 0.01 ? "<1%" : v < 1 && v > 0.99 ? ">99%" : "\(Int((v * 100).rounded()))%" }

    private func force(_ name: String, _ icon: String, _ on: Bool, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) { Image(systemName: icon).frame(width: 14); Text(name).lineLimit(1); Spacer(minLength: 0) }
                .font(.system(size: 11.5, weight: .semibold)).padding(.horizontal, 8).padding(.vertical, 5).foregroundStyle(on ? .white : .primary)
                .background(RoundedRectangle(cornerRadius: 7).fill(on ? Theme.accent : Color.primary.opacity(0.07))).contentShape(RoundedRectangle(cornerRadius: 7))
        }.buttonStyle(.plain).help(help).accessibilityValue(on ? "On" : "Off")
    }
    private func slider(_ name: String, _ text: String, _ b: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            SmallRow(name, text)
            if model.isStill { StillSlider(value: (b.wrappedValue - range.lowerBound) / (range.upperBound - range.lowerBound)) } else { Slider(value: b, in: range).controlSize(.small).accessibilityLabel(name) }
        }
    }
}

/// The ground track of an orbit preset on a small map.
struct TrackCard: View {
    @ObservedObject var model: AppModel
    @ObservedObject var store: ExploreStore
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack { Caption("Ground track", gold: true); Spacer(); Text("Two turns, high points 180° apart").font(.system(size: 10.5)).foregroundStyle(.secondary) }
            GroundTrackView(model: model, sim: model.stage, turns: 2, before: 0).frame(height: 176)
        }.frame(width: 352).sceneCard(padding: 9)
    }
}
