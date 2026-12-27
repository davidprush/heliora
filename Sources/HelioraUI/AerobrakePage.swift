import CoreGraphics
import Foundation
import HelioraCore
import HelioraMetal
import simd
import SwiftUI

/// Every arrival at a world with air, worked out at once, and the one the crew looks at.
public final class AeroDesk: ObservableObject {
    @Published public var world = BodyID.mars
    /// Speed far from the world in km/s.
    @Published public var excess = 3.0
    /// Height of the pass in km, or nil to stay in the middle of the corridor.
    @Published public var height: Double?
    @Published public internal(set) var result: AerobrakeResult?
    @Published public internal(set) var pass: AerobrakePass?
    @Published var edges: [AerobrakePass] = []
    @Published public internal(set) var way: (count: Int, days: Double, trim: Double)?
    @Published var picture: CGImage?
    @Published var seat = AerobrakeView.Seat.orbit
    @Published public internal(set) var milliseconds = 0.0
    var yaw = 0.0, pitch = 0.0, zoom = 1.0
    /// How far the nose is held above the flow, in degrees.
    static let angle = 40.0

    var solver: any AerobrakeSolver { didSet { milliseconds = 0; last = nil } }
    var engine: String { solver.name }
    private let line = DispatchQueue(label: "heliora.aerobrake", qos: .userInitiated)
    private var isBusy = false, next: Question?, last: AerobrakeRequest?
    init(_ solver: any AerobrakeSolver) { self.solver = solver }

    /// A low round orbit to end in, clear of the air.
    static func goal(_ id: BodyID) -> Double { let b = Catalog.body(id), top = AtmosphereProfile.of(id)?.top ?? 100; return ((top + b.radius * 0.10) / 50).rounded() * 50 }
    static func speeds(_ id: BodyID) -> ClosedRange<Double> { let s = AerobrakeRequest(id, loading: 600, columns: 2, rows: 2).speeds; return s[0]...s[1] }
    static func heights(_ id: BodyID) -> ClosedRange<Double> { let s = AerobrakeRequest(id, loading: 600, columns: 2, rows: 2).heights; return s[0]...s[1] }
    public var corridor: ClosedRange<Double>? { result.flatMap { $0.corridor(row: $0.row(speed: excess)) } }

    private struct Question { var request: AerobrakeRequest, excess: Double, height: Double?, kept: AerobrakeResult? }
    private struct Answer { var result: AerobrakeResult, isNew: Bool, pass: AerobrakePass, edges: [AerobrakePass], way: (count: Int, days: Double, trim: Double)?, picture: CGImage? }
    private static func work(_ solver: any AerobrakeSolver, _ q: Question) -> Answer? {
        guard var r = q.kept ?? (try? solver.solve(q.request)) else { return nil }
        // The first run on the graphics chip includes making the program, so it is timed again.
        if q.kept == nil, solver.usesGPU, r.milliseconds > 40, let again = try? solver.solve(q.request) { r = again }
        let load = q.request.loading, c = r.corridor(row: r.row(speed: q.excess)), span = heights(q.request.body)
        // Outside the corridor's speeds the pass stays at a middling height, so that there is always something to see.
        let h = q.height ?? c.map { ($0.lowerBound + $0.upperBound) / 2 } ?? (span.lowerBound + span.upperBound) / 2
        let pass = AerobrakePass(q.request.body, height: h, excess: q.excess, loading: load)
        let edges = c.map { c in [c.upperBound, c.lowerBound].map { AerobrakePass(q.request.body, height: $0, excess: q.excess, loading: load) } } ?? []
        return Answer(result: r, isNew: q.kept == nil, pass: pass, edges: edges, way: pass.passes(to: goal(q.request.body), loading: load), picture: q.kept == nil ? AerobrakePicture.make(r) : nil)
    }
    private func take(_ a: Answer?) {
        guard let a else { return }
        if a.isNew { result = a.result; picture = a.picture; milliseconds = a.result.milliseconds; last = a.result.request }
        pass = a.pass; edges = a.edges; way = a.way
    }
    /// The whole field is worked out again only when the world or the ship changes. The chosen pass follows the sliders.
    func solve(loading: Double, waits: Bool) {
        let r = AerobrakeRequest(world, loading: (loading / 5).rounded() * 5), q = Question(request: r, excess: excess, height: height, kept: last == r ? result : nil)
        if waits { take(AeroDesk.work(solver, q)); return }
        next = q; run()
    }
    private func run() {
        guard !isBusy, let q = next else { return }
        next = nil; isBusy = true
        let solver = solver
        line.async { [weak self] in
            let a = AeroDesk.work(solver, q)
            DispatchQueue.main.async { guard let self else { return }; self.isBusy = false; if solver === self.solver { self.take(a) }; self.run() }
        }
    }
}

