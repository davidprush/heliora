import HelioraCore
import SwiftUI

/// Cards over the 3D view that follow the light or dark setting.
struct SceneCardStyle: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    var padding: CGFloat
    func body(content: Content) -> some View {
        content.padding(padding)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(scheme == .dark ? Color(red: 0.012, green: 0.025, blue: 0.055).opacity(0.93) : Color(red: 0.965, green: 0.975, blue: 0.99).opacity(0.95)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(scheme == .dark ? Color(red: 0.45, green: 0.66, blue: 0.95).opacity(0.30) : .white.opacity(0.8), lineWidth: 1))
    }
}
extension View { func sceneCard(padding: CGFloat = 11) -> some View { modifier(SceneCardStyle(padding: padding)).coversLabels() } }

/// Switches for the science overlays, each with its card below.
struct SciencePanel: View {
    @ObservedObject var model: AppModel
    @ObservedObject var store: ExploreStore

    /// The forces card shows the ship's surface, or that of the probes.
    @State private var onProbes = false

    var body: some View {
        // With every card open a small window has no room for all of them, so the controls fold away first and then the cards scroll.
        ViewThatFits(in: .vertical) {
            cards(controls: true)
            cards(controls: false)
            ScrollView(showsIndicators: false) { cards(controls: true) }
        }
    }
    private func cards(controls: Bool) -> some View {
        let now = store.science, on = model.science
        return VStack(alignment: .leading, spacing: 8) {
            switches(on).sceneCard()
            sky(model.sky).sceneCard()
            if on.forces { ForcesCard(model: model, now: now, onProbes: $onProbes, controls: controls).sceneCard() }
            if on.orbit { orbit(now).sceneCard() }
            if on.shadow { shadow(now).sceneCard() }
            if on.points { points(now).sceneCard() }
        }.fixedSize(horizontal: false, vertical: true)
    }

