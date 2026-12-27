import CoreGraphics
import Foundation
import HelioraCore
import HelioraMetal
import simd

/// Pages of the Maneuver Planner.
public enum PlannerMode: String, CaseIterable, Identifiable {
    case transfer, burn, porkchop, sweep, assist, multiHop, aerobrake, compare, orbit
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .transfer: "Transfer"
        case .burn: "Burn Handles"
        case .porkchop: "Porkchop Plot"
        case .sweep: "Live Sweep"
        case .assist: "Gravity Assist"
        case .multiHop: "Multi-Hop"
        case .aerobrake: "Aerobrake"
        case .compare: "Hohmann vs Torch"
        case .orbit: "Orbit & Track"
        }
    }
    var icon: String {
        switch self {
        case .transfer: "arrow.triangle.swap"
        case .burn: "arrow.up.and.down.and.arrow.left.and.right"
        case .porkchop: "chart.dots.scatter"
        case .sweep: "cpu"
        case .assist: "arrow.triangle.turn.up.right.circle"
        case .multiHop: "point.3.connected.trianglepath.dotted"
        case .aerobrake: "wind"
        case .compare: "scalemass"
        case .orbit: "globe.americas"
        }
    }
    /// Pages that look at the ship's own orbit instead of the whole system.
    var isMap: Bool { self == .burn || self == .orbit }
}
enum PorkchopMetric: String, CaseIterable { case c3, total; var title: String { self == .c3 ? "Launch energy C3" : "Total Δv" } }

/// Inputs and results of the voyage planners.
struct VoyageDesk {
    var origin = BodyID.earth, destination = BodyID.mars
    var metric = PorkchopMetric.total
    var chop: Porkchop?, picture: CGImage?
    /// The chosen point in 0...1: departure to the right, arrival upwards.
    var pick: SIMD2<Double>?
    var plan: VoyagePlan?, budget: VoyageBudget?
    var route = 0
    var tours: [String: GravityAssist.Solution] = [:]
    var comparison: TripComparison?
    var isWorking = false
    var message: String?
    fileprivate var request = 0
}

extension AppModel {
    // MARK: Pages

    public func open(_ mode: PlannerMode) {
        plannerMode = mode
        scenes.groundTrackTurns = 0
        switch mode {
        case .transfer: break
        case .burn, .orbit: faceBurn()
        case .porkchop: if desk.chop == nil || desk.chop?.origin != desk.origin || desk.chop?.destination != desk.destination { solvePorkchop() } else if let p = desk.pick { pickTransfer(p) }; frameTrip()
        case .sweep: sweepAgain(); frameTrip()
        case .assist: solveTour(); frameTrip()
        case .multiHop: solveMultiHop()
        case .aerobrake: brakeAgain()
        case .compare: solveComparison(); frameTrip()
        }
    }
    /// Turns the map so that the burn, or the ship, faces the crew.
    public func faceBurn() {
        mapCamera = scenes.mapRig(for: simulation)
        if plannerMode == .orbit { mapCamera.distance = min(mapCamera.distance, 270) }
    }
    /// Shows the whole trip in the orrery.
    func frameTrip() {
        let bodies = plannerMode == .sweep ? sweep.route.bodies : plannerMode == .assist ? GravityAssist.routes[desk.route].bodies : [desk.origin, desk.destination]
        let far = bodies.map { SceneBuilder.orreryPoint([Catalog.body($0).semiMajorAxis, 0, 0]).length }.max() ?? 12
        focus = .sol
        orreryCamera = CameraRig(preset: .orbit, yaw: orreryCamera.yaw, pitch: 1.02, distance: (far * (plannerMode == .sweep && sweep.route.isTour ? 5.4 : [.porkchop, .sweep].contains(plannerMode) ? 7.2 : 6.0)).clamped(40, 340), fieldOfView: 24)
    }
    /// The trip that the orrery draws on this page.
    var shownVoyage: VoyagePlan? {
        guard tab == .planner else { return nil }
        switch plannerMode {
        case .porkchop: return desk.plan
        case .sweep: return sweep.plan
        case .assist: return tour?.plan
        case .compare: return desk.comparison?.hohmannPlan
        default: return nil
        }
    }
    var tour: GravityAssist.Solution? { desk.tours[GravityAssist.routes[desk.route].id] }
    /// Height of the ship's orbit where it starts, when it is there.
    private func parking(_ id: BodyID) -> Double? { simulation.ship.reference == id && simulation.orbit.isBound ? simulation.ship.local.position.length : nil }

