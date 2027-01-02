import AppKit
import HelioraCore
import HelioraMetal
import simd
import SwiftUI

/// The live 3D view with its labels, or a still render when pictures are taken.
struct SceneView: View {
    enum Kind { case flight, orrery, planner, telescope, map, aero }
    @ObservedObject var model: AppModel
    let kind: Kind
    @Environment(\.coveredFrames) private var covered

    var body: some View {
        GeometryReader { g in
            if let problem = model.problem {
                VStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle").font(.largeTitle)
                    Text("The 3D view could not start").font(.headline)
                    Text(problem).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }.padding(30).fillFrame(.center).background(.black).environment(\.colorScheme, .dark)
            } else if let renderer = model.renderer {
                if model.isStill {
                    StillView(model: model, renderer: renderer, kind: kind, size: g.size).environment(\.coveredFrames, kind == .telescope ? [] : covered)
                } else {
                    MetalViewport(renderer: renderer) { configure($0, g.size) }
                    LabelOverlay(store: kind == .flight ? model.flightLabels : kind == .map || kind == .aero ? model.mapLabels : kind == .telescope ? model.telescopeLabels : model.orreryLabels).environment(\.coveredFrames, kind == .telescope ? [] : covered)
                }
            }
        }
        .background(.black)
        .clipped()
        .accessibilityLabel(kind == .flight ? "Flight view" : kind == .telescope ? "Telescope view" : kind == .map ? "Orbit map" : kind == .aero ? "Aerobraking view" : "Solar System view")
    }

    private func configure(_ v: HelioraMetalView, _ points: CGSize) {
        model.renderer?.applyQualityProfile(model.activeQualityProfile)
        v.renderScale = model.activeRenderScale
        v.onFrameTiming = { ms in model.recordLiveFrame(frameMs: ms) }
        let displayHz = DisplayPacing.displayMaxHz(for: v.window)
        v.preferredFramesPerSecond = model.effectiveTargetFPS(displayMaxHz: displayHz)
        if kind == .telescope {
            // A small picture that changes slowly needs half the frames.
            v.preferredFramesPerSecond = min(30, model.settings.graphics.frameCap); v.renderScale = 1; v.isInset = true
            v.makeScene = { size, _ in model.telescopeScene(size) }
            v.onZoom = { model.zoomTelescope(1 / $0) }
            return
        }
        v.makeScene = { size, dt in kind == .flight ? model.flightScene(size, dt, points: points) : kind == .map ? model.mapScene(size, dt) : kind == .aero ? model.aerobrakeScene(size, dt) : model.orreryScene(size, dt, plan: kind == .planner) }
        let speed = model.settings.controls.mouseSensitivity
        if kind == .flight || kind == .map {
            v.onGrab = { p, a in kind == .map || (model.deck == .flight && model.flightCamera.preset == .map) ? model.grab(p, aspect: a) : false }
            v.onPull = { model.pull($0, fine: $1) }
            v.onRelease = { model.release() }
            v.onHover = { p, a in if kind == .map || model.flightCamera.preset == .map { model.hover(p, aspect: a) } }
            v.updateTrackingAreas()
        }
        switch kind {
        case .aero:
            v.onDrag = { let d = model.aero; d.yaw -= $0 * speed; d.pitch = (d.pitch + $1 * speed).clamped(-1.1, 0.9) }
            v.onZoom = { let d = model.aero; d.zoom = (d.zoom / $0).clamped(0.4, 12) }
        case .map:
            v.onDrag = { model.mapCamera.drag(x: $0 * speed, y: $1 * speed) }
            v.onZoom = { model.mapCamera.zoom($0, in: 60...4000) }
        case .flight:
            v.onDrag = { model.dragDeck($0 * speed, $1 * speed) }
            v.onZoom = { model.zoomDeck($0) }
            v.onClick = { p in
                if model.pressScreen(p, points) { return }
                guard model.deck == .flight, !model.isOutside else { return }
                if let c = nearestContact(p, model.flightLabels.labels) { model.selectContact(c) } else if let o = nearest(p, model.flightLabels.labels) { model.pick(o) }
            }
        case .telescope: break
        case .orrery, .planner:
            v.onDrag = { model.orreryCamera.drag(x: $0 * speed, y: $1 * speed) }
            v.onZoom = { model.orreryCamera.zoom($0, in: 6...320) }
            v.onClick = { p in
                if kind == .orrery, let c = nearestContact(p, model.orreryLabels.labels) { model.selectContact(c); return }
                guard let o = nearest(p, model.orreryLabels.labels) else { return }
                if kind == .orrery { model.pick(o) } else if case .body(let id) = o {
                    model.selected = id
                    if model.plannerMode == .transfer { model.planner.destination = id; model.solveTransfer() } else if model.plannerMode != .assist, BodyID.heliocentric.contains(id) { model.choosePorkchop(from: model.desk.origin, to: id) }
                }
            }
        }
    }

    private func nearestContact(_ p: SIMD2<Double>, _ labels: [SceneLabel]) -> UUID? {
        labels.filter { $0.contact != nil && simd_distance($0.point, p) < 0.022 }.min { simd_distance($0.point, p) < simd_distance($1.point, p) }?.contact
    }
    private func nearest(_ p: SIMD2<Double>, _ labels: [SceneLabel]) -> SkyObject? {
        var best: (SkyObject, Double)?
        for l in labels {
            guard let id = l.body.map(SkyObject.body) ?? l.lagrange.map(SkyObject.point) ?? l.deepSky.map(SkyObject.deep) else { continue }
            let d = simd_distance(l.point, p) - abs(l.offset)
            if d < 0.03, d < best?.1 ?? .infinity { best = (id, d) }
        }
        return best?.0
    }
}

