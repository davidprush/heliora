import HelioraCore
import HelioraMetal
import SwiftUI

struct OrreryView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        HStack(spacing: 0) {
            ZStack {
                SceneView(model: model, kind: .orrery)
                OrreryHUD(model: model, store: model.telemetry).padding(12)
                if model.showsMachine { MachinePanel(store: model.machine) { model.toggleMachine() }.frame(width: 238).hudCard().fillFrame(.trailing).padding(12) }
            }.labelSpace()
            BodyPanel(model: model, store: model.telemetry).frame(width: 318).padding(12)
        }
    }
}

private struct OrreryHUD: View {
    @ObservedObject var model: AppModel
    @ObservedObject var store: TelemetryStore
    private let beacons = SurveyBeacons()
    var body: some View {
        let t = store.now, swarm = beacons.telemetry(at: model.simulation.time)
        VStack {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Caption("Simulated time")
                    Text(t.time).font(.system(size: 14, weight: .semibold)).monospacedDigit()
                    Text("\(Readout.warp(t.warp)) · compressed distances, true directions").font(.system(size: 11)).foregroundStyle(.secondary)
                }.hudCard()
                Spacer()
                HStack(spacing: 6) {
                    ActionButton("Sun view") { model.focus = .sol; model.orreryCamera = .orrery }
                    ActionButton("Inner planets") { model.focus = .sol; model.orreryCamera.distance = 58 }
                    ActionButton("Focus \(model.selected.name)") { model.focus = model.selected; model.orreryCamera.distance = 14 }
                }.fixedSize().background(RoundedRectangle(cornerRadius: 9).fill(.black.opacity(0.62)).padding(-3)).coversLabels().environment(\.colorScheme, .dark)
            }
            Spacer()
            HStack(alignment: .bottom) {
                if !t.rules.hasSystems { upcoming(t) } else {
                VStack(alignment: .leading, spacing: 5) {
                    Caption("Dyson swarm staging", gold: true)
                    Text("Stage \(swarm.stage.rawValue) of 5 · \(swarm.stage.title)").font(.system(size: 13, weight: .semibold))
                    Row("Survey beacons", "\(swarm.collectors) on \(swarm.ringRadii.count) rings")
                    Row("Ring radii", String(format: "%.2f to %.2f AU", swarm.ringRadii.first!, swarm.ringRadii.last!))
                    Row("Power intercepted", String(format: "%.2f TW", swarm.power / 1e12))
                }.frame(width: 262).hudCard()
                }
                Spacer()
                if t.rules.hasSystems { contacts(t) }
            }
        }
        .environment(\.colorScheme, .dark)
    }

    /// The next few events, each one press away.
    private func upcoming(_ t: Telemetry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack { Caption("Next in the sky", gold: true); Spacer(); Button { model.atlasMode = .events; model.tab = .atlas } label: { Text("All events").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.ice) }.buttonStyle(.plain) }
            ForEach(model.events.prefix(4)) { e in
                HStack(spacing: 8) {
                    Text(e.title).fontWeight(.medium).lineLimit(1)
                    Spacer(minLength: 4)
                    Text("in " + Readout.duration(e.time - model.simulation.time)).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
                    HUDChip("Jump", on: false) { model.jump(to: e) }
                }.font(.system(size: 12))
            }
        }.frame(width: 330).hudCard().onAppear { model.refreshEvents() }
    }

    /// The nearest six, and the chosen one wherever it is.
    private func shown(_ t: Telemetry) -> [ContactLine] { let near = Array(t.contacts.prefix(6)); return near + t.contacts.filter { c in c.id == t.selected && !near.contains { $0.id == c.id } } }

    /// Tracks, nearest first, with the time their light takes to arrive.
    private func contacts(_ t: Telemetry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack { Caption("\(t.contacts.count) contacts"); Spacer(); Caption("Range · light delay") }
            if t.contacts.isEmpty { Text("Nothing in range").font(.system(size: 12)).foregroundStyle(.secondary) }
            ForEach(shown(t)) { c in
                let on = c.id == t.selected
                Button { model.selectContact(on ? nil : c.id) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: c.status == .locked ? "scope" : c.status == .coasting ? "circle.dotted" : "diamond.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(FlightHUD.color(c)).frame(width: 12)
                        Text(c.name).fontWeight(on ? .semibold : .regular).lineLimit(1)
                        Text(c.detail).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(Readout.distance(c.range)).monospacedDigit().lineLimit(1)
                        Text(c.delay < 1 ? String(format: "%.2f s", c.delay) : Readout.duration(c.delay)).monospacedDigit().foregroundStyle(.secondary).frame(width: 58, alignment: .trailing)
                    }
                    .font(.system(size: 11.5)).padding(.horizontal, 5).padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 5).fill(on ? Theme.accent.opacity(0.35) : .clear)).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }.frame(width: 384).hudCard()
    }
}

