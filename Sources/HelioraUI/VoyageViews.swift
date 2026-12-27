import HelioraCore
import HelioraMetal
import simd
import SwiftUI

/// The planner's pages as a row of buttons.
struct PlannerModes: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var model: AppModel
    var body: some View {
        HStack(spacing: 6) {
            ForEach(PlannerMode.allCases) { m in
                let on = model.plannerMode == m
                Button { model.open(m) } label: {
                    HStack(spacing: 5) { Image(systemName: m.icon).font(.system(size: 11.5, weight: .semibold)); Text(m.title).lineLimit(1).minimumScaleFactor(0.75) }
                        .font(.system(size: 11.5, weight: .semibold)).padding(.horizontal, 6).padding(.vertical, 7).frame(maxWidth: .infinity).foregroundStyle(on ? .white : .primary)
                        .background(RoundedRectangle(cornerRadius: 8).fill(on ? Theme.accent : Color.primary.opacity(0.05))).overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(on ? .clear : Theme.border(scheme))).contentShape(RoundedRectangle(cornerRadius: 8))
                }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }.padding(.horizontal, 12).padding(.vertical, 8)
    }
}

/// A menu of the bodies that circle the Sun.
struct TripMenu: View {
    @ObservedObject var model: AppModel
    var body: some View {
        HStack(spacing: 8) {
            menu("From", model.desk.origin) { model.choosePorkchop(from: $0, to: model.desk.destination) }
            Button { model.choosePorkchop(from: model.desk.destination, to: model.desk.origin) } label: { Image(systemName: "arrow.left.arrow.right").font(.system(size: 12, weight: .bold)).padding(6).contentShape(Rectangle()) }.buttonStyle(.plain).padding(.top, 14).accessibilityLabel("Swap")
            menu("To", model.desk.destination) { model.choosePorkchop(from: model.desk.origin, to: $0) }
        }
    }
    private func menu(_ title: String, _ value: BodyID, _ set: @escaping (BodyID) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Caption(title)
            if model.isStill {
                HStack { Text(value.name); Spacer(); Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary) }
                    .font(.system(size: 12)).padding(.horizontal, 8).padding(.vertical, 5).background(RoundedRectangle(cornerRadius: 6).fill(.primary.opacity(0.08)))
            } else {
                Picker(title, selection: Binding(get: { value }, set: set)) { ForEach(BodyID.planets + BodyID.dwarfs, id: \.self) { Text($0.name).tag($0) } }.labelsHidden()
            }
        }.frame(maxWidth: .infinity)
    }
}

/// What every planner page says while it works or when it has no answer.
struct DeskStatus: View {
    @ObservedObject var model: AppModel
    let text: String
    var body: some View {
        if model.desk.isWorking { HStack(spacing: 8) { ProgressView().controlSize(.small); Text(text).font(.system(size: 12)).foregroundStyle(.secondary) }.frame(maxWidth: .infinity) }
        if let m = model.desk.message { Text(m).font(.system(size: 12)).foregroundStyle(Theme.red).fixedSize(horizontal: false, vertical: true) }
    }
}
/// Buttons that hand a trip to the flight computer.
struct FlyButtons: View {
    @ObservedObject var model: AppModel
    let title: String, plan: VoyagePlan?
    var body: some View {
        VStack(spacing: 8) {
            if let p = plan, model.simulation.ship.reference != p.origin { Text("The ship is at \(model.simulation.ship.reference.name). Choose it as the origin to fly.").font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading) }
            ActionButton(title, icon: "paperplane.fill", primary: true) { if let plan { model.fly(plan) } }.disabled(!ready)
            ActionButton("Wait for the departure date", icon: "clock") { if let plan { model.fly(plan, skipWait: false) } }.disabled(!ready)
        }
    }
    private var ready: Bool { plan != nil && model.simulation.voyage == nil && plan?.origin == model.simulation.ship.reference && !model.desk.isWorking }
}

// MARK: Burn handles

