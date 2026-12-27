import HelioraCore
import SwiftUI

struct PlannerView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        VStack(spacing: 0) {
            PlannerModes(model: model)
            HStack(spacing: 0) {
                left
                VStack(spacing: 12) { right }.frame(width: 344).padding(12)
            }
        }
        .onAppear {
            guard !model.isStill else { return }
            if model.planner.plan == nil { model.planner.origin = model.simulation.ship.reference; if model.planner.destination == model.planner.origin { model.planner.destination = .earth }; model.solveTransfer() }
            if model.plannerMode != .transfer { model.open(model.plannerMode) }
        }
    }

    @ViewBuilder private var left: some View {
        switch model.plannerMode {
        case .transfer:
            ZStack(alignment: .topLeading) { SceneView(model: model, kind: .planner); PlanSummary(model: model).padding(12) }.labelSpace()
        case .burn:
            ZStack(alignment: .bottom) { SceneView(model: model, kind: .map); StepBar(model: model).padding(12) }
                .overlay(alignment: .topTrailing) { SceneChip("Face the burn", icon: "scope") { model.faceBurn() }.glass(8).coversLabels().padding(12) }.labelSpace()
        case .porkchop:
            GeometryReader { g in VStack(spacing: 0) { PorkchopView(model: model).padding(.leading, 12).padding(.bottom, 12).frame(height: g.size.height * 0.60); SceneView(model: model, kind: .planner) } }
        case .sweep:
            GeometryReader { g in VStack(spacing: 0) { SweepPage(model: model, desk: model.sweep).padding(.leading, 12).padding(.bottom, 12).frame(height: g.size.height * 0.60); SweepOrrery(model: model, desk: model.sweep).overlay(alignment: .topTrailing) { if model.showsMachine { MachinePanel(store: model.machine) { model.toggleMachine() }.frame(width: 238).hudCard().padding(12) } }.labelSpace() } }
        case .assist:
            ZStack(alignment: .topLeading) { SceneView(model: model, kind: .planner); if let t = model.tour { TourLine(plan: t.plan).padding(12) } }.labelSpace()
        case .multiHop:
            ZStack(alignment: .topLeading) { SceneView(model: model, kind: .planner) }.labelSpace()
        case .aerobrake:
            GeometryReader { g in VStack(spacing: 0) {
                ZStack(alignment: .topLeading) { AerobrakeWorld(model: model, desk: model.aero); AerobrakeSeats(model: model, desk: model.aero).padding(12) }.labelSpace()
                HStack(spacing: 12) { AerobrakeMap(model: model, desk: model.aero); AerobrakeAlong(desk: model.aero).frame(width: 232) }.padding(.leading, 12).padding(.vertical, 12).frame(height: g.size.height * 0.46)
            } }
        case .compare:
            VStack(spacing: 0) { SceneView(model: model, kind: .planner); if let c = model.desk.comparison { CompareTable(c: c).padding(.leading, 12).padding(.vertical, 12) } }
        case .orbit:
            GeometryReader { g in VStack(spacing: 0) { SceneView(model: model, kind: .map); GroundTrackMap(model: model, store: model.telemetry).frame(height: min(g.size.height * 0.56, (g.size.width - 12) / 2)).padding(.leading, 12).padding(.vertical, 12) } }
        }
    }
    @ViewBuilder private var right: some View {
        if model.simulation.voyage != nil, model.plannerMode != .orbit { VoyageCard(model: model, store: model.telemetry).card() }
        switch model.plannerMode {
        case .transfer: TransferCard(model: model).frame(maxHeight: .infinity); NodeCard(model: model, store: model.telemetry)
        case .burn: ForecastCard(model: model, store: model.telemetry).frame(maxHeight: .infinity); NodeCard(model: model, store: model.telemetry)
        case .porkchop: PorkchopCard(model: model)
        case .sweep: SweepPageCard(model: model, desk: model.sweep)
        case .assist: AssistCard(model: model)
        case .multiHop: MultiHopPlannerCard(model: model)
        case .aerobrake: AerobrakeCard(model: model, desk: model.aero)
        case .compare: CompareCard(model: model)
        case .orbit: ElementsCard(model: model, store: model.telemetry)
        }
    }
}

/// The orrery under the live plot. In still pictures it is drawn anew when the trip changes.
private struct SweepOrrery: View {
    @ObservedObject var model: AppModel
    @ObservedObject var desk: SweepDesk
    var body: some View { SceneView(model: model, kind: .planner) }
}