extension AppModel {
    var aeroLoading: Double { Aerodynamics.loading(mass: simulation.specification.dryMass + simulation.ship.propellant, angle: AeroDesk.angle) }
    public func brakeAgain() { aero.solve(loading: aeroLoading, waits: isStill) }
    public func setAerobrake(world: BodyID? = nil, excess: Double? = nil, height: Double?? = .none) {
        if let world, world != aero.world { aero.world = world; aero.height = nil; aero.zoom = 1; aero.yaw = 0; aero.pitch = 0; let s = AeroDesk.speeds(world); aero.excess = aero.excess.clamped(s.lowerBound, min(s.upperBound, world == .mars ? 8 : 3.5)) }
        if let excess { let s = AeroDesk.speeds(aero.world); aero.excess = excess.clamped(s.lowerBound, s.upperBound) }
        if let height { let h = AeroDesk.heights(aero.world); aero.height = height.map { $0.clamped(h.lowerBound, h.upperBound) } }
        brakeAgain()
    }
    public func chooseAerobrakeSeat(_ s: AerobrakeView.Seat) { aero.seat = s; aero.yaw = 0; aero.pitch = 0; aero.zoom = 1 }

    /// Puts the ship on this arrival, a minute above the air. It leans to the side, so that its lift turns the path as little as in the plan.
    public func flyAerobrake() {
        guard let p = aero.pass, p.outcome != .falls else { return }
        let body = Catalog.body(p.body), (px, py) = SceneBuilder.aerobrakePlane(p.body, at: simulation.time), n = px.cross(py)
        var r = p.samples[0].place, v = p.samples[0].velocity
        for _ in 0..<600 { let d = simd_length(r); v += r * (body.mu / (d * d * d)) * 0.1; r -= v * 0.1 }
        var ship = simulation.ship
        let low = p.samples.min { $0.height < $1.height }!, along = (px * low.velocity.x + py * low.velocity.y).normalizedOrZero
        let a = p.lean(x: px, y: py, mass: simulation.specification.dryMass + ship.propellant, at: simulation.time).radians
        ship.reference = p.body; ship.throttle = 0; ship.angularVelocity = .zero
        let place: Vec3 = px * r.x + py * r.y, moving: Vec3 = px * v.x + py * v.y, nose: Vec3 = along * cos(a) + n * sin(a), top: Vec3 = n * cos(a) - along * sin(a)
        ship.local = StateVector(position: place, velocity: moving)
        ship.attitude = .looking(along: nose, up: top)
        returnToFlight()
        simulation.restore(SavedFlight(time: simulation.time, ship: ship, target: p.body == .mars ? .phobos : p.body == .earth ? .moon : p.body == .titan ? .saturn : .earth))
        simulation.issue(.perturbations(settings.forces))
        flightCamera = .flight(.chase); tab = .flight; showsSurface = false
        show("Arriving at \(p.body.name). The air ahead takes \(Readout.speed(p.saved)).")
        refresh()
    }

    func aerobrakeScene(_ size: SIMD2<Float>, _ dt: Double) -> RenderScene? {
        if !isStill { tick(dt); countFrame() }
        guard let p = aero.pass else { return nil }
        var v = AerobrakeView(pass: p, corridor: aero.corridor, goal: AeroDesk.goal(aero.world))
        v.edges = aero.edges; v.seat = aero.seat; v.yaw = aero.yaw; v.pitch = aero.pitch; v.zoom = aero.zoom
        let scene = scenes.aerobrake(v, at: simulation.time, size: size, options: options, clock: isStill ? stillClock : clock)
        publish(scene.labels, to: mapLabels)
        return scene
    }
}

