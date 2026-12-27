import HelioraCore
import HelioraMetal
import SwiftUI

/// Renders each body once and keeps the picture.
final class PortraitCache {
    private var images: [String: CGImage] = [:]
    func image(_ id: BodyID, points: CGFloat, model: AppModel) -> CGImage? {
        let pixels = Int(points * 2), key = "\(id.rawValue)-\(pixels)"
        if let i = images[key] { return i }
        guard let renderer = model.renderer else { return nil }
        var o = RenderOptions()
        o.atmosphereSteps = 14; o.bloom = 0.35
        let longitude: Double = switch id { case .earth: -80; case .moon, .pluto: 180; case .jupiter: 126; case .mars: -70; default: 20 }
        let scene = model.scenes.portrait(id, size: SIMD2(Float(pixels), Float(pixels)), options: o, clock: 40, longitude: longitude, latitude: id == .saturn ? 20 : 12, sun: [-0.52, 0.34, 0.78], fill: id == .sol ? 0.60 : 0.84)
        let image = try? renderer.image(scene, width: pixels, height: pixels, transparent: true)
        images[key] = image
        return image
    }
}

struct Portrait: View {
    let id: BodyID, size: CGFloat, model: AppModel
    var body: some View {
        if let i = model.portraits.image(id, points: size, model: model) { Image(decorative: i, scale: 2).frame(width: size, height: size) } else { Circle().fill(.gray).frame(width: size, height: size) }
    }
}

public enum AtlasMode: String, CaseIterable, Identifiable {
    case planets, catalog, events
    public var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

struct AtlasView: View {
    @ObservedObject var model: AppModel
    private let hosts: [BodyID] = BodyID.planets + [.pluto]
    var body: some View {
        HStack(spacing: 12) {
            VStack(spacing: 10) {
                banner
                switch model.atlasMode {
                case .planets:
                    Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                        ForEach(0..<3, id: \.self) { r in GridRow { ForEach(0..<3, id: \.self) { c in PlanetCard(model: model, id: hosts[r * 3 + c]) } } }
                    }
                case .catalog: CatalogPage(model: model, store: model.telemetry)
                case .events: EventsPage(model: model, store: model.telemetry)
                }
            }
            ObjectDetail(model: model, store: model.telemetry).frame(width: 292)
        }
        .padding(12)
    }

