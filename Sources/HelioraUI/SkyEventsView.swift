import HelioraCore
import HelioraMetal
import SwiftUI

/// Upcoming eclipses, transits, oppositions and comet returns, with a sketch of the chosen one.
struct EventsPage: View {
    @ObservedObject var model: AppModel
    @ObservedObject var store: TelemetryStore
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let now = model.simulation.time, picked = model.pickedEvent ?? model.events.first
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                HStack { Caption("Next events after \(day(now))"); Spacer(); Text("Predicted by the flight ephemeris").font(.system(size: 11)).foregroundStyle(.secondary) }.padding(.bottom, 2)
                if model.events.isEmpty { Text("Looking ahead…").font(.system(size: 12)).foregroundStyle(.secondary) }
                ForEach(model.events) { e in row(e, now, on: e.id == picked?.id) }
                Spacer(minLength: 0)
            }.fillFrame().card(padding: 12)
            if let picked { EventSketch(event: picked, model: model).frame(width: 330) }
        }
        .onAppear { model.refreshEvents() }
    }

    static func icon(_ k: SkyEvent.Kind) -> String {
        switch k {
        case .lunarEclipse: "moon.fill"
        case .solarEclipse: "sun.max.trianglebadge.exclamationmark"
        case .shadowTransit: "circle.inset.filled"
        case .transit: "sun.max"
        case .opposition: "arrow.left.and.right"
        case .perihelion: "sparkles"
        }
    }
    private func day(_ t: SimulationTime) -> String { String(t.label.prefix { $0 != "·" }).trimmingCharacters(in: .whitespaces) }

    private func row(_ e: SkyEvent, _ now: SimulationTime, on: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: e.kind == .solarEclipse ? "sun.max.fill" : EventsPage.icon(e.kind)).font(.system(size: 14)).foregroundStyle(e.kind == .lunarEclipse ? Color(red: 0.86, green: 0.42, blue: 0.24) : Theme.goldText(scheme)).frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(e.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text(e.detail).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 1) {
                Text(String(e.time.label.dropLast(3))).font(.system(size: 12, weight: .medium)).monospacedDigit()
                Text("in " + Readout.duration(e.time - now)).font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit()
            }.fixedSize()
            ActionButton("Jump") { model.jump(to: e) }.frame(width: 62).help("Sets the clock to the event")
            ActionButton("Watch", icon: "eye.fill", primary: on) { model.watch(e) }.frame(width: 88).help("Sets the clock and moves the ship to a good view")
        }
        .padding(.horizontal, 8).frame(maxHeight: 48)
        .background(RoundedRectangle(cornerRadius: 8).fill(on ? Theme.accent.opacity(0.16) : Color.primary.opacity(0.035)))
        .contentShape(Rectangle()).onTapGesture { model.pickedEvent = e }
    }
}

/// How the bodies stand at the event.
private struct EventSketch: View {
    let event: SkyEvent
    let model: AppModel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let sky = EphemerisSnapshot(time: event.time)
        VStack(alignment: .leading, spacing: 7) {
            Caption(event.title, gold: true)
            Text(event.time.label).font(.system(size: 14, weight: .semibold)).monospacedDigit()
            if event.isShadow, let other = event.other {
                let a = Eclipse.alignment(of: other, on: event.body, occluderAt: sky[other].position, bodyAt: sky[event.body].position), report = ShadowReport(occluder: other, body: event.body, alignment: a)
                ShadowDiagram(report: report, isDark: scheme == .dark).frame(height: 130)
                Text("Left: Sun and \(other.name), a sketch. Right: the shadow at \(event.body.name), to scale.").font(.system(size: 10.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Divider()
                Row("Deepest shadow", a.region.rawValue.capitalized)
                Row(a.umbra > 0 ? "Umbra width" : "Antumbra width", Readout.distance(abs(a.umbra) * 2))
                Row("Penumbra width", Readout.distance(a.penumbra * 2))
                Row("\(event.body.name) width", Readout.distance(a.radius * 2))
                Row("Axis misses centre by", Readout.distance(a.miss))
                Row("\(other.name) to \(event.body.name)", Readout.distance((sky[other].position - sky[event.body].position).length))
            } else {
                OrbitSketch(event: event, sky: sky).frame(height: 210)
                Text("Seen from the north. Distances are squeezed, directions are true.").font(.system(size: 10.5)).foregroundStyle(.secondary)
                Divider()
                let id = event.kind == .transit ? event.other! : event.body, seen = Observation(of: id, from: sky[.earth].position, in: sky)
                Row("From the Earth", Readout.distance(seen.range))
                Row("From the Sun", Readout.distance(seen.sunDistance))
                Row("Light time", Readout.lightTime(seen.lightTime))
                Row("Apparent width", Readout.arc(seen.angularDiameter))
                Row("Phase angle", Readout.phase(seen.phase))
            }
            Spacer(minLength: 0)
            Text("Moon and comet positions so far ahead are illustrative, so real dates will differ.").font(.system(size: 10.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .fillFrame().card()
    }
}

extension SkyEvent { var isShadow: Bool { [.lunarEclipse, .solarEclipse, .shadowTransit].contains(kind) } }

private struct OrbitSketch: View {
    let event: SkyEvent, sky: EphemerisSnapshot
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Canvas { c, size in
            let id = event.kind == .transit ? event.other! : event.body, ids = id == .earth ? [id] : [BodyID.earth, id]
            let paths = ids.map { Ephemeris.orbitPath(of: Catalog.body($0), at: sky.time, segments: 160).map(SceneBuilder.orreryPoint) }, reach = paths.joined().map { hypot($0.x, $0.y) }.max() ?? 1
            let k = (min(size.width, size.height) / 2 - 12) / reach, m = CGPoint(x: size.width / 2, y: size.height / 2)
            func at(_ v: Vec3) -> CGPoint { CGPoint(x: m.x + v.x * k, y: m.y - v.y * k) }
            for (i, path) in paths.enumerated() {
                var p = Path()
                p.addLines(path.map(at))
                let t = BodyAppearance.of(ids[i]).tint, tint = Color(red: Double(t.x), green: Double(t.y), blue: Double(t.z))
                c.stroke(p, with: .color(tint.opacity(scheme == .dark ? 0.6 : 0.9)), lineWidth: 1.2)
                let q = at(SceneBuilder.orreryPoint(sky[ids[i]].position))
                c.fill(Path(ellipseIn: CGRect(x: q.x - 4, y: q.y - 4, width: 8, height: 8)), with: .color(tint))
                c.draw(Text(ids[i].name).font(.system(size: 10, weight: .medium)), at: CGPoint(x: q.x, y: q.y + 12))
            }
            c.fill(Path(ellipseIn: CGRect(x: m.x - 6, y: m.y - 6, width: 12, height: 12)), with: .color(Theme.gold))
        }
    }
}