/// The field of arrivals in colour.
enum AerobrakePicture {
    static let past = SIMD3<Double>(0.12, 0.17, 0.30), hot = SIMD3<Double>(0.93, 0.50, 0.16), down = SIMD3<Double>(0.50, 0.10, 0.12)
    /// From a low orbit to one that nearly gets away.
    static func safe(_ x: Double) -> SIMD3<Double> { let a = SIMD3(0.36, 0.95, 0.55), b = SIMD3(0.04, 0.42, 0.52); return a + (b - a) * x.clamped(0, 1) }
    static func color(_ c: SIMD4<Float>, radius: Double) -> SIMD3<Double> {
        switch AerobrakeResult.outcome(c) {
        case .escapes: past
        case .falls: down
        case .captured: AerobrakeResult.isGentle(c) ? safe(log(1 + Double(c.x) / radius) / log(40)) : hot
        }
    }
    static func make(_ r: AerobrakeResult) -> CGImage? {
        let w = r.request.heights.count, h = r.request.speeds.count, radius = Catalog.body(r.request.body).radius
        var bytes = [UInt8](repeating: 255, count: w * h * 4)
        for j in 0..<h { for i in 0..<w {
            let q = color(r.cell(i, h - 1 - j), radius: radius), k = (j * w + i) * 4
            for n in 0..<3 { bytes[k + n] = UInt8((q[n] * 255).clamped(0, 255)) }
        } }
        guard let data = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

/// Seats over the 3D view.
struct AerobrakeSeats: View {
    @ObservedObject var model: AppModel
    @ObservedObject var desk: AeroDesk
    var body: some View {
        HStack(spacing: 5) { ForEach(AerobrakeView.Seat.allCases, id: \.self) { s in SceneChip(s.title, on: desk.seat == s) { model.chooseAerobrakeSeat(s) } } }.hudCard(padding: 7)
    }
}
/// Draws the 3D view anew when the pass changes, in still pictures too.
struct AerobrakeWorld: View {
    @ObservedObject var model: AppModel
    @ObservedObject var desk: AeroDesk
    var body: some View { SceneView(model: model, kind: .aero) }
}

/// Height of the pass against arrival speed, coloured by how the arrival ends.
struct AerobrakeMap: View {
    @ObservedObject var model: AppModel
    @ObservedObject var desk: AeroDesk
    private let left = 34.0, foot = 30.0
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text("Arrivals at \(desk.world.name)").font(.system(size: 15, weight: .semibold)).fontWidth(.expanded).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 4)
                key("Captured", AerobrakePicture.safe(0.2)); key("Too hot or rough", AerobrakePicture.hot); key("Comes down", AerobrakePicture.down); key("Flies past", AerobrakePicture.past)
            }
            GeometryReader { g in
                let w = g.size.width - left, h = g.size.height - foot
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 5).fill(Color(red: 0.03, green: 0.05, blue: 0.10)).frame(width: w, height: h).offset(x: left)
                    if let i = desk.picture { Image(decorative: i, scale: 1).resizable().interpolation(.high).frame(width: w, height: h).clipShape(RoundedRectangle(cornerRadius: 5)).offset(x: left) }
                    if let r = desk.result { Canvas { c, size in axes(c, r.request, w, h) } }
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                    guard let r = desk.result?.request else { return }
                    let x = ((v.location.x - left) / w).clamped(0, 1), y = (1 - v.location.y / h).clamped(0, 1)
                    model.setAerobrake(excess: r.speeds[0] + (r.speeds.last! - r.speeds[0]) * y, height: .some(r.heights[0] + (r.heights.last! - r.heights[0]) * x))
                })
            }.accessibilityLabel("Map of arrivals")
        }.card()
    }
    private func key(_ name: String, _ c: SIMD3<Double>) -> some View {
        HStack(spacing: 5) { RoundedRectangle(cornerRadius: 2.5).fill(Color(red: c.x, green: c.y, blue: c.z)).frame(width: 11, height: 11); Text(name).font(.system(size: 11)).foregroundStyle(.secondary) }.fixedSize()
    }
    private func axes(_ c: GraphicsContext, _ r: AerobrakeRequest, _ w: Double, _ h: Double) {
        let h0 = r.heights[0], h1 = r.heights.last!, s0 = r.speeds[0], s1 = r.speeds.last!
        func x(_ v: Double) -> Double { left + (v - h0) / (h1 - h0) * w }
        func y(_ v: Double) -> Double { h - (v - s0) / (s1 - s0) * h }
        let step = h1 - h0 > 120 ? 40.0 : h1 - h0 > 70 ? 15 : 10
        for v in stride(from: (h0 / step).rounded(.up) * step, through: h1, by: step) where x(v) < left + w - 34 {
            c.stroke(Path { $0.move(to: CGPoint(x: x(v), y: 0)); $0.addLine(to: CGPoint(x: x(v), y: h)) }, with: .color(.white.opacity(0.12)), lineWidth: 0.7)
            c.draw(Text("\(Int(v))").font(.system(size: 10)).foregroundStyle(.secondary), at: CGPoint(x: x(v), y: h + 9))
        }
        for v in stride(from: s0.rounded(.up), through: s1, by: s1 > 6 ? 2 : 1) {
            c.stroke(Path { $0.move(to: CGPoint(x: left, y: y(v))); $0.addLine(to: CGPoint(x: left + w, y: y(v))) }, with: .color(.white.opacity(0.12)), lineWidth: 0.7)
            c.draw(Text("\(Int(v))").font(.system(size: 10)).foregroundStyle(.secondary), at: CGPoint(x: left - 9, y: min(max(y(v), 6), h - 6)))
        }
        c.draw(Text("Height of the pass without air, km").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.secondary), at: CGPoint(x: left + w / 2, y: h + 23))
        var side = c; side.translateBy(x: 7, y: h / 2); side.rotate(by: .degrees(-90)); side.draw(Text("Arrival speed, km/s").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.secondary), at: .zero)
        guard let p = desk.pass else { return }
        let q = CGPoint(x: x(p.height), y: y(p.excess))
        c.stroke(Path { $0.move(to: CGPoint(x: left, y: q.y)); $0.addLine(to: CGPoint(x: left + w, y: q.y)) }, with: .color(.white.opacity(0.55)), lineWidth: 1)
        if let k = desk.corridor {
            // The corridor at this speed as a bracket.
            var b = Path(); for e in [k.lowerBound, k.upperBound] { b.move(to: CGPoint(x: x(e), y: q.y - 9)); b.addLine(to: CGPoint(x: x(e), y: q.y + 9)) }
            c.stroke(b, with: .color(.black.opacity(0.6)), lineWidth: 4); c.stroke(b, with: .color(.white), lineWidth: 2)
        }
        let dot = Path(ellipseIn: CGRect(x: q.x - 5, y: q.y - 5, width: 10, height: 10))
        c.fill(dot, with: .color(Color(red: 1, green: 0.78, blue: 0.40))); c.stroke(dot, with: .color(.black.opacity(0.75)), lineWidth: 1.6)
    }
}