struct ForecastCard: View {
    @ObservedObject var model: AppModel
    @ObservedObject var store: TelemetryStore
    var body: some View {
        let sim = model.simulation
        VStack(alignment: .leading, spacing: 7) {
            HStack { Caption("Burn on the board"); Spacer(); if let n = sim.node { Text(sim.executeNodeArmed ? "Armed" : Readout.speed(n.deltaV)).font(.system(size: 13, weight: .bold)).monospacedDigit().foregroundStyle(sim.executeNodeArmed ? Theme.goldText(scheme) : .primary) } }
            if let f = model.forecast {
                Meter(value: f.node.deltaV / max(sim.deltaVRemaining, 1e-6), colors: [Theme.green, f.budgetLeft < 0 ? Theme.red : Theme.gold])
                Row("Δv left after it", Readout.speed(f.budgetLeft), tint: f.budgetLeft < 0 ? Theme.red : nil)
                Row("Burn time", Readout.duration(f.burnTime))
                Row(f.ignition >= sim.time ? "Ignition in" : "Ignition was", Readout.duration(abs(f.ignition - sim.time)), tint: f.ignition - sim.time < 60 ? Theme.goldText(scheme) : nil)
                Row("Propellant", String(format: "%.2f%% of the load", f.propellantShare * 100))
                Divider()
                Row("New periapsis", f.after.periapsisAltitude > 0 ? Readout.distance(f.after.periapsisAltitude) : "Below ground", tint: f.after.periapsisAltitude > 0 ? nil : Theme.red)
                Row("New apoapsis", f.after.apoapsisAltitude.isFinite ? Readout.distance(f.after.apoapsisAltitude) : "Escape")
                Row("Eccentricity", String(format: "%.4f", f.after.elements.eccentricity))
                Row("Inclination, equator", String(format: "%.2f°", f.after.equatorialInclination.degrees))
                Row("Period", f.after.elements.isBound ? Readout.duration(f.after.elements.period) : "—")
                if f.hits { Text("This path meets the ground.").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.red) }
                if let e = f.encounter { Row("Meets \(e.body.name)", "\(Readout.distance(e.altitude)) in \(Readout.duration(e.time - sim.time))", tint: Theme.goldText(scheme)) }
                Spacer(minLength: 0)
                Text("Drag an arrow in the view to change the burn. Drag the diamond to move it along the orbit. Hold Option for fine steps.").font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Put a burn on the orbit, then pull its arrows in the view. The path after the burn follows as you drag.").font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                ActionButton("Add a burn", icon: "plus", primary: true) { model.addNode() }.disabled(sim.voyage != nil || sim.transfer != nil)
                Spacer(minLength: 0)
            }
        }.fillFrame().card()
    }
    @Environment(\.colorScheme) private var scheme
}

/// Step buttons for each arrow, for small and exact changes.
struct StepBar: View {
    @ObservedObject var model: AppModel
    var body: some View {
        if model.simulation.node != nil {
            HStack(spacing: 10) {
                pair("Prograde", .prograde, .retrograde, Theme.gold); pair("Normal", .normal, .antinormal, Color(red: 0.90, green: 0.55, blue: 1)); pair("Radial", .radialOut, .radialIn, Theme.ice); pair("Time", .time, nil, Theme.gold)
            }.hudCard(padding: 9)
        }
    }
    private func pair(_ name: String, _ up: NodeHandle, _ down: NodeHandle?, _ tint: Color) -> some View {
        VStack(spacing: 4) {
            Text(name).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(tint)
            HStack(spacing: 4) {
                button("minus") { if let down { model.step(down, 0.01) } else { model.step(up, -10) } }
                button("plus") { model.step(up, down == nil ? 10 : 0.01) }
            }
        }.help(down == nil ? "10 seconds a press" : "10 m/s a press")
    }
    private func button(_ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 11, weight: .bold)).frame(width: 26, height: 20).background(RoundedRectangle(cornerRadius: 5).fill(.primary.opacity(0.13))).contentShape(Rectangle()) }.buttonStyle(.plain)
    }
}

// MARK: Porkchop plot

struct PorkchopView: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(model.desk.origin.name) → \(model.desk.destination.name)").font(.system(size: 16, weight: .semibold)).fontWidth(.expanded)
                Spacer()
                Choice(options: PorkchopMetric.allCases.map { ($0, $0.title) }, selection: Binding(get: { model.desk.metric }, set: { model.setMetric($0) })).fixedSize()
            }
            PorkchopPlot(chop: model.desk.chop, picture: model.desk.picture, metric: model.desk.metric, mark: model.desk.pick, isWorking: model.desk.isWorking) { model.pickTransfer($0) }
        }.card()
    }
}

