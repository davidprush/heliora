import CoreGraphics
import Foundation
import HelioraCore
import HelioraMetal
import HelioraMLX
import SwiftUI

/// Two or three worlds that a live sweep can search.
public struct SweepRoute: Hashable, Identifiable, Sendable {
    public var bodies: [BodyID]
    public var id: String { bodies.map(\.rawValue).joined(separator: "-") }
    public var title: String { bodies.map(\.name).joined(separator: " → ") }
    /// Good first length of the launch window in days.
    var span: Double { bodies.count > 2 ? 900 : 620 }
    public static let all = [SweepRoute(bodies: [.earth, .mars]), SweepRoute(bodies: [.earth, .venus]), SweepRoute(bodies: [.earth, .jupiter]), SweepRoute(bodies: [.earth, .saturn]), SweepRoute(bodies: [.mars, .earth])]
        + GravityAssist.routes.filter { $0.bodies.count == 3 }.map { SweepRoute(bodies: $0.bodies) }
    /// The routes of the showcase scene.
    static let featured = [all[0], SweepRoute(bodies: [.earth, .venus, .mars]), SweepRoute(bodies: [.earth, .mars, .jupiter])]
}

/// Searches a whole launch window again whenever its dates change, and keeps the best trip.
public final class SweepDesk: ObservableObject {
    @Published public var route = SweepRoute.all[0]
    /// Start of the window in days from now, and its length.
    @Published public var wait = 0.0
    @Published public var span = SweepRoute.all[0].span
    @Published public internal(set) var result: SweepResult?
    @Published var chop: Porkchop?
    @Published var picture: CGImage?
    /// The chosen point, or nil to follow the best trip.
    @Published var pick: SIMD2<Double>?
    @Published public internal(set) var plan: VoyagePlan?
    @Published var budget: VoyageBudget?
    /// Time of one sweep, eased a little, and what ran it.
    @Published public internal(set) var milliseconds = 0.0
    @Published public internal(set) var engine = ""
    @Published public internal(set) var runs = 0
    /// Draws the plot too. Measurements of the scene alone leave it out.
    public var drawsPlot = true
    /// Shows each answer one frame later, as the live app does, but never leaves a frame out. For measurements.
    public var runsAhead = false

    var solver: any TrajectorySweeper { didSet { engine = solver.name; milliseconds = 0; runs = 0 } }
    private let line = DispatchQueue(label: "heliora.sweep", qos: .userInitiated)
    private var isBusy = false, next: (SweepRequest, Double)?, last: SweepRequest?

    init(_ solver: any TrajectorySweeper) { self.solver = solver; engine = solver.name }

    public var evaluations: Int { result?.request.evaluations ?? 0 }
    public var perSecond: Double { milliseconds > 0 ? Double(evaluations) / milliseconds * 1000 : 0 }

    func request(from now: SimulationTime, parking: Double?) -> SweepRequest {
        SweepRequest(from: route.bodies[0], via: route.bodies.count > 2 ? route.bodies[1] : nil, to: route.bodies.last!, start: now + wait * Astro.day, span: span * Astro.day, parking: parking)
    }

    private struct Answer { var result: SweepResult, chop: Porkchop?, picture: CGImage?, plan: VoyagePlan?, budget: VoyageBudget?, ms: Double, serial: Int }
    private static func work(_ solver: any TrajectorySweeper, _ r: SweepRequest, draws: Bool, pick: SIMD2<Double>?, parking: Double?) -> Answer? {
        guard let s = try? solver.sweep(r) else { return nil }
        let chop = draws ? s.plot : nil, wide = r.departures.count - 1, high = r.arrivals.count - 1
        // Single precision finds the place. Double precision then works out the trip there.
        let plan = pick.flatMap { s.plan(column: Int(($0.x * Double(wide)).rounded()), row: Int(($0.y * Double(high)).rounded())) } ?? (pick == nil ? s.best.flatMap { s.plan(column: $0.column, row: $0.row) } : nil)
        return Answer(result: s, chop: chop, picture: chop.flatMap { PorkchopPicture.make($0, .total, width: 288, height: 240) }, plan: plan, budget: plan?.budget(parking: parking), ms: s.milliseconds, serial: 0)
    }
    private func take(_ a: Answer?, _ r: SweepRequest) {
        last = r
        guard let a else { return }
        result = a.result; plan = a.plan; budget = a.budget; runs += 1
        if drawsPlot { chop = a.chop; picture = a.picture }
        milliseconds = milliseconds == 0 || runs < 4 ? a.ms : milliseconds * 0.9 + a.ms * 0.1
    }