/// The profile follows the desk.
private struct AerobrakeAlong: View {
    @ObservedObject var desk: AeroDesk
    var body: some View { if let p = desk.pass { AerobrakeProfile(pass: p) } }
}

private struct PlanSummary: View {
    @ObservedObject var model: AppModel
    var body: some View {
        if let p = model.planner.plan {
            VStack(alignment: .leading, spacing: 8) {
                Caption(p.kind.title, gold: true)
                Text("\(p.origin.name) → \(p.destination.name)").font(.system(size: 18, weight: .medium)).fontWidth(.expanded)
                HStack(spacing: 22) {
                    stat("Leaves", String(p.departure.label.prefix { $0 != "·" }).trimmingCharacters(in: .whitespaces)); stat("Flight time", Readout.duration(p.timeOfFlight)); stat("Total Δv", Readout.speed(p.total))
                    if let e = p.elements { stat("Eccentricity", String(format: "%.3f", e.eccentricity)); stat("Inclination", String(format: "%.1f°", e.inclination.degrees)) }
                }
                if let a = model.planner.alternative { Text("\(a.kind.title): \(Readout.duration(a.timeOfFlight)) for \(Readout.speed(a.total))").font(.system(size: 11)).foregroundStyle(.secondary) }
            }
            .hudCard(padding: 14)
        }
    }
    private func stat(_ n: String, _ v: String) -> some View { VStack(alignment: .leading, spacing: 2) { Caption(n); Text(v).font(.system(size: 14, weight: .semibold)).monospacedDigit().lineLimit(1).fixedSize() } }
}

private struct TransferCard: View {
    @ObservedObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Caption("Transfer calculator")
            HStack(spacing: 8) {
                bodyMenu("From", $model.planner.origin)
                Button { (model.planner.origin, model.planner.destination) = (model.planner.destination, model.planner.origin); model.solveTransfer() } label: { Image(systemName: "arrow.left.arrow.right").font(.system(size: 12, weight: .bold)).padding(6).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel("Swap").padding(.top, 14)
                bodyMenu("To", $model.planner.destination)
            }
            Choice(options: [(TransferKind.ballistic, "Ballistic"), (.torch, "Torch")], selection: Binding(get: { model.planner.kind }, set: { model.choose($0) }), stretch: true)
            if let p = model.planner.plan {
                VStack(alignment: .leading, spacing: 6) {
                    Caption("Burn breakdown")
                    burn("Departure", p.departureDeltaV, p.total, Theme.ice)
                    burn(p.kind == .torch ? "Braking" : "Arrival", p.arrivalDeltaV, p.total, Theme.gold)
                    Row("Total Δv", Readout.speed(p.total))
                    Row("Ship can still give", Readout.speed(model.simulation.deltaVRemaining), tint: p.total > model.simulation.deltaVRemaining ? Theme.red : nil)
                    if p.kind == .ballistic {
                        Row("Speed at infinity", "\(Readout.speed(p.departureExcess)) out · \(Readout.speed(p.arrivalExcess)) in")
                        Row("Leaves in", Readout.duration(p.departure - model.simulation.time))
                    } else { Row("Flip after", Readout.duration(p.timeOfFlight * Double(p.flipIndex ?? 0) / Double(max(1, p.path.count - 1)))) }
                    Row("Arrives", p.arrival.label)
                }.fixedSize(horizontal: false, vertical: true)
            } else if model.planner.isWorking { ProgressView("Searching launch windows…").controlSize(.small).frame(maxWidth: .infinity) }
            if let m = model.planner.message { Text(m).font(.system(size: 12)).foregroundStyle(Theme.red).fixedSize(horizontal: false, vertical: true) }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                ActionButton("Recalculate", icon: "arrow.clockwise") { model.solveTransfer() }.disabled(model.planner.isWorking)
                ActionButton(model.planner.kind == .torch ? "Fly it" : "Stage burn", icon: "flame.fill", primary: true) { model.commitPlan() }.disabled(model.planner.plan == nil)
            }
        }
        .fillFrame().card()
    }

    private func bodyMenu(_ title: String, _ binding: Binding<BodyID>) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Caption(title)
            if model.isStill {
                HStack { Text(binding.wrappedValue.name); Spacer(); Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary) }
                    .font(.system(size: 12)).padding(.horizontal, 8).padding(.vertical, 5).background(RoundedRectangle(cornerRadius: 6).fill(.primary.opacity(0.08)))
            } else {
                Picker(title, selection: Binding(get: { binding.wrappedValue }, set: { binding.wrappedValue = $0; model.solveTransfer() })) {
                    ForEach([BodyID.sol] + BodyID.heliocentric) { p in
                        Text(p.name).tag(p)
                        ForEach(Catalog.moons(of: p)) { m in Text("   " + m.name).tag(m.id) }
                    }
                }.labelsHidden()
            }
        }.frame(maxWidth: .infinity)
    }

    private func burn(_ name: String, _ v: Double, _ total: Double, _ color: Color) -> some View {
        VStack(spacing: 4) { Row(name, Readout.speed(v)); Meter(value: v / max(total, 1e-9), colors: [color.opacity(0.7), color]) }
    }
}