/// A plot of departure and arrival dates with its scale. A press or a drag chooses a trip.
struct PorkchopPlot: View {
    let chop: Porkchop?, picture: CGImage?, metric: PorkchopMetric, mark: SIMD2<Double>?, isWorking: Bool
    let choose: (SIMD2<Double>) -> Void
    var body: some View {
        HStack(alignment: .top, spacing: 8) { plot; scale.frame(width: 64) }
    }

    @ViewBuilder private var plot: some View {
        GeometryReader { g in
            let left = 74.0, bottom = 34.0, w = max(10, g.size.width - left), h = max(10, g.size.height - bottom)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 4).fill(Color(red: 0.03, green: 0.05, blue: 0.10)).frame(width: w, height: h).offset(x: left)
                if let i = picture { Image(decorative: i, scale: 1).resizable().interpolation(.high).frame(width: w, height: h).offset(x: left) }
                if let c = chop {
                    Canvas { ctx, _ in lines(ctx, c, left, w, h) }
                } else if isWorking { ProgressView().controlSize(.small).position(x: left + w / 2, y: h / 2).environment(\.colorScheme, .dark) }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in choose(SIMD2((v.location.x - left) / w, 1 - v.location.y / h)) })
        }
        .accessibilityLabel("Porkchop plot of departure and arrival dates")
    }

    private func lines(_ ctx: GraphicsContext, _ c: Porkchop, _ left: Double, _ w: Double, _ h: Double) {
        let from = c.departures.first!, to = c.departures.last!, low = c.arrivals.first!, high = c.arrivals.last!, wide = to - from, tall = high - low
        func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: left + x * w, y: (1 - y) * h) }
        // Lines of equal flight time.
        let least = max(0, low - to), most = high - from, step = PorkchopPlot.nice((most - least) / 6)
        var d = (least / step).rounded(.up) * step
        while d < most {
            // y tall + low - from - x wide = d
            func y(_ x: Double) -> Double { (d + x * wide - (low - from)) / tall }
            var p = Path(), started = false, label: CGPoint?
            for k in 0...60 { let x = Double(k) / 60, v = y(x); guard (0...1).contains(v) else { continue }; if started { p.addLine(to: at(x, v)) } else { p.move(to: at(x, v)); started = true }; if v < 0.95, x < 0.97 { label = at(x, v) } }
            ctx.stroke(p, with: .color(.white.opacity(0.34)), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
            if d > 0, let l = label, l.x > left + 30 { ctx.draw(Text("\(Int(d / Astro.day)) d").font(.system(size: 10, weight: .semibold)).foregroundStyle(.white.opacity(0.85)), at: CGPoint(x: l.x - 14, y: l.y - 8)) }
            d += step
        }
        for k in 0...4 {
            let x = Double(k) / 4, day = Readout.date(from + wide * x), mark = Readout.date(low + tall * x)
            ctx.draw(Text(day).font(.system(size: 10)).foregroundStyle(.secondary), at: CGPoint(x: left + w * x + (k == 0 ? 26 : k == 4 ? -32 : 0), y: h + 11))
            ctx.draw(Text(mark).font(.system(size: 10)).foregroundStyle(.secondary), at: CGPoint(x: left - 6, y: h * (1 - x) + (k == 0 ? -6 : k == 4 ? 6 : 0)), anchor: .trailing)
        }
        ctx.draw(Text("Departure from \(c.origin.name)").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.secondary), at: CGPoint(x: left + w / 2, y: h + 26))
        if let b = c.bestPlan { let q = c.place(of: b), p = at(q.x, q.y); ctx.stroke(Path(ellipseIn: CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10)), with: .color(.white), lineWidth: 1.6) }
        if let q = mark {
            let p = at(q.x, q.y)
            var cross = Path()
            cross.move(to: CGPoint(x: left, y: p.y)); cross.addLine(to: CGPoint(x: left + w, y: p.y)); cross.move(to: CGPoint(x: p.x, y: 0)); cross.addLine(to: CGPoint(x: p.x, y: h))
            ctx.stroke(cross, with: .color(.white.opacity(0.75)), lineWidth: 1)
            ctx.fill(Path(ellipseIn: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)), with: .color(Theme.gold)); ctx.stroke(Path(ellipseIn: CGRect(x: p.x - 7, y: p.y - 7, width: 14, height: 14)), with: .color(.black.opacity(0.6)), lineWidth: 1.5)
        }
    }
    static func nice(_ seconds: Double) -> Double { let d = seconds / Astro.day; return ([10, 20, 25, 50, 100, 200, 250, 500, 1000, 2000, 2500, 5000, 10_000, 20_000].first { $0 >= d } ?? 50_000) * Astro.day }

    @ViewBuilder private var scale: some View {
        if let c = chop {
            let r = PorkchopPicture.range(c, metric), n = Int(PorkchopPicture.bands)
            VStack(alignment: .leading, spacing: 4) {
                Text(metric == .c3 ? "km²/s²" : "km/s").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                HStack(spacing: 5) {
                    VStack(spacing: 0) { ForEach((0..<n).reversed(), id: \.self) { i in let q = PorkchopPicture.color((Double(i) + 0.5) / Double(n)); Rectangle().fill(Color(red: q.x, green: q.y, blue: q.z)) } }.frame(width: 14)
                    VStack(alignment: .leading) {
                        ForEach([1.0, 0.75, 0.5, 0.25, 0], id: \.self) { t in
                            Text(String(format: "%.0f", r.lowerBound * pow(r.upperBound / max(r.lowerBound, 1e-6), t))).font(.system(size: 10)).monospacedDigit().foregroundStyle(.secondary)
                            if t > 0 { Spacer(minLength: 0) }
                        }
                    }
                }
            }.padding(.bottom, 34)
        }
    }
}