    private var banner: some View {
        HStack(spacing: 14) {
            Button { model.pickedPoint = nil; model.selected = .sol } label: {
                HStack(spacing: 14) {
                    Portrait(id: .sol, size: 92, model: model).mask(RadialGradient(colors: [.white, .white, .clear], center: .center, startRadius: 30, endRadius: 45)).padding(.vertical, -16)
                    VStack(alignment: .leading, spacing: 3) {
                        Caption("Sol, 8 planets, 2 dwarf planets, Vesta, 21 moons, 3 comets", gold: true)
                        Text("Solar System atlas").font(.system(size: 19, weight: .medium)).fontWidth(.expanded)
                        Text("G2V · 1,391,400 km · 5,772 K · 3.828×10²⁶ W").font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            Spacer()
            Choice(options: AtlasMode.allCases.map { ($0, $0.title) }, selection: $model.atlasMode)
        }
        .frame(maxWidth: .infinity).frame(height: 62).card(padding: 10)
    }
}

/// Every body and Lagrange point with live distance, light time, phase angle and apparent width.
private struct CatalogPage: View {
    @ObservedObject var model: AppModel
    @ObservedObject var store: TelemetryStore
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let t = store.now, host = Catalog.body(model.selected).kind == .moon ? Catalog.body(model.selected).parent! : model.selected, moons = Catalog.moons(of: host).isEmpty ? Catalog.moons(of: .jupiter) : Catalog.moons(of: host)
        HStack(alignment: .top, spacing: 10) {
            table("Star, planets, dwarf planets and comets", (0..<4).flatMap(SkyGroups.members), t, height: 40)
            VStack(spacing: 10) {
                table("Lagrange points", SkyGroups.members(4), t, height: 30) { PointMap(picked: model.pickedPoint).frame(minHeight: 0, maxHeight: 190).padding(.top, 8) }.layoutPriority(1)
                table("Moons of \(Catalog.body(moons[0].parent!).name)", moons.map { .body($0.id) }, t, height: 34)
            }
        }
    }

    private func table(_ title: String, _ objects: [SkyObject], _ t: Telemetry, height: CGFloat, @ViewBuilder foot: () -> some View = { EmptyView() }) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Caption(title).padding(.bottom, 6)
            HStack(spacing: 0) {
                Text("Body").frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 36)
                head("Range", 80); head("Light-time", 88); head("Phase", 52); head("Width", 62)
            }.font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.secondary).padding(.bottom, 3)
            ForEach(objects) { o in
                row(o, t).frame(maxHeight: height)
                if o != objects.last { Rectangle().fill(Theme.border(scheme).opacity(0.5)).frame(height: 0.5) }
            }
            foot()
            Spacer(minLength: 0)
        }.fillFrame().card(padding: 12)
    }
    private func head(_ s: String, _ w: CGFloat) -> some View { Text(s).frame(width: w, alignment: .trailing) }

    private func row(_ o: SkyObject, _ t: Telemetry) -> some View {
        let seen = t.sees(o), on: Bool = switch o { case .body(let id): model.pickedPoint == nil && model.selected == id; case .point(let id): model.pickedPoint == id; case .deep: false }
        return Button {
            switch o { case .body(let id): model.pickedPoint = nil; model.selected = id; case .point(let id): model.pickedPoint = id; case .deep: break }
        } label: {
            HStack(spacing: 0) {
                Group {
                    switch o {
                    case .body(let id): Portrait(id: id, size: 26, model: model)
                    case .point, .deep: Image(systemName: "diamond.fill").font(.system(size: 9)).foregroundStyle(Color(red: 0.55, green: 0.47, blue: 0.95))
                    }
                }.frame(width: 30)
                Text(o.name).fontWeight(.semibold).lineLimit(1).minimumScaleFactor(0.8).padding(.leading, 6).frame(maxWidth: .infinity, alignment: .leading)
                head(Readout.distance(seen.range), 80); head(Readout.lightTime(seen.lightTime), 88); head(Readout.phase(seen.phase), 52); head(seen.angularDiameter > 0 ? Readout.arc(seen.angularDiameter) : "—", 62)
            }
            .font(.system(size: 11.5)).monospacedDigit().lineLimit(1).frame(maxHeight: .infinity).padding(.horizontal, 2)
            .background(RoundedRectangle(cornerRadius: 5).fill(on ? Theme.accent.opacity(0.24) : .clear)).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}

private struct PlanetCard: View {
    @ObservedObject var model: AppModel
    let id: BodyID
    var body: some View {
        let b = Catalog.body(id), moons = Catalog.moons(of: id)
        ZStack(alignment: .topTrailing) {
            Portrait(id: id, size: id == .saturn ? 118 : 88, model: model).offset(x: id == .saturn ? 10 : 4, y: id == .saturn ? -18 : -4)
            VStack(alignment: .leading, spacing: 3) {
                Text(b.name).font(.system(size: 14, weight: .semibold)).fontWidth(.expanded)
                Text(String(format: "%.2f AU · %@ km", b.semiMajorAxis / Astro.au, Readout.grouped(b.radius * 2)))
                Text(String(format: "%.2f m/s² · %@", b.surfaceGravity, b.periodDays > 1000 ? String(format: "%.2f y", b.periodDays / 365.25) : String(format: "%.1f d", b.periodDays)))
                Text(b.atmosphere).lineLimit(2).frame(maxWidth: 150, alignment: .leading)
                Spacer(minLength: 0)
                if moons.isEmpty { Text("No moons") } else {
                    HStack(alignment: .bottom, spacing: 0) {
                        ForEach(moons) { m in
                            Button { model.selected = m.id } label: {
                                VStack(spacing: 1) {
                                    Portrait(id: m.id, size: moons.count > 5 ? 28 : 34, model: model)
                                    Text(m.name).font(.system(size: moons.count > 5 ? 8.5 : 10, weight: .medium)).foregroundStyle(model.selected == m.id ? Theme.accent : .primary).lineLimit(1).minimumScaleFactor(0.7)
                                }.frame(maxWidth: .infinity).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }
            .font(.system(size: 11)).foregroundStyle(.secondary).fillFrame()
        }
        .fillFrame().card(padding: 11)
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.accent, lineWidth: model.selected == id ? 1.6 : 0))
        .contentShape(Rectangle()).onTapGesture { model.selected = id }
        .accessibilityElement(children: .contain).accessibilityLabel(b.name)
    }
}

private struct ObjectDetail: View {
    @ObservedObject var model: AppModel
    @ObservedObject var store: TelemetryStore
    var body: some View {
        if let p = model.pickedPoint { PointDetail(model: model, id: p, t: store.now) } else { BodyDetail(model: model, t: store.now) }
    }
}

/// What the ship sees of an object right now.
private struct LiveRows: View {
    let seen: Observation, hasDisc: Bool
    var body: some View {
        Caption("From the ship now", gold: true)
        Row("Distance", Readout.distance(seen.range))
        Row("Light-time", Readout.lightTime(seen.lightTime))
        Row("Phase angle", seen.phase == nil ? "—" : "\(Readout.phase(seen.phase)), \(Int(((seen.litShare ?? 1) * 100).rounded()))% lit")
        if hasDisc { Row("Apparent width", Readout.arc(seen.angularDiameter)) }
    }
}

private struct BodyDetail: View {
    @ObservedObject var model: AppModel
    let t: Telemetry
    var body: some View {
        let b = Catalog.body(model.selected), el = b.parent.map { OrbitalElements(state: model.simulation.ephemeris[b.id] - model.simulation.ephemeris[$0], mu: Catalog.body($0).mu) }
        VStack(alignment: .leading, spacing: 4.5) {
            Portrait(id: b.id, size: 172, model: model).frame(maxWidth: .infinity).frame(height: 164)
            Caption(b.kind == .planet ? "Planet · 2549 orbit" : b.classTitle)
            Text(b.id.fullName).font(.system(size: 21, weight: .medium)).fontWidth(.expanded).lineLimit(1).minimumScaleFactor(0.6)
            Text(b.note).font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Divider().padding(.vertical, 1)
            LiveRows(seen: t.sees(.body(b.id)), hasDisc: true)
            if b.kind == .comet { comet(b.id) }
            Divider().padding(.vertical, 1)
            Row("Diameter", Readout.distance(b.radius * 2))
            Row("Gravity", String(format: b.surfaceGravity < 0.1 ? "%.4f m/s²" : "%.2f m/s²", b.surfaceGravity))
            Row("Escape speed", Readout.speed(b.escapeVelocity))
            Row("Mean temperature", "\(Int(b.temperature)) K")
            Row("Rotation", Readout.duration(b.rotationHours * 3600))
            Row("Atmosphere", b.atmosphere)
            if let el {
                Divider().padding(.vertical, 1)
                Row("Semi-major axis", Readout.distance(b.semiMajorAxis))
                Row("Eccentricity", String(format: "%.4f", b.eccentricity))
                Row("Inclination", String(format: "%.2f° to ecliptic", el.inclination.degrees))
                Row("Period", Readout.duration(b.periodDays * 86400))
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                ActionButton("Set target", icon: "scope") { model.setTarget(b.id); model.show("Target: \(b.name)") }
                ActionButton("Visit", icon: "location.fill", primary: true) { model.visit(b.id); model.tab = .flight }
            }
        }
        .fillFrame().card()
    }
    @ViewBuilder private func comet(_ id: BodyID) -> some View {
        let tails = CometTails(id, in: model.simulation.ephemeris)
        Row("Activity", tails.isActive ? String(format: "%.2f × the rate at 1 AU", tails.activity) : "Quiet, too far from the Sun")
        if tails.isActive { Row("Ion · dust tail", Readout.distance(tails.ion.length) + " · " + Readout.distance(tails.dustPosition(1).length)) }
    }
}

private struct PointDetail: View {
    @ObservedObject var model: AppModel
    let id: LagrangeID, t: Telemetry
    var body: some View {
        let sky = model.simulation.ephemeris, s = LagrangePoints.state(of: id, in: sky)
        VStack(alignment: .leading, spacing: 5) {
            PointMap(picked: id).frame(height: 176)
            Caption(id.isStable ? "Lagrange point · stable" : "Lagrange point · needs station keeping")
            Text(id.name).font(.system(size: 21, weight: .medium)).fontWidth(.expanded)
            Text(id.note).font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Divider().padding(.vertical, 2)
            LiveRows(seen: t.sees(.point(id)), hasDisc: false)
            Divider().padding(.vertical, 2)
            Row("From the Sun", Readout.distance(s.position.length))
            Row("From the Earth", Readout.distance((s.position - sky[.earth].position).length))
            Row("From the Moon", Readout.distance((s.position - sky[.moon].position).length))
            Row("Speed around \(id.primary == .sol ? "the Sun" : "the Earth")", Readout.speed((s.velocity - sky[id.primary].velocity).length))
            Text("Worked out for a circular orbit at the present distance. Real pulls make the point drift a little.").font(.system(size: 10.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.top, 2)
            Spacer(minLength: 0)
            ActionButton("Go there", icon: "location.fill", primary: true) { model.visit(id); model.tab = .flight }
        }
        .fillFrame().card()
    }
}

/// The five points around their two bodies. Angles are true; L1 and L2 stand farther out than in life.
private struct PointMap: View {
    let picked: LagrangeID?
    private var isLunar: Bool { picked?.isLunar ?? false }
    var body: some View {
        Canvas { c, size in
            let m = CGPoint(x: size.width / 2, y: size.height / 2), r = size.height * 0.36, violet = Color(red: 0.55, green: 0.47, blue: 0.95)
            func at(_ n: Int) -> CGPoint {
                switch n {
                case 1: CGPoint(x: m.x + r * 0.76, y: m.y)
                case 2: CGPoint(x: m.x + r * 1.24, y: m.y)
                case 3: CGPoint(x: m.x - r, y: m.y)
                default: CGPoint(x: m.x + r * 0.5, y: m.y + (n == 4 ? -1 : 1) * r * 0.866)
                }
            }
            c.stroke(Path(ellipseIn: CGRect(x: m.x - r, y: m.y - r, width: r * 2, height: r * 2)), with: .color(.secondary.opacity(0.5)), lineWidth: 1)
            var sides = Path()
            for n in [4, 5] { sides.move(to: m); sides.addLine(to: at(n)); sides.addLine(to: CGPoint(x: m.x + r, y: m.y)) }
            c.stroke(sides, with: .color(.secondary.opacity(0.35)), style: StrokeStyle(lineWidth: 0.8, dash: [3, 3]))
            func ball(_ p: CGPoint, _ q: CGFloat, _ color: Color) { c.fill(Path(ellipseIn: CGRect(x: p.x - q, y: p.y - q, width: q * 2, height: q * 2)), with: .color(color)) }
            ball(m, isLunar ? 10 : 13, isLunar ? Color(red: 0.30, green: 0.58, blue: 1) : Theme.gold)
            ball(CGPoint(x: m.x + r, y: m.y), isLunar ? 5 : 6, isLunar ? .gray : Color(red: 0.30, green: 0.58, blue: 1))
            for n in isLunar ? [4, 5] : [1, 2, 3, 4, 5] {
                let p = at(n), on = n == picked?.number, q: CGFloat = on ? 6 : 4
                var d = Path()
                d.addLines([CGPoint(x: p.x, y: p.y - q), CGPoint(x: p.x + q, y: p.y), CGPoint(x: p.x, y: p.y + q), CGPoint(x: p.x - q, y: p.y)]); d.closeSubpath()
                c.fill(d, with: .color(violet.opacity(on ? 1 : 0.55)))
                c.draw(Text("L\(n)").font(.system(size: on ? 12 : 10, weight: on ? .bold : .medium)), at: CGPoint(x: p.x + (n == 3 ? -14 : n == 2 ? 14 : 0), y: p.y + (n == 5 ? 13 : n == 4 || n == 1 ? -13 : 0)))
            }
        }.accessibilityLabel("Map of the Lagrange points" + (picked.map { ", \($0.name) marked" } ?? ""))
    }
}