    private func switches(_ on: ScienceOverlays) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                Caption("Overlays"); Spacer(minLength: 0)
                SceneChip("All", on: on == .all, help: "All science") { model.science = .all }
                SceneChip("Minimal", on: on.isEmpty) { model.science = .none }
            }
            LazyVGrid(columns: [GridItem(spacing: 5), GridItem()], spacing: 5) {
                toggle("Orbit", "circle.dotted.circle", on.orbit) { model.science.orbit.toggle() }
                toggle("Shadows", "moon.haze.fill", on.shadow) { model.science.shadow.toggle() }
                toggle("Lagrange", "scope", on.points) { model.science.points.toggle() }
                toggle("Scale", "ruler.fill", on.scale) { model.science.scale.toggle() }
                toggle("Forces", "arrow.up.left.and.arrow.down.right", on.forces) { model.science.forces.toggle() }
            }
        }
    }
    /// Switches for the starry sky.
    private func sky(_ on: SkyOverlays) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                Caption("Sky"); Spacer(minLength: 0)
                SceneChip("All", on: on == .all, help: "Everything on the sky") { model.sky = .all }
                SceneChip("None", on: on.isEmpty, help: "Only the stars") { model.sky = .none }
            }
            LazyVGrid(columns: [GridItem(spacing: 5), GridItem()], spacing: 5) {
                toggle("Figures", "point.3.connected.trianglepath.dotted", on.constellations, help: "Constellations with their names") { model.sky.constellations.toggle() }
                toggle("Names", "character.cursor.ibeam", on.names, help: "Bright stars and deep-sky objects") { model.sky.names.toggle() }
                toggle("RA / Dec", "globe", on.equatorial, help: "Equatorial grid") { model.sky.equatorial.toggle() }
                toggle("Ecliptic", "sun.max.fill", on.ecliptic, help: "Ecliptic grid") { model.sky.ecliptic.toggle() }
            }
        }
    }
    private func toggle(_ name: String, _ icon: String, _ on: Bool, help: String = "", _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) { Image(systemName: icon).frame(width: 14); Text(name); Spacer(minLength: 0) }
                .font(.system(size: 11.5, weight: .semibold)).padding(.horizontal, 8).padding(.vertical, 5).foregroundStyle(on ? .white : .primary)
                .background(RoundedRectangle(cornerRadius: 7).fill(on ? Theme.accent : Color.primary.opacity(0.07))).contentShape(RoundedRectangle(cornerRadius: 7))
        }.buttonStyle(.plain).help(help).accessibilityAddTraits(on ? .isSelected : [])
    }

    @ViewBuilder private func orbit(_ now: ScienceNow) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if let o = now.orbit {
                let host = Catalog.body(o.host).name
                Caption("Orbital elements · \(o.name)", gold: true)
                SmallRow("Semi-major axis a", Readout.distance(o.semiMajorAxis))
                SmallRow("Eccentricity e", String(format: "%.4f", o.eccentricity))
                SmallRow("Inclination i", String(format: "%.2f° ", o.inclination) + o.plane)
                SmallRow("Period T", Readout.duration(o.period))
                SmallRow("Periapsis", Readout.distance(o.periapsis))
                SmallRow("Apoapsis", Readout.distance(o.apoapsis))
                SmallRow("Speed now", Readout.speed(o.speed))
                SmallRow("To \(host)", Readout.distance(o.hostDistance))
                if o.host != .sol { SmallRow("To Sol", Readout.distance(o.sunDistance)) }
            } else {
                Caption("Orbital elements", gold: true)
                Text("Sol is the centre of these orbits.").font(.system(size: 11.5)).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private func shadow(_ now: ScienceNow) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Caption("Eclipse and shadow", gold: true)
            if let s = now.shadow {
                HStack(spacing: 10) {
                    SunDisc(shadow: s).frame(width: 46, height: 46)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(s.state.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(s.state == .sunlit ? AnyShapeStyle(.primary) : AnyShapeStyle(ScienceTint()))
                        Text(s.place).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                        Text("Sunlight \(percent(s.light))").font(.system(size: 11, weight: .medium)).monospacedDigit()
                    }
                }.padding(.vertical, 2)
                SmallRow("Radius of Sol", Readout.arc(s.sunRadius))
                if let id = s.occluder {
                    if let r = s.occluderRadius { SmallRow("Radius of \(Catalog.body(id).name)", Readout.arc(r)) }
                    if let c = s.coneLength, let u = s.umbraWidth { SmallRow("Umbra cone", "\(Readout.distance(c)), \(depth(u, Catalog.body(id).radius)) down") }
                    if let u = s.umbraWidth { SmallRow(u >= 0 ? "Umbra width" : "Antumbra width", Readout.distance(abs(u))) }
                    if let p = s.penumbraWidth { SmallRow("Penumbra width", Readout.distance(p)) }
                }
                if let d = s.ringDepth {
                    SmallRow("Ring", s.ring ?? "Gap")
                    SmallRow("Optical depth", String(format: "%.2f along the ray", d))
                    if let l = s.ringLatitude { SmallRow("Darkest at", String(format: "%.0f° %@", abs(l), l < 0 ? "south" : "north")) }
                }
            } else { Text("Sol casts no shadow.").font(.system(size: 11.5)).foregroundStyle(.secondary) }
        }
    }
    private func percent(_ v: Double) -> String { v > 0 && v < 0.01 ? String(format: "%.2f%%", v * 100) : v < 1 && v > 0.99 ? String(format: "%.1f%%", v * 100) : "\(Int((v * 100).rounded()))%" }
    /// How far down the cone the place is.
    private func depth(_ width: Double, _ radius: Double) -> String { "\(Int(((1 - width / (2 * radius)) * 100).rounded()))%" }

    private func points(_ now: ScienceNow) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Caption("Lagrange points", gold: true)
            ForEach(now.points.filter { !$0.id.isLunar }) { p in
                HStack(spacing: 6) {
                    Image(systemName: p.id.isStable ? "circle.fill" : "circle").font(.system(size: 7, weight: .bold)).foregroundStyle(p.id.isStable ? Theme.green : Theme.gold).frame(width: 9)
                    SmallRow("\(p.id.shortName) · \(p.id.isStable ? "stable" : "unstable")", Readout.distance(p.range))
                }
            }
            Text(model.deck.preset?.stage == .orrery ? "Ranges from the Earth" : "Ranges from the camera").font(.system(size: 10.5)).foregroundStyle(.secondary)
        }
    }
}

/// Gold that stays readable on light cards.
struct ScienceTint: ShapeStyle { func resolve(in e: EnvironmentValues) -> some ShapeStyle { Theme.goldText(e.colorScheme) } }

struct SmallRow: View {
    let name: String, value: String
    init(_ name: String, _ value: String) { self.name = name; self.value = value }
    var body: some View {
        HStack(spacing: 6) {
            Text(name).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 2)
            Text(value).fontWeight(.semibold).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
        }.font(.system(size: 11.5)).accessibilityElement(children: .combine)
    }
}