    /// Sweeps the window again. With waits the answer is there on return; otherwise the newest dates always win.
    func solve(from now: SimulationTime, parking: Double? = nil, waits: Bool) {
        let r = request(from: now, parking: parking)
        if runsAhead, waits { ahead(r, parking); return }
        if waits { take(SweepDesk.work(solver, r, draws: drawsPlot, pick: pick, parking: parking), r); return }
        next = (r, parking ?? 0)
        run()
    }
    private final class Box: @unchecked Sendable { var answer: Answer?; let done = DispatchSemaphore(value: 0) }
    private var early: (box: Box, request: SweepRequest)?
    /// Takes the answer to the last dates and starts on the new ones, while the picture is drawn.
    private func ahead(_ r: SweepRequest, _ parking: Double?) {
        if let e = early { e.box.done.wait(); take(e.box.answer, e.request) }
        let b = Box(), solver = solver, pick = pick, draws = drawsPlot; early = (b, r)
        line.async { b.answer = SweepDesk.work(solver, r, draws: draws, pick: pick, parking: parking); b.done.signal() }
    }
    private func run() {
        guard !isBusy, let (r, p) = next else { return }
        next = nil; isBusy = true
        let solver = solver, pick = pick, draws = drawsPlot, parking = p > 0 ? p : nil
        line.async { [weak self] in
            let a = SweepDesk.work(solver, r, draws: draws, pick: pick, parking: parking)
            DispatchQueue.main.async {
                guard let self else { return }
                self.isBusy = false
                if solver === self.solver { self.take(a, r) }
                self.run()
            }
        }
    }
}

extension AppModel {
    /// Works the window out again for the crew's own flight.
    public func sweepAgain() { sweep.solve(from: simulation.time, parking: simulation.ship.reference == sweep.route.bodies[0] && simulation.orbit.isBound ? simulation.ship.local.position.length : nil, waits: isStill) }
    public func setSweep(route r: SweepRoute) { sweep.route = r; sweep.span = r.span; sweep.pick = nil; sweepAgain(); frameTrip() }
    public func setSweep(wait: Double? = nil, span: Double? = nil) { if let wait { sweep.wait = wait }; if let span { sweep.span = span }; sweepAgain() }
    func pickSweep(_ p: SIMD2<Double>?) { sweep.pick = p.map { SIMD2($0.x.clamped(0, 1), $0.y.clamped(0, 1)) }; sweepAgain() }

    /// Moves the window of the showcase scene to and fro, and searches it anew in every frame.
    func advanceSweep(_ dt: Double) {
        run.skimTime += dt
        sweep.wait = 390 * (1 - cos(run.skimTime * 2 * .pi / 48))
        stage.setTime(ExplorationPreset.transferSweep.date + sweep.wait * Astro.day)
        sweep.solve(from: ExplorationPreset.transferSweep.date, waits: isStill)
    }
}

/// What the sweep took, and on what.
struct SweepSpeed: View {
    @ObservedObject var desk: SweepDesk
    var body: some View {
        VStack(spacing: 3) {
            SmallRow("Solver", desk.engine)
            SmallRow("Date combinations", desk.evaluations.formatted())
            SmallRow("Time of one sweep", String(format: "%.2f ms", desk.milliseconds))
            SmallRow("Rate", desk.perSecond >= 1e9 ? String(format: "%.2f billion a second", desk.perSecond / 1e9) : String(format: "%.0f million a second", desk.perSecond / 1e6))
        }
    }
}

