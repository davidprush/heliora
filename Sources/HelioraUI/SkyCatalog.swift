import HelioraCore
import HelioraMetal
import SwiftUI

/// What the crew can point at: a body, a Lagrange point or a deep-sky object.
enum SkyObject: Hashable, Identifiable {
    case body(BodyID), point(LagrangeID), deep(String)
    var id: Self { self }
    var name: String { switch self { case .body(let b): b.name; case .point(let p): p.name; case .deep(let d): DeepSkyObject.find(d)?.name ?? d } }
}

/// Shadow of one body on another right now, for the shadow card and the event page.
struct ShadowReport {
    var occluder: BodyID, body: BodyID, alignment: Eclipse.Alignment

    /// The first eclipse in progress on any of the bodies.
    init?(on ids: [BodyID], in sky: EphemerisSnapshot) {
        for id in ids where id != .sol {
            for o in Eclipse.occluders(on: id, in: sky) {
                let a = Eclipse.alignment(of: o.id, on: id, occluderAt: sky[o.id].position, bodyAt: sky[id].position)
                if a.isEclipse { self.init(occluder: o.id, body: id, alignment: a); return }
            }
        }
        return nil
    }
    init(occluder: BodyID, body: BodyID, alignment: Eclipse.Alignment) { self.occluder = occluder; self.body = body; self.alignment = alignment }

    var title: String {
        switch alignment.region {
        case .umbra: alignment.isTotal ? "\(body.name) in full shadow" : "Umbra falls on \(body.name)"
        case .antumbra: "Ring-shaped eclipse on \(body.name)"
        case .penumbra: "Penumbra falls on \(body.name)"
        case .sunlit: "No shadow on \(body.name)"
        }
    }
}

/// Group headings and members, shared by the Flight Deck drawer and the Solar Atlas.
enum SkyGroups {
    static func title(_ k: Int) -> String { ["Star", "Planets", "Dwarf planets, asteroid", "Periodic comets", "Lagrange points"][k] }
    static func members(_ k: Int) -> [SkyObject] {
        switch k {
        case 0: [.body(.sol)]
        case 1: BodyID.planets.map { .body($0) }
        case 2: BodyID.dwarfs.map { .body($0) }
        case 3: BodyID.comets.map { .body($0) }
        default: LagrangeID.allCases.map { .point($0) }
        }
    }
    static let count = 5

    /// The deep-sky objects, for the second page of the drawer. The most famous come first in each group.
    static let deep: [(title: String, members: [DeepSkyObject])] = {
        func of(_ s: Set<DeepSkyObject.Shape>) -> [DeepSkyObject] { DeepSkyObject.all.filter { s.contains($0.shape) } }
        return [("Galaxies", of([.spiral, .edge, .elliptical, .cloud])), ("Nebulae", of([.nebula, .orion, .planetary, .remnant])), ("Star clusters", of([.open, .pleiades, .globular]))]
    }()
}