struct PorkchopCard: View {
    @ObservedObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Caption("Launch window")
            TripMenu(model: model)
            DeskStatus(model: model, text: "Working out the plot…")
            if let p = model.desk.plan, let b = model.desk.budget {
                Divider()
                Caption("Chosen transfer", gold: true)
                Row("Departure", Readout.date(p.departure))
                Row("Arrival", Readout.date(p.arrival))
                Row("Flight time", Readout.duration(p.duration))
                Row("Leaves in", Readout.duration(p.departure - model.simulation.time))
                Divider()
                Row("Launch energy C3", String(format: "%.2f km²/s²", b.c3))
                Row("Departure burn", Readout.speed(b.departure))
                Row("Capture burn", Readout.speed(b.arrival))
                Row("Total Δv", Readout.speed(b.total), tint: b.total > model.simulation.deltaVRemaining ? Theme.red : nil)
                if let l = p.leg(0) { Row("Arrival speed v∞", Readout.speed(l.excessIn.length)) }
                Row("Ship can give", Readout.speed(model.simulation.deltaVRemaining))
                ActionButton("Go to the cheapest", icon: "smallcircle.filled.circle") { model.pickCheapest() }
            }
            Text("Click anywhere on the plot. The orrery shows that transfer, and the ship can fly it.").font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            FlyButtons(model: model, title: "Fly this transfer", plan: model.desk.budget == nil ? nil : model.desk.plan)
        }.fillFrame().card()
    }
}

// MARK: Gravity assist