private struct StillView: View {
    let model: AppModel, renderer: Renderer, kind: SceneView.Kind, size: CGSize
    var body: some View {
        let pixels = SIMD2<Float>(Float(size.width * 2), Float(size.height * 2))
        if size.width > 8, let scene = kind == .flight ? model.flightScene(pixels, 0, points: size) : kind == .map ? model.mapScene(pixels, 0) : kind == .aero ? model.aerobrakeScene(pixels, 0) : kind == .telescope ? model.telescopeScene(pixels) : model.orreryScene(pixels, 0, plan: kind == .planner),
           let image = try? renderer.image(scene, width: Int(pixels.x), height: Int(pixels.y)) {
            Image(decorative: image, scale: 2).frame(width: size.width, height: size.height)
                .background(GeometryReader { g in Color.clear.onAppear { if kind != .telescope { StillGlass.shared.show(image, at: g.frame(in: .global)) } } })
            LabelCanvas(labels: scene.labels)
        }
    }
}

private struct LabelOverlay: View {
    @ObservedObject var store: LabelStore
    var body: some View { LabelCanvas(labels: store.labels).allowsHitTesting(false) }
}

struct LabelCanvas: View {
    let labels: [SceneLabel]
    @Environment(\.coveredFrames) private var covered
    var body: some View {
        Canvas { context, size in
            var taken: [CGRect] = []
            // Important labels are placed first; a label that would cover one is left out.
            for l in labels.sorted(by: { rank($0) < rank($1) }) where l.point.x > -0.02 && l.point.x < 1.02 && l.point.y > -0.02 && l.point.y < 1.02 {
                let text = context.resolve(Text(l.text).font(font(l.style)).foregroundStyle(color(l)))
                let isRing = l.id.hasPrefix("ring-"), stays = [.moon, .grid, .ecliptic, .star].contains(l.style)
                guard let rect = LabelLayout.place(text.measure(in: size), at: CGPoint(x: l.point.x * size.width, y: l.point.y * size.height), gap: l.offset * size.height, in: size, covered: covered,
                                                   taken: { r in taken.contains { $0.insetBy(dx: isRing ? -9 : -3, dy: isRing ? -3 : -1).intersects(r) } }, tries: stays ? 0 : 4) else { continue }
                taken.append(rect)
                // Names on the bright rings get a dark plate.
                if l.id.hasPrefix("ring-") { context.fill(Path(roundedRect: rect.insetBy(dx: -4, dy: -1), cornerRadius: 4), with: .color(.black.opacity(0.62))) }
                var shade = context
                shade.addFilter(.shadow(color: .black.opacity(0.9), radius: 3))
                // A tight second one keeps names readable over bright ground.
                shade.addFilter(.shadow(color: .black.opacity(0.85), radius: 1.2))
                shade.draw(text, in: rect)
            }
        }
        .environment(\.colorScheme, .dark)     // names lie on space, not on a panel
        .accessibilityHidden(true)
    }
    private func font(_ s: SceneLabel.Style) -> Font {
        switch s {
        case .moon: .system(size: 10)
        case .grid, .ecliptic: .system(size: 10, weight: .medium).monospacedDigit()
        case .star: .system(size: 10.5, weight: .medium)
        case .constellation: .system(size: 12, weight: .semibold).width(.expanded)
        default: .system(size: 11.5, weight: .medium)
        }
    }
    private func rank(_ l: SceneLabel) -> Int { switch l.style { case .constellation: 6; case .deepSky: 7; case .star: 8; case .grid, .ecliptic: 9; case .target, .node, .hostile, .landmark: 0; case .station, .probe: 2; case .sun, .planet: 1; case .ship, .contact: 2; case .apsis: 3; case .swarm, .lagrange: 4; case .moon: 5 } }
    private func color(_ l: SceneLabel) -> Color {
        switch l.style {
        case .target, .node, .swarm: Theme.gold
        case .ship, .apsis: Color(red: 0.50, green: 0.90, blue: 1.0)
        case .sun: Color(red: 1, green: 0.86, blue: 0.58)
        case .planet: .white.opacity(0.95)
        case .moon: .white.opacity(0.62)
        case .landmark: Color(red: 1.0, green: 0.84, blue: 0.50)
        case .station: Color(red: 0.66, green: 0.88, blue: 1.0)
        case .probe: Color(red: 0.90, green: 0.78, blue: 1.0)
        case .lagrange: Color(red: 0.80, green: 0.76, blue: 1.0)
        case .contact: Color(red: 0.60, green: 0.92, blue: 0.80)
        case .constellation: Color(red: 0.60, green: 0.76, blue: 1.0).opacity(0.90)
        case .star: Color(red: 1.0, green: 0.95, blue: 0.86).opacity(0.85)
        case .deepSky: Color(red: 0.96, green: 0.70, blue: 0.94)
        case .grid: Color(red: 0.42, green: 0.86, blue: 0.86).opacity(0.90)
        case .ecliptic: Color(red: 0.98, green: 0.78, blue: 0.40).opacity(0.90)
        case .hostile: Color(red: 1.0, green: 0.55, blue: 0.48)
        }
    }
}