    /// Drops an answer that is still being worked out.
    private func refuse(_ why: String) { desk.request += 1; desk.isWorking = false; desk.message = why }
    private func work<T: Sendable>(_ make: @escaping @Sendable () -> T, then accept: @escaping (AppModel, T) -> Void) {
        desk.request += 1; desk.isWorking = true; desk.message = nil
        let request = desk.request
        if isStill { let r = make(); desk.isWorking = false; accept(self, r); return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let r = make()
            DispatchQueue.main.async { guard let self, self.desk.request == request else { return }; self.desk.isWorking = false; accept(self, r) }
        }
    }

    /// The trip on the page that can be flown now.
    public var chosenVoyage: VoyagePlan? { desk.isWorking ? nil : shownVoyage }

    // MARK: Porkchop plot

    public func choosePorkchop(from a: BodyID, to b: BodyID) { desk.origin = a; desk.destination = b; if plannerMode == .compare { solveComparison() } else { solvePorkchop() }; frameTrip() }
    func solvePorkchop() {
        desk.chop = nil; desk.picture = nil; desk.pick = nil; desk.plan = nil; desk.budget = nil
        guard desk.origin != desk.destination else { refuse("Choose two different bodies."); return }
        let a = desk.origin, b = desk.destination, now = simulation.time, r = parking(a), metric = desk.metric
        work({ () -> (Porkchop, CGImage?) in let p = Porkchop.window(from: a, to: b, after: now, parking: r); return (p, PorkchopPicture.make(p, metric)) }) { m, r in
            m.desk.chop = r.0; m.desk.picture = r.1
            if r.0.best == nil { m.desk.message = "No window was found." } else { m.pickCheapest() }
        }
    }
    func setMetric(_ x: PorkchopMetric) { desk.metric = x; if let c = desk.chop { desk.picture = PorkchopPicture.make(c, x) } }
    /// Works out the transfer at a point of the plot.
    public func pickTransfer(_ p: SIMD2<Double>) {
        guard let c = desk.chop else { return }
        let q = SIMD2(p.x.clamped(0, 1), p.y.clamped(0, 1))
        desk.pick = q
        desk.plan = c.plan(x: q.x, y: q.y); desk.budget = desk.plan?.budget(parking: parking(c.origin))
        desk.message = desk.budget == nil ? "No transfer fits these dates." : nil
    }
    public func pickCheapest() { if let c = desk.chop, let p = c.bestPlan { let at = c.place(of: p); pickTransfer(SIMD2(at.x, at.y)) } }

    // MARK: Assists and comparison

    public func chooseRoute(_ i: Int) { desk.route = i; solveTour(); frameTrip() }
    func solveTour() {
        let route = GravityAssist.routes[desk.route]
        if let t = desk.tours[route.id], t.plan.departure > simulation.time { return }
        desk.tours[route.id] = nil
        let now = simulation.time, r = parking(route.bodies[0])
        work({ GravityAssist.best(route, after: now, parking: r) }) { m, s in m.desk.tours[route.id] = s; if s == nil { m.desk.message = "No launch date was found for this route." } }
    }
    func solveComparison() {
        desk.comparison = nil
        guard desk.origin != desk.destination else { refuse("Choose two different bodies."); return }
        let a = desk.origin, b = desk.destination, now = simulation.time, ship = simulation.specification, propellant = max(simulation.ship.propellant, 1000), r = parking(a)
        work({ TripComparison(from: a, to: b, after: now, ship: ship, propellant: propellant, parking: r) }) { m, c in m.desk.comparison = c; if c == nil { m.desk.message = "These two cannot be compared." } }
    }

    // MARK: Flying

    /// Hands a trip to the flight computer. The wait before the departure can be passed over.
    @discardableResult public func fly(_ plan: VoyagePlan, skipWait: Bool = true) -> Bool {
        if deck != .flight { deck = .flight; keepAwake() }
        guard order(.fly(plan, skipWait: skipWait)) else { return false }
        order(.target(plan.destination))
        sound.play(.click); tab = .flight; flightCamera = .flight(.chase)
        return true
    }
    @discardableResult public func flyPorkchop(skipWait: Bool = true) -> Bool { desk.plan.map { fly($0, skipWait: skipWait) } ?? false }
    @discardableResult public func flyTour(skipWait: Bool = true) -> Bool { tour.map { fly($0.plan, skipWait: skipWait) } ?? false }
    func flyTorch() {
        guard let c = desk.comparison else { return }
        guard simulation.ship.reference == c.origin else { show(StagingError.elsewhere(simulation.ship.reference).description); return }
        beginTransfer(c.destination); tab = .flight
    }