struct AssistCard: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Caption("Gravity assist")
            VStack(spacing: 3) {
                ForEach(GravityAssist.routes.indices, id: \.self) { i in
                    let on = model.desk.route == i, r = GravityAssist.routes[i]
                    Button { model.chooseRoute(i) } label: {
                        HStack { Text(r.title).fontWeight(on ? .semibold : .regular); Spacer(); if let s = model.desk.tours[r.id] { Text(Readout.speed(s.budget.total)).monospacedDigit().foregroundStyle(on ? .white.opacity(0.85) : .secondary) } }
                            .font(.system(size: 12)).padding(.horizontal, 8).padding(.vertical, 5).foregroundStyle(on ? .white : .primary)
                            .background(RoundedRectangle(cornerRadius: 6).fill(on ? Theme.accent : Color.primary.opacity(0.05))).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            DeskStatus(model: model, text: "Searching launch dates…")
            if let t = model.tour {
                Divider()
                ForEach(t.budget.passes.indices, id: \.self) { i in
                    let f = t.budget.passes[i]
                    Caption("Pass of \(f.body.name)", gold: true)
                    Row("Closest approach", Readout.distance(f.altitude))
                    Row("Speed v∞", "\(Readout.speed(f.incoming.length)) in · \(Readout.speed(f.outgoing.length)) out")
                    Row("Path turns by", String(format: "%.1f°", f.turn.degrees))
                    Row("Given by gravity", Readout.speed(f.gain), tint: Theme.greenText(scheme))
                    Row("Burn at the pass", Readout.speed(f.burn))
                }
                Divider()
                Row("Departure · C3", "\(Readout.speed(t.budget.departure)) · \(String(format: "%.1f", t.budget.c3))")
                Row("Capture burn", Readout.speed(t.budget.arrival))
                Row("Total Δv", Readout.speed(t.budget.total))
                if let d = t.directTotal, let s = t.saving {
                    Row("Direct trip", Readout.speed(d))
                    Row(s >= 0 ? "Saves" : "Costs more by", Readout.speed(abs(s)), tint: s >= 0 ? Theme.greenText(scheme) : Theme.goldText(scheme))
                }
            }
            Spacer(minLength: 0)
            FlyButtons(model: model, title: "Fly this tour", plan: model.tour?.plan)
        }.fillFrame().card()
    }
}
/// The dates of a tour along a line.
struct TourLine: View {
    let plan: VoyagePlan
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(plan.bodies.map(\.name).joined(separator: " → ")).font(.system(size: 17, weight: .medium)).fontWidth(.expanded)
            HStack(alignment: .top, spacing: 0) {
                ForEach(plan.bodies.indices, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 2) {
                        Caption(i == 0 ? "Depart" : i == plan.bodies.count - 1 ? "Arrive" : "Pass", gold: i > 0 && i < plan.bodies.count - 1)
                        Text(plan.bodies[i].name).font(.system(size: 13, weight: .semibold)); Text(Readout.date(plan.times[i])).font(.system(size: 11.5)).monospacedDigit().foregroundStyle(.secondary)
                    }
                    if i < plan.bodies.count - 1 { VStack(spacing: 3) { Text(Readout.duration(plan.times[i + 1] - plan.times[i])).font(.system(size: 10.5)).monospacedDigit().foregroundStyle(.secondary); Rectangle().fill(.primary.opacity(0.35)).frame(height: 1) }.frame(width: 84).padding(.top, 9).padding(.horizontal, 8) }
                }
            }
        }.hudCard(padding: 13)
    }
}

// MARK: Hohmann against torch