/// Small round-cornered button for cards that follow the theme.
struct SceneChip: View {
    let title: String, icon: String?, on: Bool, help: String?, action: () -> Void
    init(_ title: String, icon: String? = nil, on: Bool = false, help: String? = nil, action: @escaping () -> Void) { self.title = title; self.icon = icon; self.on = on; self.help = help; self.action = action }
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) { if let icon { Image(systemName: icon) }; if !title.isEmpty { Text(title).lineLimit(1).fixedSize() } }
                .font(.system(size: 11, weight: .semibold)).padding(.horizontal, 8).frame(minHeight: 22).foregroundStyle(on ? .white : .primary)
                .background(RoundedRectangle(cornerRadius: 6).fill(on ? Theme.accent : Color.primary.opacity(0.08))).contentShape(RoundedRectangle(cornerRadius: 6))
        }.buttonStyle(.plain).help(help ?? title).accessibilityLabel(help ?? title).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Sol's disc with whatever stands in front of it, at true relative size.
struct SunDisc: View {
    let shadow: ShadowReadout
    var body: some View {
        Canvas { context, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2), unit = min(size.width, size.height) * 0.36 / shadow.sunRadius
            func disc(_ x: Double, _ r: Double) -> Path { Path(ellipseIn: CGRect(x: c.x + x - r, y: c.y - r, width: 2 * r, height: 2 * r)) }
            context.clip(to: Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 9))
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 0.02, green: 0.04, blue: 0.09)))
            let sun = shadow.sunRadius * unit
            context.fill(disc(0, sun * 1.32), with: .radialGradient(Gradient(colors: [Theme.gold.opacity(0.55), .clear]), center: c, startRadius: sun * 0.9, endRadius: sun * 1.32))
            context.fill(disc(0, sun), with: .color(Color(red: 1.0, green: 0.90, blue: 0.62)))
            if let r = shadow.occluderRadius, let away = shadow.separation {
                context.fill(disc(-away * unit, r * unit), with: .color(Color(red: 0.05, green: 0.07, blue: 0.13)))
                context.stroke(disc(-away * unit, r * unit), with: .color(.white.opacity(0.35)), lineWidth: 0.8)
            }
            if shadow.state == .ringShadow {
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 0.02, green: 0.04, blue: 0.09).opacity(0.85 * (1 - shadow.light))))
                for i in 0..<7 { let y = CGFloat(i) / 6 * size.height; context.stroke(Path { p in p.move(to: CGPoint(x: 0, y: y + 3)); p.addLine(to: CGPoint(x: size.width, y: y - 3)) }, with: .color(Color(red: 0.85, green: 0.78, blue: 0.62).opacity(0.55)), lineWidth: 1.4) }
            }
        }.accessibilityHidden(true)
    }
}

/// Length of a bar in the picture, in km and light travel time, with the apparent size of the subject.
struct ScaleCard: View {
    let now: ScienceNow, height: Double
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let d = now.orreryDistance {
                // Orrery distances grow with the power 0.4, so a bar is only true when it starts at the Sun.
                let perUnit = height / ScaleReadout.span(distance: d, fieldOfView: now.field), au = [5.0, 1, 0.1, 0.01].first { 10 * pow($0, 0.4) * perUnit <= 230 } ?? 0.01
                bar(10 * pow(au, 0.4) * perUnit, String(format: "%g AU from Sol", au))
                Text("Light \(Readout.lightTime(au * Astro.au / Observation.speedOfLight)) · distances compressed").font(.system(size: 11)).foregroundStyle(.secondary)
            } else {
                let s = ScaleReadout(distance: now.barRange, radius: now.radius, fieldOfView: now.field, height: height), wide = Observation.angularDiameter(radius: now.radius, range: now.range)
                bar(s.width, s.label)
                Text("\(s.lightLabel.prefix(1).uppercased())\(s.lightLabel.dropFirst()) · at \(now.scaleOf)").font(.system(size: 11)).foregroundStyle(.secondary)
                Text("\(now.scaleOf) spans \(Readout.arc(wide)) of a \(Int(now.field.rounded()))° view").font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
        .monospacedDigit().frame(width: 236, alignment: .leading).sceneCard(padding: 10).accessibilityElement(children: .combine)
    }
    private func bar(_ width: Double, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(text).font(.system(size: 12.5, weight: .semibold))
            Path { p in
                p.move(to: CGPoint(x: 1, y: 0)); p.addLine(to: CGPoint(x: 1, y: 8)); p.move(to: CGPoint(x: 1, y: 4)); p.addLine(to: CGPoint(x: width, y: 4)); p.move(to: CGPoint(x: width, y: 0)); p.addLine(to: CGPoint(x: width, y: 8))
                p.move(to: CGPoint(x: width / 2, y: 2)); p.addLine(to: CGPoint(x: width / 2, y: 6))
            }.stroke(Theme.accent, lineWidth: 2).frame(height: 8)
        }
    }
}