    // MARK: Burn handles

    /// Puts a burn on the board and shows it on the sliders.
    public func setNode(_ n: ManeuverNode?) {
        guard order(.plan(n)) else { return }
        planner.prograde = n?.prograde ?? 0; planner.normal = n?.normal ?? 0; planner.radial = n?.radial ?? 0
        if let n { planner.delay = n.time - simulation.time }
    }
    public func addNode() {
        let wait = simulation.orbit.isBound ? min(simulation.orbit.period / 4, 86400) : 3600
        setNode(ManeuverNode(time: simulation.time + wait, prograde: 0, normal: 0, radial: 0)); faceBurn(); sound.play(.click)
    }
    /// One press of a step button, as a share of the orbital speed.
    func step(_ h: NodeHandle, _ by: Double) { if let n = simulation.node { setNode(h.pull(n, by: by)) } }

    /// The handle under the pointer, for a view of the given shape.
    func handle(at p: SIMD2<Double>, aspect: Double) -> NodeHandle? {
        screenHandles.map { ($0.handle, simd_length(SIMD2(($0.point.x - p.x) * aspect, $0.point.y - p.y))) }.filter { $0.1 < 0.030 }.min { $0.1 < $1.1 }?.0
    }
    @discardableResult public func grab(_ p: SIMD2<Double>, aspect: Double) -> Bool {
        guard simulation.node != nil, !simulation.executeNodeArmed, let h = handle(at: p, aspect: aspect) else { scenes.activeHandle = nil; return false }
        scenes.activeHandle = h; heldHandle = h
        return true
    }
    /// Moves the held handle. Distances are shares of the view height; one arrow length is a tenth of the orbital speed.
    public func pull(_ d: SIMD2<Double>, fine: Bool = false) {
        guard let h = heldHandle, let n = simulation.node, let grip = screenHandles.first(where: { $0.handle == h }) else { return }
        let k = fine ? 0.1 : 1.0
        if h == .time {
            guard let pose = mapPose else { return }
            // Follow the orbit on the screen.
            let body = simulation.ephemeris[simulation.ship.reference].position - pose.position, slice = simulation.orbit.isBound ? simulation.orbit.period / 400 : 600, here = simulation.stateAtNode(n).position
            var later = n; later.time = later.time + slice
            guard let a = pose.project(body + here, aspect: mapAspect), let b = pose.project(body + simulation.stateAtNode(later).position, aspect: mapAspect) else { return }
            let along = SIMD2((b.x - a.x) * mapAspect, b.y - a.y), l = max(simd_length_squared(along), 1e-6)
            setNode(NodeHandle.time.pull(n, by: max(30 - (n.time - simulation.time), (simd_dot(d, along) / l * slice).clamped(-slice * 20, slice * 20) * k)))
        } else {
            let speed = simulation.stateAtNode(n).velocity.length * 0.1, l = max(simd_length_squared(grip.along), 0.0016)
            setNode(h.pull(n, by: simd_dot(d, grip.along) / l * speed * k))
        }
    }
    public func release() { heldHandle = nil }
    public func hover(_ p: SIMD2<Double>, aspect: Double) { if heldHandle == nil { scenes.activeHandle = simulation.node == nil ? nil : handle(at: p, aspect: aspect) } }

    /// The ship's orbit as a map, with the burn or the ground track.
    func mapScene(_ size: SIMD2<Float>, _ dt: Double) -> RenderScene? {
        if !isStill { tick(dt); countFrame() }
        scenes.groundTrackTurns = plannerMode == .orbit ? trackTurns : 0
        defer { scenes.groundTrackTurns = 0 }
        let scene = scenes.flight(simulation, rig: mapCamera, size: size, options: options, clock: isStill ? stillClock : clock)
        keepHandles(scene, size)
        publish(scene.labels, to: mapLabels)
        return scene
    }
    func keepHandles(_ scene: RenderScene, _ size: SIMD2<Float>) { screenHandles = scene.screenHandles; mapPose = scene.pose; mapAspect = Double(size.x / size.y) }
    public var forecast: NodeForecast? { scenes.forecast(for: simulation) }