/// The Flight Deck's drawer: everything in the sky with its live distance and phase angle.
struct CatalogDrawer: View {
    @ObservedObject var model: AppModel
    let t: Telemetry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                HUDChip("Solar System", on: !model.listsDeepSky) { model.listsDeepSky = false }
                HUDChip("Deep sky", on: model.listsDeepSky) { model.listsDeepSky = true }
            }.padding(.bottom, 2)
            HStack(spacing: 0) {
                Caption("Catalog").frame(maxWidth: .infinity, alignment: .leading)
                Caption(model.listsDeepSky ? "Mag" : "Range").frame(width: 60, alignment: .trailing)
                Caption(model.listsDeepSky ? "Size" : "Phase").frame(width: 60, alignment: .trailing)
            }.padding(.horizontal, 5)
            // Pictures are taken without a window, where a scroll view has nothing to draw into.
            GeometryReader { g in
                ViewThatFits(in: .vertical) {
                    list
                    // A list that goes on fades out at the foot instead of ending in half a line.
                    Group {
                        if model.isStill { list.frame(height: g.size.height, alignment: .top).clipped() } else { ScrollView(showsIndicators: false) { list.padding(.bottom, 24) } }
                    }
                    .mask(VStack(spacing: 0) { Color.black; LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 24) })
                }
            }
        }
        .fillFrame().hudCard(padding: 9)
    }

    @ViewBuilder private var list: some View { if model.listsDeepSky { deepList } else { worlds } }

    private var deepList: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(SkyGroups.deep, id: \.title) { g in
                Text(g.title).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Theme.gold.opacity(0.9)).padding(.horizontal, 5).padding(.top, g.title == "Galaxies" ? 0 : 5).padding(.bottom, 1)
                ForEach(g.members) { o in
                    let on = model.pickedDeep == o.id
                    Button { model.pick(.deep(o.id)) } label: {
                        HStack(spacing: 0) {
                            Text(o.title.isEmpty ? "\(o.id), \(o.constellation)" : o.title).fontWeight(on ? .semibold : .regular).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity, alignment: .leading)
                            Text(String(format: "%.1f", o.magnitude)).monospacedDigit().foregroundStyle(.primary.opacity(0.72)).frame(width: 30, alignment: .trailing)
                            Text(o.major >= 120 ? String(format: "%.1f°", o.major / 60) : String(format: o.major < 10 ? "%.1f′" : "%.0f′", o.major)).monospacedDigit().foregroundStyle(.primary.opacity(0.72)).frame(width: 45, alignment: .trailing)
                        }
                        .font(.system(size: 11)).padding(.horizontal, 5).padding(.vertical, 2.1)
                        .background(RoundedRectangle(cornerRadius: 5).fill(on ? Theme.accent.opacity(0.42) : .clear)).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }

    private var worlds: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(0..<SkyGroups.count, id: \.self) { k in
                Text(SkyGroups.title(k)).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Theme.gold.opacity(0.9)).padding(.horizontal, 5).padding(.top, k == 0 ? 0 : 5).padding(.bottom, 1)
                ForEach(SkyGroups.members(k)) { o in
                    row(o, inset: 0)
                    // The moons of the planet in use open under it.
                    if case .body(let id) = o, isOpen(id) { ForEach(Catalog.moons(of: id)) { m in row(.body(m.id), inset: 11) } }
                }
            }
        }
    }

    private func isOpen(_ id: BodyID) -> Bool { !Catalog.moons(of: id).isEmpty && model.pickedPoint == nil && (t.target == id || Catalog.body(t.target).parent == id) }

    private func row(_ o: SkyObject, inset: CGFloat) -> some View {
        let seen = t.sees(o), on = model.isPicked(o, target: t.target), here = o == .body(t.reference)
        return Button { model.pick(o) } label: {
            HStack(spacing: 0) {
                Circle().fill(dot(o)).frame(width: 6, height: 6).padding(.trailing, 6).padding(.leading, inset)
                Text(o.name).fontWeight(on ? .semibold : .regular).lineLimit(1).minimumScaleFactor(0.85).frame(maxWidth: .infinity, alignment: .leading)
                Text(Readout.distance(seen.range)).monospacedDigit().foregroundStyle(.primary.opacity(here ? 0.95 : 0.72)).lineLimit(1).minimumScaleFactor(0.85).frame(width: 69, alignment: .trailing)
                Text(Readout.phase(seen.phase)).monospacedDigit().foregroundStyle(.primary.opacity(0.72)).lineLimit(1).frame(width: 45, alignment: .trailing)
            }
            .font(.system(size: 11)).padding(.horizontal, 5).padding(.vertical, 2.1)
            .background(RoundedRectangle(cornerRadius: 5).fill(on ? Theme.accent.opacity(0.42) : .clear)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func dot(_ o: SkyObject) -> Color {
        switch o {
        case .body(let id): let c = BodyAppearance.of(id).tint; return Color(red: Double(c.x), green: Double(c.y), blue: Double(c.z))
        case .point: return Color(red: 0.72, green: 0.66, blue: 1.0)
        case .deep: return Color(red: 0.62, green: 0.80, blue: 1.0)
        }
    }
}

/// The drawer's foot: attitude and the four numbers a pilot needs most.
struct FlightStrip: View {
    let t: Telemetry
    var body: some View {
        HStack(spacing: 10) {
            Navball(t: t).frame(width: 74, height: 74)
            VStack(spacing: 3) {
                let low = t.readings.regime != .space
                Row("Speed", Readout.speed(low ? t.readings.groundSpeed / 1000 : t.speed)); Row(low ? "Height" : "Altitude", low ? Readout.height(max(t.readings.clearance, 0)) : Readout.distance(t.altitude)); Row("Δv", Readout.speed(t.deltaV)); Row("Fuel", "\(Int((t.propellant * 100).rounded()))%")
            }
        }.hudCard(padding: 10)
    }
}

/// Live view through the telescope with its readings.
struct TelescopeCard: View {
    @ObservedObject var model: AppModel
    let t: Telemetry

    var body: some View { if let o = model.deepObject { deep(o) } else { world } }

    private func hidden(_ b: BodyID) -> some View {
        ZStack {
            Color.black.opacity(0.72)
            VStack(spacing: 4) { Image(systemName: "eye.slash").font(.system(size: 16)); Text("Behind \(b.name)").font(.system(size: 12, weight: .semibold)); Text("The view clears as you orbit").font(.system(size: 10.5)).foregroundStyle(.secondary) }.foregroundStyle(.white)
        }
    }

    /// A galaxy, nebula or cluster. North is up.
    private func deep(_ o: DeepSkyObject) -> some View {
        let scope = model.telescope(for: o)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Caption("Telescope · \(o.id)").minimumScaleFactor(0.75)
                Spacer(minLength: 0)
                Text(Readout.warp(scope.magnification)).font(.system(size: 11, weight: .bold)).monospacedDigit().padding(.horizontal, 7).padding(.vertical, 2.5).background(Capsule().fill(Theme.accent.opacity(0.55)))
            }
            SceneView(model: model, kind: .telescope).frame(height: 146)
                .overlay { Reticle(isResolved: true) }
                .overlay { if let b = model.blocker(of: o) { hidden(b) } }
                .clipShape(RoundedRectangle(cornerRadius: 8)).overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(0.16)))
            VStack(alignment: .leading, spacing: 1) {
                Text(o.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.gold).lineLimit(1).minimumScaleFactor(0.7)
                Text(o.type).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            }
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 5) {
                GridRow { cell("Right ascension", SkyFrame.text(ra: o.ra)); cell("Declination", SkyFrame.text(dec: o.dec)) }
                GridRow { cell("Constellation", o.constellation); cell("Magnitude", String(format: "%.1f", o.magnitude)) }
                GridRow { cell("Angular size", o.sizeText); cell("Distance", o.distanceText) }
            }
            HStack(spacing: 5) {
                HUDChip("−", on: false) { model.zoomTelescope(0.5) }.accessibilityLabel("Less magnification")
                HUDChip("Auto fit", on: model.telescopePower == nil) { model.telescopePower = nil }
                HUDChip("+", on: false) { model.zoomTelescope(2) }.accessibilityLabel("More magnification")
                Spacer(minLength: 0)
                Text(field(scope.fieldArcseconds / 60)).font(.system(size: 11)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .hudCard(padding: 10)
    }
    private func field(_ minutes: Double) -> String { minutes >= 90 ? String(format: "field %.1f°", minutes / 60) : String(format: minutes < 10 ? "field %.1f′" : "field %.0f′", minutes) }

    @ViewBuilder private var world: some View {
        let seen = t.sees(.body(t.target)), scope = model.telescope(for: t.target), resolved = Telescope.resolves(seen.angularDiameter)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Caption("Telescope · \(t.target.name)").minimumScaleFactor(0.75)
                Spacer(minLength: 0)
                Text(Readout.warp(scope.magnification)).font(.system(size: 11, weight: .bold)).monospacedDigit().padding(.horizontal, 7).padding(.vertical, 2.5).background(Capsule().fill(Theme.accent.opacity(0.55)))
            }
            SceneView(model: model, kind: .telescope).frame(height: 146)
                .overlay { Reticle(isResolved: resolved) }
                .overlay {
                    if let b = t.blocker { hidden(b) }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8)).overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(0.16)))
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 5) {
                GridRow { cell("Light-Time", Readout.lightTime(seen.lightTime), tint: Theme.gold); cell("Disc", resolved ? Readout.arc(seen.angularDiameter) : "Point source") }
                GridRow { cell("Resolution", Readout.arc(Telescope.resolution)); cell("Field of view", Readout.arc(scope.fieldArcseconds)) }
                GridRow { cell("Aperture", String(format: "%.1f m mirror", Telescope.aperture)); cell("Phase angle", Readout.phase(seen.phase)) }
            }
            HStack(spacing: 5) {
                HUDChip("−", on: false) { model.zoomTelescope(0.5) }.accessibilityLabel("Less magnification")
                HUDChip("Auto fit", on: model.telescopePower == nil) { model.telescopePower = nil }
                HUDChip("+", on: false) { model.zoomTelescope(2) }.accessibilityLabel("More magnification")
                Spacer(minLength: 0)
                Text("lit \(Int(((seen.litShare ?? 1) * 100).rounded()))%").font(.system(size: 11)).monospacedDigit().foregroundStyle(.secondary)
            }
        }
        .hudCard(padding: 10)
    }
    private func cell(_ name: String, _ value: String, tint: Color? = nil) -> some View {
        VStack(alignment: .leading, spacing: 0.5) {
            Text(name).font(.system(size: 10)).foregroundStyle(.secondary)
            Text(value).font(.system(size: 12.5, weight: .semibold)).monospacedDigit().foregroundStyle(tint ?? .primary).lineLimit(1).minimumScaleFactor(0.75)
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}

struct HUDChip: View {
    let text: String, on: Bool, action: () -> Void
    init(_ text: String, on: Bool, action: @escaping () -> Void) { self.text = text; self.on = on; self.action = action }
    var body: some View {
        Button(action: action) {
            Text(text).font(.system(size: 11, weight: .semibold)).lineLimit(1).fixedSize().padding(.horizontal, 8).padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 6).fill(on ? Theme.accent : .primary.opacity(0.08))).overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.primary.opacity(on ? 0 : 0.14))).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