private struct NodeCard: View {
    @ObservedObject var model: AppModel
    @ObservedObject var store: TelemetryStore
    var body: some View {
        let sim = model.simulation, after = sim.node.map { sim.orbitAfterNode($0) }, r = Catalog.body(sim.ship.reference).radius
        VStack(alignment: .leading, spacing: 7) {
            HStack { Caption("Burn in \(sim.ship.reference.name) orbit"); Spacer(); if sim.node != nil { Text(Readout.speed(sim.node!.deltaV)).font(.system(size: 12, weight: .bold)).monospacedDigit() } }
            slider("Prograde", $model.planner.prograde, reach(model.planner.prograde), Theme.green)
            slider("Normal", $model.planner.normal, reach(model.planner.normal), Color(red: 0.75, green: 0.45, blue: 0.95))
            slider("Radial", $model.planner.radial, reach(model.planner.radial), Theme.ice)
            HStack(spacing: 8) {
                Text("Starts in").font(.system(size: 12)).foregroundStyle(.secondary).frame(width: 62, alignment: .leading)
                track($model.planner.delay, 60...max(sim.orbit.isBound ? min(sim.orbit.period, 40 * 86400) : 86400, model.planner.delay), movesTime: true)
                Text(Readout.duration(model.planner.delay)).font(.system(size: 11.5, weight: .semibold)).monospacedDigit().frame(width: 72, alignment: .trailing)
            }
            Divider()
            HStack(alignment: .top, spacing: 14) {
                VStack(spacing: 4) { Row("Pe", after.map { Readout.distance($0.periapsis - r) } ?? "—", tint: after.map { $0.periapsis < r } == true ? Theme.red : nil); Row("Ecc", after.map { String(format: "%.3f", $0.eccentricity) } ?? "—") }
                VStack(spacing: 4) { Row("Ap", after.map { $0.isBound ? Readout.distance($0.apoapsis - r) : "Escape" } ?? "—"); Row("Inc, ecliptic", after.map { String(format: "%.1f°", $0.inclination.degrees) } ?? "—") }
            }
            HStack(spacing: 8) {
                ActionButton("Clear", icon: "xmark") { model.clearNode() }.disabled(sim.node == nil)
                ActionButton(store.now.node?.armed == true ? "Armed" : "Execute burn", icon: "flame", primary: true) { model.executeNode(); model.tab = .flight }.disabled(sim.node == nil || store.now.node?.armed == true)
            }
        }
        .card()
    }
    private func reach(_ v: Double) -> ClosedRange<Double> { let m = max(5, abs(v) * 1.25); return -m...m }
    private func slider(_ name: String, _ v: Binding<Double>, _ range: ClosedRange<Double>, _ color: Color) -> some View {
        HStack(spacing: 8) {
            Text(name).font(.system(size: 12)).foregroundStyle(.secondary).frame(width: 62, alignment: .leading)
            track(v, range).tint(color)
            Text(String(format: "%+.3f", v.wrappedValue)).font(.system(size: 11.5, weight: .semibold)).monospacedDigit().frame(width: 72, alignment: .trailing)
        }
    }
    private func track(_ v: Binding<Double>, _ range: ClosedRange<Double>, movesTime: Bool = false) -> some View { Slider(value: Binding(get: { v.wrappedValue }, set: { v.wrappedValue = $0; model.updateNode(movesTime: movesTime) }), in: range).controlSize(.small) }
}