private struct BodyPanel: View {
    @ObservedObject var model: AppModel
    @ObservedObject var store: TelemetryStore
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let body_ = Catalog.body(model.selected), t = store.now
        VStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Caption("Measured data").padding(.bottom, 6)
                HStack(spacing: 0) { cell("Body", 74, .leading); cell("AU", 46); cell("Diameter", 78); cell("Period", 58); cell("g", 38) }.font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary).padding(.bottom, 3)
                ForEach([BodyID.sol] + BodyID.heliocentric) { id in
                    let b = Catalog.body(id), on = model.selected == id
                    Button { model.setTarget(id) } label: {
                        HStack(spacing: 0) {
                            cell(id.name, 74, .leading).fontWeight(.semibold)
                            cell(id == .sol ? "—" : String(format: "%.2f", b.semiMajorAxis / Astro.au), 46)
                            cell(Readout.grouped(b.radius * 2), 78)
                            cell(id == .sol ? "—" : b.periodDays > 1000 ? String(format: "%.1f y", b.periodDays / 365.25) : String(format: "%.0f d", b.periodDays), 58)
                            cell(b.surfaceGravity < 0.05 ? "< 0.1" : String(format: "%.1f", b.surfaceGravity), 38)
                        }
                        .font(.system(size: 11.5)).monospacedDigit().frame(maxHeight: .infinity)
                        .background(RoundedRectangle(cornerRadius: 5).fill(on ? Theme.accent.opacity(0.24) : .clear)).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    if id != .churyumov { Rectangle().fill(Theme.border(scheme).opacity(0.6)).frame(height: 0.5) }
                }
                Text("Diameter in km, gravity in m/s².").font(.system(size: 10)).foregroundStyle(.secondary).padding(.top, 6)
            }
            .fillFrame().card(padding: 12)
            VStack(alignment: .leading, spacing: 6) {
                Caption(body_.classTitle)
                Text(body_.id.fullName).lineLimit(1).minimumScaleFactor(0.7).font(.system(size: 19, weight: .medium)).fontWidth(.expanded)
                Text(body_.note).font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Row("Atmosphere", body_.atmosphere)
                let seen = t.sees(.body(body_.id))
                Row("Range from ship", Readout.distance(seen.range))
                Row("Light time · phase", Readout.lightTime(seen.lightTime) + " · " + Readout.phase(seen.phase))
                HStack(spacing: 8) {
                    ActionButton("Quick transfer", icon: "paperplane.fill", primary: true) { model.beginTransfer(model.selected); if model.simulation.transfer != nil { model.tab = .flight } }.disabled(model.selected == t.reference)
                    ActionButton("Plan", icon: "point.topleft.down.to.point.bottomright.curvepath") { model.planner.origin = t.reference; model.planner.destination = model.selected; model.tab = .planner; model.solveTransfer() }.disabled(model.selected == t.reference)
                }.padding(.top, 4)
                ActionButton("Visit now, without the trip", icon: "location.fill") { model.visit(model.selected); model.tab = .flight }
            }
            .card(padding: 12)
        }
    }
    private func cell(_ s: String, _ w: CGFloat, _ a: Alignment = .trailing) -> some View { Text(s).lineLimit(1).minimumScaleFactor(0.8).frame(width: w, alignment: a) }
}