    /// Report of the last voyage, until the crew closes it or a new trip starts.
    var report: VoyageReport? { simulation.voyage == nil ? simulation.lastVoyage.flatMap { $0.arrival == closedReport ? nil : $0 } : nil }
    var showsVoyage: Bool { simulation.voyage != nil || (report != nil && simulation.docking == nil) }

    // MARK: Docking and probes

    public func chooseStation(_ id: StationID?) { if order(.station(id)) { sound.play(.click) } }
    func meetStation(_ id: StationID) { if order(.rendezvous(id)) { sound.play(.click) } }
    /// A practice start in line with the port.
    public func placeAtStation(_ id: StationID, distance: Double = 0.15) { if order(.placeAtStation(id, distance: distance)) { flightCamera = .flight(.chase) } }
    func launchProbe() { if order(.launchProbe(probeAim, speed: probeSpeed)) { sound.play(.click) } }
}

/// The plot as a picture: bands of colour with a thin line between them.
enum PorkchopPicture {
    static let width = 576, height = 480, bands = 14.0
    static func value(_ c: Porkchop.Cell, _ m: PorkchopMetric) -> Double { m == .c3 ? c.c3 : c.total }
    /// Lowest and highest value with a colour of its own.
    static func range(_ p: Porkchop, _ m: PorkchopMetric) -> ClosedRange<Double> {
        let least = p.cells.compactMap { $0.map { value($0, m) } }.min() ?? 1
        return least...(max(least, 0.5) * (m == .c3 ? 12 : 4.5))
    }
    static func share(_ v: Double, _ r: ClosedRange<Double>) -> Double { (log(max(v, 1e-6) / max(r.lowerBound, 1e-6)) / log(r.upperBound / max(r.lowerBound, 1e-6))).clamped(0, 1) }
    static func color(_ x: Double) -> SIMD3<Double> {
        let stops: [SIMD3<Double>] = [[0.10, 0.92, 0.72], [0.08, 0.62, 0.95], [0.20, 0.30, 0.86], [0.44, 0.20, 0.72], [0.74, 0.20, 0.48], [0.94, 0.42, 0.24], [0.98, 0.76, 0.36]]
        let t = x.clamped(0, 0.99999) * Double(stops.count - 1), i = Int(t), f = t - Double(i)
        return stops[i] * (1 - f) + stops[i + 1] * f
    }
    static func make(_ p: Porkchop, _ m: PorkchopMetric, width: Int = PorkchopPicture.width, height: Int = PorkchopPicture.height) -> CGImage? {
        let cols = p.departures.count, rows = p.arrivals.count, r = range(p, m)
        guard cols > 1, rows > 1 else { return nil }
        var level = [Double](repeating: -1, count: width * height)
        for j in 0..<height { for i in 0..<width {
            let x = Double(i) / Double(width - 1) * Double(cols - 1), y = (1 - Double(j) / Double(height - 1)) * Double(rows - 1), a = min(Int(x), cols - 2), b = min(Int(y), rows - 2), u = x - Double(a), v = y - Double(b)
            guard let q = p[a, b], let s = p[a + 1, b], let t = p[a, b + 1], let w = p[a + 1, b + 1] else { continue }
            level[j * width + i] = share((value(q, m) * (1 - u) + value(s, m) * u) * (1 - v) + (value(t, m) * (1 - u) + value(w, m) * u) * v, r) * bands
        } }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for j in 0..<height { for i in 0..<width {
            let k = j * width + i, l = level[k]
            guard l >= 0 else { continue }
            let near = [i > 0 ? level[k - 1] : l, j > 0 ? level[k - width] : l], edge = near.contains { $0 >= 0 && floor($0) != floor(l) }
            var c = color((floor(l) + 0.5) / bands)
            if edge { c = c * 0.35 + SIMD3(repeating: 0.62) }
            for q in 0..<3 { bytes[k * 4 + q] = UInt8((c[q] * 255).clamped(0, 255)) }
            // The dearest band fades into the background.
            bytes[k * 4 + 3] = UInt8(l >= bands - 0.001 ? 120 : 255)
        } }
        return GroundMap.picture(bytes, width: width, height: height)
    }
}