/// Heating, air load and braking along the pass.
struct AerobrakeProfile: View {
    let pass: AerobrakePass
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Caption("Along the pass", gold: true)
            Canvas { c, size in
                let s = pass.samples, end = max(s.last!.time, 1), h = size.height - 14, w = size.width
                c.fill(Path(roundedRect: CGRect(x: 0, y: 0, width: w, height: h), cornerRadius: 5), with: .color(.primary.opacity(0.05)))
                func curve(_ v: (AerobrakePass.Sample) -> Double, _ most: Double, _ color: Color, fills: Bool = false) {
                    var p = Path(); let step = max(1, s.count / 300)
                    for i in stride(from: 0, to: s.count, by: step) { let q = CGPoint(x: s[i].time / end * w, y: h - 3 - v(s[i]) / max(most, 1e-9) * (h - 9)); if i == 0 { p.move(to: q) } else { p.addLine(to: q) } }
                    if fills { var f = p; f.addLine(to: CGPoint(x: w, y: h)); f.addLine(to: CGPoint(x: 0, y: h)); f.closeSubpath(); c.fill(f, with: .color(color.opacity(0.18))) }
                    c.stroke(p, with: .color(color), lineWidth: 1.8)
                }
                curve(\.heating, pass.peakHeating, Theme.red, fills: true); curve(\.pressure, pass.peakPressure, Theme.ice); curve(\.height, s[0].height, .secondary)
                c.draw(Text("0 s").font(.system(size: 10)).foregroundStyle(.secondary), at: CGPoint(x: 0, y: h + 8), anchor: .leading); c.draw(Text(Readout.duration(end)).font(.system(size: 10)).foregroundStyle(.secondary), at: CGPoint(x: w, y: h + 8), anchor: .trailing)
            }
            VStack(alignment: .leading, spacing: 4) { line("Heating, most \(String(format: "%.2f MW/m²", pass.peakHeating))", Theme.red); line("Air load Q, most \(String(format: "%.1f kPa", pass.peakPressure))", Theme.ice); line("Height, from \(Int(pass.samples[0].height.rounded())) km", .secondary) }
        }.card()
    }
    private func line(_ text: String, _ c: Color) -> some View { HStack(spacing: 6) { Capsule().fill(c).frame(width: 14, height: 3); Text(text).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8) } }
}