/// The small plot of the showcase scene.
struct SweepCard: View {
    @ObservedObject var desk: SweepDesk
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Caption("Launch window", gold: true)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 5).fill(Color(red: 0.03, green: 0.05, blue: 0.10))
                if let i = desk.picture { Image(decorative: i, scale: 1).resizable().interpolation(.high).clipShape(RoundedRectangle(cornerRadius: 5)) }
                if let c = desk.chop, let p = desk.plan { GeometryReader { g in
                    let q = c.place(of: p)
                    Circle().strokeBorder(.white, lineWidth: 2).frame(width: 12, height: 12).shadow(color: .black, radius: 2).position(x: q.x * g.size.width, y: (1 - q.y) * g.size.height)
                } }
            }.frame(height: 168)
            HStack { Text(desk.chop.map { Readout.date($0.departures.first!) } ?? ""); Spacer(); Text("departure"); Spacer(); Text(desk.chop.map { Readout.date($0.departures.last!) } ?? "") }.font(.system(size: 10)).foregroundStyle(.secondary)
            if let p = desk.plan {
                VStack(spacing: 3) {
                    SmallRow("Best departure", Readout.date(p.departure))
                    SmallRow("Arrival", Readout.date(p.arrival))
                    SmallRow("Flight time", Readout.duration(p.duration))
                    if let b = desk.budget { SmallRow("Total Δv", Readout.speed(b.total)) }
                }
            } else { Text("No trip fits this window.").font(.system(size: 11.5)).foregroundStyle(.secondary) }
            Divider()
            SweepSpeed(desk: desk)
        }
    }
}

/// The planner page: the plot follows the sliders while they move.
struct SweepPage: View {
    @ObservedObject var model: AppModel
    @ObservedObject var desk: SweepDesk
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(desk.route.title).font(.system(size: 16, weight: .semibold)).fontWidth(.expanded)
                Spacer()
                Text("\(desk.evaluations.formatted()) date combinations in \(String(format: "%.2f", desk.milliseconds)) ms").font(.system(size: 12.5, weight: .semibold)).monospacedDigit().foregroundStyle(.secondary)
            }
            PorkchopPlot(chop: desk.chop, picture: desk.picture, metric: .total, mark: desk.chop.flatMap { c in desk.plan.map { let q = c.place(of: $0); return SIMD2(q.x, q.y) } }, isWorking: desk.result == nil) { model.pickSweep($0) }
        }.card()
    }
}

struct SweepPageCard: View {
    @ObservedObject var model: AppModel
    @ObservedObject var desk: SweepDesk
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Caption("Live sweep")
            Menu { ForEach(SweepRoute.all) { r in Button(r.title) { model.setSweep(route: r) } } } label: {
                HStack { Text(desk.route.title).lineLimit(1); Spacer(); Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .bold)) }.font(.system(size: 13, weight: .semibold)).padding(.horizontal, 10).padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.07))).contentShape(RoundedRectangle(cornerRadius: 8))
            }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            slider("Window opens in", desk.wait, 0...1500) { model.setSweep(wait: $0) }
            slider("Window length", desk.span, 120...1600) { model.setSweep(span: $0) }
            Choice(options: [(ComputePreference.automatic, "Automatic"), (.gpu, "MLX GPU"), (.cpu, "Swift CPU")], selection: Binding(get: { model.settings.graphics.compute }, set: { model.settings.graphics.compute = $0; model.sweepAgain() }), stretch: true)
            SweepSpeed(desk: desk)
            Divider()
            HStack { Caption(desk.pick == nil ? "Best trip" : "Chosen trip", gold: true); Spacer(); if desk.pick != nil { SceneChip("Follow the best", icon: "smallcircle.filled.circle") { model.pickSweep(nil) } } }
            if let p = desk.plan {
                Row("Departure", Readout.date(p.departure))
                if p.times.count > 2 { Row("Pass at \(p.bodies[1].name)", Readout.date(p.times[1])) }
                Row("Arrival", Readout.date(p.arrival))
                Row("Flight time", Readout.duration(p.duration))
                if let b = desk.budget {
                    Row("Launch energy C3", String(format: "%.2f km²/s²", b.c3))
                    Row("Total Δv", Readout.speed(b.total), tint: b.total > model.simulation.deltaVRemaining ? Theme.red : nil)
                }
            } else { Text("No trip fits here. Move the window or click another place.").font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            Spacer(minLength: 0)
            FlyButtons(model: model, title: "Fly this trip", plan: desk.budget == nil ? nil : desk.plan)
        }.fillFrame().card()
    }
    private func slider(_ name: String, _ value: Double, _ range: ClosedRange<Double>, _ set: @escaping (Double) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack { Text(name).font(.system(size: 12.5)); Spacer(); Text("\(Int(value.rounded())) days").font(.system(size: 12.5, weight: .semibold)).monospacedDigit() }
            if model.isStill { StillSlider(value: (value - range.lowerBound) / (range.upperBound - range.lowerBound)) } else { Slider(value: Binding(get: { value }, set: set), in: range).controlSize(.small).accessibilityLabel(name) }
        }
    }
}