struct CompareTable: View {
    @Environment(\.colorScheme) private var scheme
    let c: TripComparison
    var body: some View {
        let h = c.hohmann, t = c.torch
        VStack(alignment: .leading, spacing: 9) {
            HStack { Text("\(c.origin.name) → \(c.destination.name)").font(.system(size: 16, weight: .semibold)).fontWidth(.expanded); Spacer(); head("Hohmann", Theme.greenText(scheme)); head("Torch", Theme.goldText(scheme)) }
            line("Total Δv", Readout.speed(h.total), Readout.speed(t.total), h.total, t.total)
            line("Travel time", Readout.duration(h.time), Readout.duration(t.time), h.time, t.time)
            line("Wait for the window", Readout.duration(h.wait), "None", h.wait, 0)
            line("Highest speed", Readout.speed(h.peakSpeed), Readout.speed(t.peakSpeed), h.peakSpeed, t.peakSpeed)
            line("Propellant share of mass", percent(h.massFraction), percent(t.massFraction), h.massFraction, t.massFraction)
            line("Drive runs for", Readout.duration(h.burnTime), Readout.duration(t.burnTime), h.burnTime, t.burnTime)
        }.card()
    }
    private func percent(_ x: Double) -> String { String(format: x < 0.1 ? "%.2f%%" : "%.1f%%", x * 100) }
    private func head(_ t: String, _ c: Color) -> some View { Text(t).font(.system(size: 12.5, weight: .bold)).foregroundStyle(c).frame(width: 150, alignment: .leading) }
    /// Both values, with bars on a root scale so the smaller one stays visible.
    private func line(_ name: String, _ a: String, _ b: String, _ x: Double, _ y: Double) -> some View {
        let top = max(x, y, 1e-9)
        return HStack {
            Text(name).font(.system(size: 12.5)).foregroundStyle(.secondary); Spacer(minLength: 4)
            ForEach(0..<2, id: \.self) { i in
                VStack(alignment: .leading, spacing: 3) {
                    Text(i == 0 ? a : b).font(.system(size: 13, weight: .semibold)).monospacedDigit().lineLimit(1)
                    Meter(value: sqrt((i == 0 ? x : y) / top), colors: i == 0 ? [Theme.green.opacity(0.7), Theme.green] : [Theme.gold.opacity(0.7), Theme.gold])
                }.frame(width: 150)
            }
        }
    }
}
struct CompareCard: View {
    @ObservedObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Caption("Two ways to go")
            TripMenu(model: model)
            DeskStatus(model: model, text: "Working out both trips…")
            if let c = model.desk.comparison {
                Divider()
                Row("Torch arrives sooner by", Readout.duration(c.timeSaved))
                Row("Torch costs more by", Readout.speed(c.torch.total - c.hohmann.total))
                Row("Torch acceleration", String(format: "%.3f g on average", c.torchAcceleration))
                Row("Speed at the flip", Readout.speed(c.flipSpeed))
                Row("Hohmann leaves", Readout.date(c.hohmannPlan.departure))
                Row("Hohmann arrives", Readout.date(c.hohmannPlan.arrival))
                if !c.torch.isAffordable { Text("The tanks do not hold enough for the torch trip.").font(.system(size: 12)).foregroundStyle(Theme.red).fixedSize(horizontal: false, vertical: true) }
                Text("A Hohmann transfer coasts half an orbit around the Sun and needs the planets to line up. The torch burns all the way, turns over in the middle and leaves at once.").font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            let here = model.desk.comparison.map { $0.origin == model.simulation.ship.reference } ?? false
            ActionButton("Fly Hohmann", icon: "circle.lefthalf.filled", primary: true) { if let c = model.desk.comparison { model.fly(c.hohmannPlan) } }.disabled(!here || model.simulation.voyage != nil)
            ActionButton("Fly torch", icon: "flame.fill", primary: true) { model.flyTorch() }.disabled(!here || model.desk.comparison?.torch.isAffordable != true || model.simulation.voyage != nil)
        }.fillFrame().card()
    }
}

// MARK: Orbit and ground track