struct AerobrakeCard: View {
    @ObservedObject var model: AppModel
    @ObservedObject var desk: AeroDesk
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Caption("Aerobraking pass")
            Choice(options: AerobrakeRequest.worlds.map { ($0, $0.name) }, selection: Binding(get: { desk.world }, set: { model.setAerobrake(world: $0) }), stretch: true)
            slider("Arrival speed far away", String(format: "%.2f km/s", desk.excess), desk.excess, AeroDesk.speeds(desk.world)) { model.setAerobrake(excess: $0) }
            slider("Height of the pass", String(format: "%.1f km", desk.pass?.height ?? 0), desk.pass?.height ?? 0, AeroDesk.heights(desk.world)) { model.setAerobrake(height: .some($0)) }
            HStack { Row("Capture band", desk.corridor.map { String(format: "%.0f to %.0f km", $0.lowerBound, $0.upperBound) } ?? "Closed", tint: desk.corridor == nil ? Theme.red : Theme.greenText(scheme)); if desk.height != nil { SceneChip("Middle", icon: "arrow.left.and.right") { model.setAerobrake(height: .some(nil)) } } }
            Divider()
            if let p = desk.pass {
                let gentle = p.peakPressure < Aerodynamics.pressureLimit && p.peakHeating < Aerodynamics.heatLimit
                Text(verdict(p, gentle)).font(.system(size: 13, weight: .semibold)).foregroundStyle(p.outcome == .captured && gentle ? Theme.greenText(scheme) : p.outcome == .escapes ? Theme.goldText(scheme) : Theme.red).fixedSize(horizontal: false, vertical: true)
                Row("Lowest point (Pe)", String(format: "%.1f km", max(p.lowest, 0)))
                Row("High point after it (Ap)", p.outcome == .captured ? Readout.distance(p.high - Catalog.body(p.body).radius) : "—")
                Row("Speed taken by the air", Readout.speed(p.saved))
                Row("Air load Q · braking", String(format: "%.1f kPa · %.1f g", p.peakPressure, p.peakBraking), tint: p.peakPressure > Aerodynamics.pressureLimit ? Theme.red : nil)
                Row("Heating", String(format: "%.2f MW/m²", p.peakHeating), tint: p.peakHeating > Aerodynamics.heatLimit ? Theme.red : nil)
                Row("Time in the air", Readout.duration(p.seconds))
                Divider()
                Caption("Down to \(Int(AeroDesk.goal(desk.world))) km, half the height a pass", gold: true)
                if let w = desk.way { Row("Passes", "\(w.count)"); Row("Time · burns", "\(Readout.duration(w.days * Astro.day)) · \(Readout.speed(w.trim))") } else { Text("No orbit to lower.").font(.system(size: 11.5)).foregroundStyle(.secondary) }
            }
            Divider()
            VStack(spacing: 3) { SmallRow("Solver", desk.engine); SmallRow("Arrivals worked out", (desk.result?.request.evaluations ?? 0).formatted()); SmallRow("Time", String(format: "%.2f ms", desk.milliseconds)) }
            Spacer(minLength: 0)
            ActionButton("Fly this pass", icon: "paperplane.fill", primary: true) { model.flyAerobrake() }.disabled(desk.pass == nil || desk.pass?.outcome == .falls)
        }.fillFrame().card()
    }
    private func verdict(_ p: AerobrakePass, _ gentle: Bool) -> String {
        switch p.outcome {
        case .escapes: "Too high. The ship slows but flies past."
        case .falls: "Too low. The ship comes down."
        case .captured: gentle ? "Captured into orbit without a burn" : p.peakHeating > Aerodynamics.heatLimit ? "Captured, but too hot for the hull" : "Captured, but the air load is too high"
        }
    }
    private func slider(_ name: String, _ text: String, _ value: Double, _ range: ClosedRange<Double>, _ set: @escaping (Double) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack { Text(name).font(.system(size: 12.5)); Spacer(); Text(text).font(.system(size: 12.5, weight: .semibold)).monospacedDigit() }
            if model.isStill { StillSlider(value: ((value - range.lowerBound) / (range.upperBound - range.lowerBound)).clamped(0, 1)) } else { Slider(value: Binding(get: { value.clamped(range.lowerBound, range.upperBound) }, set: set), in: range).controlSize(.small).accessibilityLabel(name) }
        }
    }
}
