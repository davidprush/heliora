import HelioraCore
import HelioraMetal
import SwiftUI

extension Readout {
    /// Height over the ground: metres when low, km when high.
    static func height(_ km: Double) -> String { !km.isFinite ? "—" : abs(km) < 10 ? "\(Int((km * 1000).rounded()).formatted()) m" : distance(km) }
    static func climb(_ metresPerSecond: Double) -> String { String(format: abs(metresPerSecond) < 100 ? "%+.1f m/s" : "%+.0f m/s", metresPerSecond) }
    static func coordinates(_ p: SurfacePoint) -> String {
        let east = p.longitude > 180 ? p.longitude - 360 : p.longitude
        return String(format: "%.2f° %@  %.2f° %@", abs(p.latitude), p.latitude < 0 ? "S" : "N", abs(east), east < 0 ? "W" : "E")
    }
}

/// Everything a pilot needs close to the ground. It takes the telescope's place there.
struct SurfaceCard: View {
    @ObservedObject var model: AppModel
    let t: Telemetry

    var body: some View {
        let r = t.readings, low = r.clearance < 0.3 && !r.isLanded, fast = low && r.verticalSpeed < -4
        VStack(alignment: .leading, spacing: 5) {
            HStack { Caption("\(t.reference.name) · \(r.regime.title)", gold: true); Spacer(); if let a = t.surface.assist { Text(a.title).font(.system(size: 10.5, weight: .bold)).foregroundStyle(Theme.ice).lineLimit(1) } }
            HStack(alignment: .firstTextBaseline) {
                Text(r.isLanded ? "On the ground" : Readout.height(r.clearance)).font(.system(size: 23, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 4)
                if !r.isLanded { Text(Readout.climb(r.verticalSpeed)).font(.system(size: 14, weight: .bold)).monospacedDigit().foregroundStyle(fast ? Theme.red : r.verticalSpeed < -0.05 ? Theme.gold : Theme.ice).lineLimit(1) }
            }
            Text(r.isLanded ? "Radar altimeter at rest" : "Radar altitude · vertical speed").font(.system(size: 10.5)).foregroundStyle(.secondary)
            if !r.isLanded { Row("Ground speed", Readout.speed(r.groundSpeed / 1000)) }
            if r.airDensity > 0 {
                if !r.isLanded {
                    Row("Mach", String(format: "%.2f", r.mach))
                    Row("Air load Q", String(format: "%.1f kPa", r.dynamicPressure), tint: r.dynamicPressure > Aerodynamics.pressureLimit * 0.75 ? Theme.red : r.dynamicPressure > Aerodynamics.pressureLimit * 0.45 ? Theme.gold : nil)
                    Meter(value: r.heating / Aerodynamics.heatLimit, colors: r.heating > Aerodynamics.heatLimit * 0.7 ? [Theme.gold, Theme.red] : [Theme.ice, Theme.gold])
                    Row("Entry heat", String(format: "%.2f MW/m²", r.heating), tint: r.heating > Aerodynamics.heatLimit * 0.7 ? Theme.red : nil)
                }
                if r.mach > 1.2 { Row("Heat shield", String(format: "%.0f K", t.entry.wall)); Row("Shock gas", String(format: "%.0f K", t.entry.gas)) }
                if t.station == nil { Row("Outside", r.pressure < 0.01 ? String(format: "%.2f mbar", r.pressure * 1000) : String(format: "%.2f bar", r.pressure)) }
            }
            if r.clearance < 5 { Row("Slope below", r.isOverSea ? "Sea" : String(format: "%.1f°", r.slope), tint: r.isOverSea ? Theme.ice : r.slope > 12 ? Theme.red : r.slope > 7 ? Theme.gold : Theme.green) }
            if let s = t.station { StationRows(station: s); Row("Ground height", s.groundText) }
            Row("Position", Readout.coordinates(r.point))
            if t.surface.gearHealth < 0.995 { Row("Landing gear", "\(Int((t.surface.gearHealth * 100).rounded()))% sound", tint: t.surface.gearHealth < 0.5 ? Theme.red : Theme.gold) }
            if r.clearance < 3, !r.isLanded { LandingGuide(t: t).frame(height: 104).padding(.top, 2) }
        }
        .hudCard()
    }
}

/// Drift over the ground seen from above, with the rate of descent beside it.
struct LandingGuide: View {
    let t: Telemetry
    var body: some View {
        Canvas { c, size in
            let r = t.readings, radius = size.height / 2 - 4, o = CGPoint(x: radius + 6, y: size.height / 2)
            // Rings at 2 and 10 m/s on a scale that opens out near zero.
            func reach(_ v: Double) -> Double { radius * min(1, sqrt(abs(v) / 25)) }
            func ring(_ q: Double, _ color: Color, _ w: Double) { c.stroke(Path(ellipseIn: CGRect(x: o.x - q, y: o.y - q, width: 2 * q, height: 2 * q)), with: .color(color), lineWidth: w) }
            c.fill(Path(ellipseIn: CGRect(x: o.x - radius, y: o.y - radius, width: 2 * radius, height: 2 * radius)), with: .color(.primary.opacity(0.05)))
            ring(radius, .primary.opacity(0.35), 1); ring(reach(10), .primary.opacity(0.22), 0.8)
            let calm = r.groundSpeed < 2
            ring(reach(2), calm ? Theme.green : Theme.gold, 1.6)
            var cross = Path()
            cross.move(to: CGPoint(x: o.x - radius, y: o.y)); cross.addLine(to: CGPoint(x: o.x + radius, y: o.y)); cross.move(to: CGPoint(x: o.x, y: o.y - radius)); cross.addLine(to: CGPoint(x: o.x, y: o.y + radius))
            c.stroke(cross, with: .color(.primary.opacity(0.16)), lineWidth: 0.8)
            let a = (r.course - r.heading).radians, d = reach(r.groundSpeed), p = CGPoint(x: o.x + sin(a) * d, y: o.y - cos(a) * d)
            c.stroke(Path { $0.move(to: o); $0.addLine(to: p) }, with: .color(calm ? Theme.green : Theme.gold), lineWidth: 2)
            c.fill(Path(ellipseIn: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)), with: .color(calm ? Theme.green : Theme.gold))
            // Rate of descent: the green part is a soft touchdown for the height.
            let x = o.x + radius + 24, top = o.y - radius, height = 2 * radius, limit = max(1.6, min(60, r.clearance * 1000 * 0.22)), full = limit * 2
            c.fill(Path(roundedRect: CGRect(x: x, y: top, width: 9, height: height), cornerRadius: 4), with: .color(.primary.opacity(0.10)))
            c.fill(Path(roundedRect: CGRect(x: x, y: top, width: 9, height: height / 2), cornerRadius: 4), with: .color(Theme.green.opacity(0.45)))
            let y = top + height * min(1, max(0, -r.verticalSpeed / full)), good = -r.verticalSpeed <= limit
            c.fill(Path { $0.move(to: CGPoint(x: x - 3, y: y)); $0.addLine(to: CGPoint(x: x - 11, y: y - 5)); $0.addLine(to: CGPoint(x: x - 11, y: y + 5)); $0.closeSubpath() }, with: .color(good ? Theme.green : Theme.red))
            func note(_ s: String, _ at: CGPoint, _ color: Color = .primary.opacity(0.7)) { c.draw(Text(s).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(color), at: at, anchor: .leading) }
            note("Drift", CGPoint(x: x + 20, y: top + 8)); note(String(format: "%.1f m/s", r.groundSpeed), CGPoint(x: x + 20, y: top + 21), calm ? Theme.green : Theme.gold)
            note("Descent", CGPoint(x: x + 20, y: top + 42)); note(String(format: "%.1f m/s", max(0, -r.verticalSpeed)), CGPoint(x: x + 20, y: top + 55), good ? Theme.green : Theme.red)
            note(t.surface.gearExtension > 0.99 ? "Gear locked" : t.surface.gearExtension > 0.01 ? "Gear moving" : "Gear up", CGPoint(x: x + 20, y: top + 80), t.surface.gearExtension > 0.99 ? Theme.green : r.clearance < 0.3 ? Theme.red : .primary.opacity(0.7))
        }.accessibilityLabel("Landing guide")
    }
}