struct GroundTrackMap: View {
    @ObservedObject var model: AppModel
    @ObservedObject var store: TelemetryStore
    var body: some View { GroundTrackView(model: model, sim: model.simulation, turns: model.trackTurns, before: 0.5) }
}
struct GroundTrackView: View {
    @ObservedObject var model: AppModel
    let sim: Simulation, turns: Double, before: Double
    var body: some View {
        let id = sim.ship.reference, body = Catalog.body(id)
        GeometryReader { g in
            if id == .sol { Text("The ship circles the Sun. A ground track needs a planet or a moon below.").font(.system(size: 13)).foregroundStyle(.white.opacity(0.7)).fillFrame(.center).background(.black) } else {
                let track = GroundTrack.trace(sim.ship.local, around: id, at: sim.time, turns: turns, before: before, samplesPerTurn: sim.orbit.eccentricity > 0.3 ? 480 : 150, oblate: sim.perturbations.oblateness), here = GroundTrack.point(sim.ship.local.position, over: body, at: sim.time)
                let q = body.orientation(at: sim.time).inverse, sun = Landmark.latitudeLongitude(q.act(-sim.ephemeris[id].position).normalizedOrZero)
                ZStack(alignment: .topLeading) {
                    if let i = GroundMaps.shared.image(id, wait: model.isStill, ready: { model.objectWillChange.send() }) { Image(decorative: i, scale: 1).resizable().interpolation(.high).frame(width: g.size.width, height: g.size.height) } else { Color.black }
                    Canvas { c, size in draw(c, size, track, here, sun, id, now: sim.time) }.environment(\.colorScheme, .dark)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8)).overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(0.18)))
        .accessibilityLabel("Ground track map")
    }
    private func draw(_ c: GraphicsContext, _ size: CGSize, _ track: [GroundTrack.Point], _ here: GroundTrack.Point, _ sun: (latitude: Double, longitude: Double), _ id: BodyID, now: SimulationTime) {
        func at(_ lat: Double, _ lon: Double) -> CGPoint { CGPoint(x: lon / 360 * size.width, y: (90 - lat) / 180 * size.height) }
        // Night side.
        var night = Path()
        let steps = 120, down = sun.latitude < 0
        for k in 0...steps {
            let lon = Double(k) / Double(steps) * 360, tilt = abs(sun.latitude) < 0.3 ? (sun.latitude < 0 ? -0.3 : 0.3) : sun.latitude
            let lat = atan(-cos((lon - sun.longitude).radians) / tan(tilt.radians)).degrees
            if k == 0 { night.move(to: at(lat, lon)) } else { night.addLine(to: at(lat, lon)) }
        }
        night.addLine(to: at(down ? 90 : -90, 360)); night.addLine(to: at(down ? 90 : -90, 0)); night.closeSubpath()
        c.fill(night, with: .color(.black.opacity(0.48)))
        var grid = Path()
        for lon in stride(from: 0.0, through: 360, by: 30) { grid.move(to: at(90, lon)); grid.addLine(to: at(-90, lon)) }
        for lat in stride(from: -60.0, through: 60, by: 30) { grid.move(to: at(lat, 0)); grid.addLine(to: at(lat, 360)) }
        c.stroke(grid, with: .color(.white.opacity(0.16)), lineWidth: 0.7)
        var equator = Path(); equator.move(to: at(0, 0)); equator.addLine(to: at(0, 360)); c.stroke(equator, with: .color(.white.opacity(0.36)), lineWidth: 0.9)
        for lon in stride(from: 30.0, to: 360, by: 60) { c.draw(Text(lon <= 180 ? "\(Int(lon))°E" : "\(Int(360 - lon))°W").font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.75)), at: CGPoint(x: at(0, lon).x, y: size.height - 8)) }
        for lat in [-60.0, -30, 30, 60] { c.draw(Text("\(Int(abs(lat)))°\(lat > 0 ? "N" : "S")").font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.75)), at: CGPoint(x: 6, y: at(lat, 0).y - 7), anchor: .leading) }
        if id != .earth { for l in Landmark.on(id).prefix(9) { let p = at(l.latitude, l.longitude); c.fill(Path(ellipseIn: CGRect(x: p.x - 1.5, y: p.y - 1.5, width: 3, height: 3)), with: .color(.white.opacity(0.8))); c.draw(Text(l.name).font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.8)), at: CGPoint(x: p.x + 5, y: p.y), anchor: p.x > size.width - 90 ? .trailing : .leading) } }
        for (part, color, width) in [(track.filter { $0.time <= now }, Color.white.opacity(0.55), 1.4), (track.filter { $0.time >= now }, Theme.gold, 2.0)] {
            for s in GroundTrack.strips(part) where s.count > 1 {
                var p = Path()
                p.move(to: at(s[0].latitude, s[0].longitude)); for q in s.dropFirst() { p.addLine(to: at(q.latitude, q.longitude)) }
                c.stroke(p, with: .color(.black.opacity(0.45)), lineWidth: width + 1.6); c.stroke(p, with: .color(color), lineWidth: width)
            }
        }
        let p = at(here.latitude, here.longitude)
        c.fill(Path(ellipseIn: CGRect(x: p.x - 4.5, y: p.y - 4.5, width: 9, height: 9)), with: .color(Color(red: 0.45, green: 0.90, blue: 1))); c.stroke(Path(ellipseIn: CGRect(x: p.x - 8, y: p.y - 8, width: 16, height: 16)), with: .color(.white), lineWidth: 1.4)
    }
}
/// Maps are drawn once, away from the main thread.
final class GroundMaps {
    static let shared = GroundMaps()
    private var images: [BodyID: CGImage] = [:], asked: Set<BodyID> = []
    func image(_ id: BodyID, wait: Bool, ready: @escaping () -> Void) -> CGImage? {
        if let i = images[id] { return i }
        if wait { images[id] = GroundMap.image(of: id); return images[id] }
        if asked.insert(id).inserted { DispatchQueue.global(qos: .userInitiated).async { let i = GroundMap.image(of: id); DispatchQueue.main.async { self.images[id] = i; ready() } } }
        return nil
    }
}