/// Thin cross hairs. A ring marks a target too small to show a disc.
private struct Reticle: View {
    let isResolved: Bool
    var body: some View {
        Canvas { c, size in
            let m = CGPoint(x: size.width / 2, y: size.height / 2), line = Color(red: 0.55, green: 0.85, blue: 1).opacity(0.38)
            var p = Path()
            for (a, b) in [(CGPoint(x: 6, y: m.y), CGPoint(x: 26, y: m.y)), (CGPoint(x: size.width - 26, y: m.y), CGPoint(x: size.width - 6, y: m.y)), (CGPoint(x: m.x, y: 5), CGPoint(x: m.x, y: 17)), (CGPoint(x: m.x, y: size.height - 17), CGPoint(x: m.x, y: size.height - 5))] { p.move(to: a); p.addLine(to: b) }
            c.stroke(p, with: .color(line), lineWidth: 1)
            if !isResolved { c.stroke(Path(ellipseIn: CGRect(x: m.x - 13, y: m.y - 13, width: 26, height: 26)), with: .color(line), lineWidth: 1) }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Sun, shadow caster and shadow. The cones on the left are a sketch; the cross-section on the right is to scale.
struct ShadowDiagram: View {
    let report: ShadowReport
    var isDark = true
    var body: some View {
        Canvas { c, size in
            let a = report.alignment, h = size.height, mid = h / 2, plate = h * 0.46, ink: Color = isDark ? .white : .black
            let sun = CGPoint(x: h * 0.30, y: mid), caster = CGPoint(x: size.width * 0.40, y: mid), section = CGPoint(x: size.width - h * 0.52, y: mid)
            func ball(_ p: CGPoint, _ r: CGFloat, _ fill: Color) { c.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(fill)) }
            func wedge(_ points: [CGPoint], _ fill: Color) { var p = Path(); p.addLines(points); p.closeSubpath(); c.fill(p, with: .color(fill)) }
            // Everything in the section is drawn against the wider of the body and the half shadow.
            let reach = max(a.penumbra, min(a.radius, a.penumbra * 3)) * 1.02, k = plate / max(reach, 1e-9), wide = min(plate, a.penumbra * k), dark = min(plate, abs(a.umbra) * k), r0 = h * 0.24, r1 = h * 0.105
            wedge([CGPoint(x: caster.x, y: mid - r1), CGPoint(x: section.x, y: mid - wide), CGPoint(x: section.x, y: mid + wide), CGPoint(x: caster.x, y: mid + r1)], ink.opacity(0.11))
            wedge([CGPoint(x: caster.x, y: mid - r1), CGPoint(x: section.x, y: mid - dark), CGPoint(x: section.x, y: mid + dark), CGPoint(x: caster.x, y: mid + r1)], ink.opacity(0.24))
            var rays = Path()
            for s in [-1.0, 1.0] { rays.move(to: CGPoint(x: sun.x, y: mid + s * r0)); rays.addLine(to: CGPoint(x: caster.x, y: mid + s * r1)); rays.move(to: CGPoint(x: sun.x, y: mid - s * r0)); rays.addLine(to: CGPoint(x: caster.x, y: mid + s * r1)) }
            c.stroke(rays, with: .color(Theme.gold.opacity(0.45)), lineWidth: 0.8)
            c.fill(Path(ellipseIn: CGRect(x: sun.x - r0 * 1.5, y: mid - r0 * 1.5, width: r0 * 3, height: r0 * 3)), with: .radialGradient(Gradient(colors: [Theme.gold.opacity(0.5), .clear]), center: sun, startRadius: r0 * 0.7, endRadius: r0 * 1.5))
            ball(sun, r0, Theme.gold)
            let tint = BodyAppearance.of(report.occluder).tint
            ball(caster, r1, Color(red: Double(tint.x), green: Double(tint.y), blue: Double(tint.z)))
            // Section: half shadow, full shadow, then the body where it is now.
            var plateArea = c
            plateArea.clip(to: Path(ellipseIn: CGRect(x: section.x - plate, y: mid - plate, width: plate * 2, height: plate * 2)))
            plateArea.fill(Path(ellipseIn: CGRect(x: section.x - wide, y: mid - wide, width: wide * 2, height: wide * 2)), with: .color(Color(red: 0.42, green: 0.32, blue: 0.24)))
            plateArea.fill(Path(ellipseIn: CGRect(x: section.x - dark, y: mid - dark, width: dark * 2, height: dark * 2)), with: .color(a.umbra > 0 ? Color(red: 0.16, green: 0.05, blue: 0.03) : Color(red: 0.62, green: 0.44, blue: 0.24)))
            let r = max(1.5, a.radius * k), at = CGRect(x: section.x - r, y: mid - min(a.miss, reach * 2) * k - r, width: r * 2, height: r * 2), look = BodyAppearance.of(report.body).tint
            plateArea.fill(Path(ellipseIn: at), with: .color(Color(red: Double(look.x), green: Double(look.y), blue: Double(look.z)).opacity(0.38)))
            plateArea.stroke(Path(ellipseIn: at), with: .color(ink.opacity(0.8)), lineWidth: 1)
            c.stroke(Path(ellipseIn: CGRect(x: section.x - plate, y: mid - plate, width: plate * 2, height: plate * 2)), with: .color(ink.opacity(0.18)), lineWidth: 1)
        }
        .accessibilityLabel(report.title)
    }
}

/// Shown on the Flight Deck while a shadow crosses the target or the body below.
struct ShadowCard: View {
    let report: ShadowReport
    var body: some View {
        HStack(spacing: 14) {
            ShadowDiagram(report: report).frame(width: 250, height: 78)
            VStack(alignment: .leading, spacing: 3) {
                Caption("Shadow of \(report.occluder.name)", gold: true)
                Text(report.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Row(report.alignment.umbra > 0 ? "Umbra" : "Antumbra", Readout.distance(abs(report.alignment.umbra) * 2))
                Row("Penumbra", Readout.distance(report.alignment.penumbra * 2))
            }
        }
        .frame(maxWidth: 536).hudCard(padding: 11)
    }
}