/// The left column's surface page: lift assists and the named places of a world.
struct SurfacePanel: View {
    @ObservedObject var model: AppModel
    let t: Telemetry

    /// The body below when the ship is near its ground, or else the target when it has ground.
    static func world(_ t: Telemetry) -> BodyID { !Landmark.on(t.reference).isEmpty && (t.surface.isLanded || t.readings.clearance < 400) || t.reference == .saturn ? t.reference : GroundModel.of(t.target) != nil && t.target != t.reference && !Landmark.on(t.target).isEmpty ? t.target : t.reference }

    var body: some View {
        let world = model.surfaceWorld ?? SurfacePanel.world(t), places = Landmark.on(world), landed = t.surface.isLanded, here = world == t.reference
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                Caption("Lift engines and gear")
                HStack(spacing: 5) {
                    chip(t.surface.gearDown ? "Gear down" : "Gear up", on: t.surface.gearDown) { model.perform(.toggleGear) }
                    chip("Hover", on: isHovering) { model.perform(.hover) }
                    Spacer(minLength: 0)
                }
                HStack(spacing: 5) {
                    if landed { chip("Take off", on: false) { model.perform(.takeOff) } } else { chip("Land below", on: isLanding) { model.perform(.land) } }
                    chip("Climb to orbit", on: isClimbing) { model.perform(.ascend) }
                    Spacer(minLength: 0)
                }
                if landed { HStack(spacing: 5) { chip("Walk outside", on: false) { model.goOutside(.walk) }; chip("Take the rover", on: false) { model.goOutside(.rover) }; Spacer(minLength: 0) } }
            }.hudCard(padding: 10)
            RoverAndBeaconsSection(model: model, t: t)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Caption("Places on \(world.name)", gold: true)
                    Spacer(minLength: 0)
                    Menu {
                        ForEach(Catalog.bodies.filter { !Landmark.on($0.id).isEmpty || $0.id == .saturn }) { b in Button(b.name) { model.surfaceWorld = b.id; model.pickedPlace = nil } }
                    } label: { Image(systemName: "globe").font(.system(size: 11, weight: .semibold)) }.menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Choose a world")
                }
                if places.isEmpty { Text("No ground here to land on. The ship floats near the cloud tops.").font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                if world == .saturn { HStack(spacing: 5) { chip("Fly among the ring ice", on: false) { model.visitRings() }; Spacer(minLength: 0) }.padding(.top, 3) }
                ForEach(model.simulation.rover.isDeployed ? Array(places.prefix(2)) : places) { p in row(p, here: here) }
                if let p = places.first(where: { $0.id == model.pickedPlace }) {
                    Divider().padding(.vertical, 3)
                    Text(p.note).font(.system(size: 11)).foregroundStyle(.primary.opacity(0.82)).fixedSize(horizontal: false, vertical: true)
                    Text(p.coordinates).font(.system(size: 10.5)).monospacedDigit().foregroundStyle(.secondary)
                    HStack(spacing: 5) {
                        chip("Go there", on: false) { model.visit(p) }
                        chip("By day", on: false) { model.goByDay(p) }
                        if here, !landed { chip("Land here", on: false) { model.land(at: p) } }
                        Spacer(minLength: 0)
                    }.padding(.top, 3)
                    if HeightField.of(p.body) != nil { HStack(spacing: 5) { chip("Explore on foot", on: false) { model.goOutside(.walk, at: p) }; chip("By rover", on: false) { model.goOutside(.rover, at: p) }; Spacer(minLength: 0) } }
                }
            }.hudCard(padding: 10)
            Spacer(minLength: 0)
            FlightStrip(t: t)
        }
    }

    private var isHovering: Bool { if case .hover = t.surface.assist { true } else { false } }
    private var isLanding: Bool { if case .land = t.surface.assist { true } else { false } }
    private var isClimbing: Bool { if case .ascend = t.surface.assist { true } else { false } }

    private func row(_ p: Landmark, here: Bool) -> some View {
        let on = model.pickedPlace == p.id, far = here && t.readings.clearance.isFinite ? acos(SurfacePoint(p).direction.dot(t.readings.point.direction).clamped(-1, 1)) * Catalog.body(t.reference).radius : nil
        return Button { model.pickedPlace = on ? nil : p.id } label: {
            HStack(spacing: 6) {
                Image(systemName: SurfacePanel.symbol(p.kind)).font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.gold).frame(width: 13)
                Text(p.name).fontWeight(on ? .semibold : .regular).lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength: 4)
                Text(far.map(Readout.distance) ?? p.kind.rawValue).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
            }
            .font(.system(size: 11.5)).padding(.horizontal, 5).padding(.vertical, 2.5)
            .background(RoundedRectangle(cornerRadius: 5).fill(on ? Theme.accent.opacity(0.42) : .clear)).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    static func symbol(_ k: Landmark.Kind) -> String {
        switch k {
        case .crater, .basin: "circle.circle"
        case .mountain: "mountain.2.fill"
        case .volcano: "flame.fill"
        case .canyon, .ridge: "water.waves"
        case .sea: "drop.fill"
        case .ice, .chaos: "snowflake"
        case .site: "flag.fill"
        default: "square.dashed"
        }
    }

    private func chip(_ text: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text).font(.system(size: 11, weight: .semibold)).lineLimit(1).fixedSize().padding(.horizontal, 8).padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 6).fill(on ? Theme.accent : .primary.opacity(0.08))).overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.primary.opacity(on ? 0 : 0.14))).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