struct ElementsCard: View {
    @ObservedObject var model: AppModel
    @ObservedObject var store: TelemetryStore
    var body: some View {
        let sim = model.simulation, r = OrbitReport(local: sim.ship.local, around: sim.ship.reference), e = r.elements
        VStack(alignment: .leading, spacing: 5) {
            Caption("Orbit around \(r.body.name)", gold: true)
            Row("Semi-major axis a", e.isBound ? Readout.grouped(e.semiMajorAxis, digits: 1) + " km" : Readout.distance(e.semiMajorAxis))
            Row("Eccentricity e", String(format: "%.6f", e.eccentricity))
            Row("Inclination i, equator", String(format: "%.3f°", r.equatorialInclination.degrees))
            Row("Inclination i, ecliptic", String(format: "%.3f°", e.inclination.degrees))
            Row("Ascending node Ω", String(format: "%.3f°", turn(e.ascendingNode)))
            Row("Argument of periapsis ω", String(format: "%.3f°", turn(e.argumentOfPeriapsis)))
            Row("True anomaly ν", String(format: "%.3f°", turn(e.trueAnomaly)))
            Row("Period T", e.isBound ? Readout.duration(e.period) : "Open orbit")
            if sim.perturbations.oblateness, let d = OrbitDrift(sim.ship.local, around: sim.ship.reference) {
                Row("Node drift dΩ/dt", Readout.turnRate(d.nodePerDay))
                Row("Periapsis drift dω/dt", Readout.turnRate(d.apsisPerDay))
            }
            Divider()
            Row("Periapsis altitude", Readout.distance(r.periapsisAltitude), tint: r.periapsisAltitude < 0 ? Theme.red : nil)
            Row("Apoapsis altitude", Readout.distance(r.apoapsisAltitude))
            Row("Radius · speed", "\(Readout.distance(r.radius)) · \(Readout.speed(r.speed))")
            Row("Flight path angle", String(format: "%+.3f°", r.flightPathAngle.degrees))
            Divider()
            Row("Energy ε", String(format: "%.4f km²/s²", r.energy))
            Row("Angular momentum h", String(format: "%.0f km²/s", r.momentum.length))
            Row("Direction of h", vector(r.momentum.normalizedOrZero, "%+.4f"))
            Row("Eccentricity vector", vector(r.eccentricity, "%+.5f"))
            if sim.ship.reference != .sol {
                Divider()
                let p = GroundTrack.point(sim.ship.local.position, over: Catalog.body(sim.ship.reference), at: sim.time)
                Row("Ground point", String(format: "%.2f°%@  %.2f°%@", abs(p.latitude), p.latitude >= 0 ? "N" : "S", p.longitude <= 180 ? p.longitude : 360 - p.longitude, p.longitude <= 180 ? "E" : "W"))
                Row("Altitude", Readout.distance(p.altitude))
                HStack { Text("Turns shown").font(.system(size: 12)).foregroundStyle(.secondary); Spacer(); Choice(options: [(1.0, "1"), (3.0, "3"), (6.0, "6"), (12.0, "12")], selection: $model.trackTurns) }
            }
            Spacer(minLength: 0)
        }.fillFrame().card()
    }
    private func turn(_ a: Double) -> Double { let d = a.degrees.truncatingRemainder(dividingBy: 360); return d < 0 ? d + 360 : d }
    private func vector(_ v: Vec3, _ f: String) -> String { func tidy(_ x: Double) -> Double { abs(x) < 1e-5 ? 0 : x }; return String(format: "\(f) \(f) \(f)", tidy(v.x), tidy(v.y), tidy(v.z)) }
}
