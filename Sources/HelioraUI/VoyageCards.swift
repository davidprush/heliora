import HelioraCore
import simd
import SwiftUI

/// A stated value with a small caption.
struct Stat: View {
    let name: String, value: String
    var tint: Color?
    init(_ name: String, _ value: String, tint: Color? = nil) { self.name = name; self.value = value; self.tint = tint }
    var body: some View {
        VStack(alignment: .leading, spacing: 2) { Caption(name); Text(value).font(.system(size: 14, weight: .semibold)).monospacedDigit().foregroundStyle(tint ?? .primary).lineLimit(1).minimumScaleFactor(0.7) }
            .accessibilityElement(children: .combine)
    }
}

/// Where a voyage stands, with what the flight computer does next.
struct VoyageCard: View {
    @ObservedObject var model: AppModel
    @ObservedObject var store: TelemetryStore
    var body: some View {
        let sim = model.simulation
        VStack(alignment: .leading, spacing: 6) {
            if let v = sim.voyage {
                HStack { Caption(v.plan.kind.title, gold: true); Spacer(); Text("Leg \(v.leg + 1) of \(v.plan.bodies.count - 1)").font(.system(size: 11)).foregroundStyle(.secondary) }
                Text(v.plan.station.map { "To \($0.name)" } ?? "\(v.from.name) → \(v.to.name)").font(.system(size: 14, weight: .semibold))
                Row("Now", v.correction != nil ? "Course correction" : v.phase.title, tint: v.isBurning ? Theme.gold : Theme.ice)
                Row(v.nextTitle, "in " + Readout.duration(max(0, v.nextEvent - sim.time)))
                Row(v.plan.station == nil ? "Arrives at \(v.plan.destination.name)" : "Arrives", "in " + Readout.duration(max(0, v.plan.arrival - sim.time)))
                Meter(value: ((sim.time - v.started) / max(1, v.plan.arrival - v.started)), colors: [Theme.green, Theme.ice])
                Row("Δv used", Readout.speed(v.spent))
                ForEach(v.passes.prefix(v.leg), id: \.time) { p in Row("Passed \(p.body.name)", "\(Readout.distance(p.closest - Catalog.body(p.body).radius)) · \(String(format: "%.0f°", p.turn.degrees))") }
                HStack(spacing: 6) {
                    ActionButton("Skip ahead", icon: "forward.end.fill", primary: true) { model.order(.skipCoast) }.disabled(v.isBurning)
                    ActionButton("Cancel", icon: "xmark") { model.order(.cancelVoyage) }
                }
            } else if let r = model.report {
                let plan = r.voyage.plan
                HStack {
                    Caption(plan.station == nil ? "Voyage complete" : "Rendezvous complete", gold: true); Spacer()
                    Button { model.closedReport = r.arrival } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).padding(3).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel("Close the report")
                }
                Text(plan.station.map(\.name) ?? plan.bodies.map(\.name).joined(separator: " → ")).font(.system(size: 13, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                Row("Travel time", Readout.duration(r.arrival - plan.departure))
                Row("Δv used", Readout.speed(r.voyage.spent))
                ForEach(r.voyage.passes, id: \.time) { p in Row("\(p.body.name) gave", Readout.speed((p.sunAfter - p.sunBefore).length - p.burn), tint: Theme.green) }
                if plan.station == nil { Row("Orbit", "\(Readout.distance(r.periapsis)) × \(Readout.distance(r.apoapsis))") }
            }
        }
    }
}

// MARK: Docking

/// The approach instrument: the port as the pilot sees it from the nose, with range and rates.
struct DockingHUD: View {
    @ObservedObject var model: AppModel
    @ObservedObject var store: TelemetryStore
    var body: some View {
        let sim = model.simulation
        if let d = sim.docking, let r = sim.dockingReadings {
            VStack(alignment: .leading, spacing: 6) {
                Caption(d.station.name, gold: true)
                DockingScope(r: r, captured: d.isCaptured).frame(height: 148)
                Row("Phase", d.phase.title, tint: d.isCaptured ? Theme.green : Theme.ice)
                if d.isCaptured {
                    Text(d.phase == .hard ? "Latches closed. The ship rides with the station." : "Rings joined. Drawing in.").font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                } else {
                    Row("Range", DockingHUD.length(r.range))
                    Row("Closing rate", DockingHUD.rate(r.closing), tint: r.range > 0.1 || r.isSafeSpeed ? nil : Theme.red)
                    Row("Off the axis", DockingHUD.length(simd_length(r.lateral)), tint: simd_length(r.lateral) <= DockingLimits.lateral ? Theme.green : Theme.gold)
                    Row("Attitude error", String(format: "%.1f°", r.angle), tint: r.angle <= DockingLimits.angle ? Theme.green : Theme.gold)
                    Row("Roll", String(format: "%.1f°", abs(r.roll) < 0.05 ? 0 : r.roll))
                }
                if d.isCaptured { ActionButton("Undock", icon: "arrow.uturn.backward", primary: d.phase == .hard) { model.order(.undock) }.disabled(d.phase != .hard) } else {
                    ActionButton(d.isGuided ? "Stop guidance" : "Dock on autopilot", icon: d.isGuided ? "hand.raised" : "scope", primary: !d.isGuided) { model.order(.dock(!d.isGuided)) }.disabled(sim.voyage != nil)
                }
            }.hudCard()
        }
    }
    static func length(_ km: Double) -> String { abs(km) < 1 ? String(format: abs(km) < 0.1 ? "%.2f m" : "%.0f m", km * 1000) : Readout.distance(km) }
    static func rate(_ kms: Double) -> String { abs(kms) < 0.1 ? String(format: "%.2f m/s", abs(kms) < 5e-6 ? 0 : kms * 1000) : Readout.speed(kms) }
}

private struct DockingScope: View {
    let r: DockingReadings, captured: Bool
    var body: some View {
        Canvas { c, size in
            let mid = CGPoint(x: size.width / 2, y: size.height / 2), rim = min(size.width, size.height) / 2 - 3
            func ring(_ at: CGPoint, _ q: Double) -> Path { Path(ellipseIn: CGRect(x: at.x - q, y: at.y - q, width: q * 2, height: q * 2)) }
            let ok = captured || r.isAligned, tint = ok ? Theme.green : Theme.ice
            c.fill(ring(mid, rim), with: .color(Color(red: 0.02, green: 0.05, blue: 0.09)))
            for k in [1.0, 0.66, 0.33] { c.stroke(ring(mid, rim * k), with: .color(.primary.opacity(k == 1 ? 0.35 : 0.14)), lineWidth: 1) }
            var cross = Path()
            cross.move(to: CGPoint(x: mid.x - rim, y: mid.y)); cross.addLine(to: CGPoint(x: mid.x + rim, y: mid.y)); cross.move(to: CGPoint(x: mid.x, y: mid.y - rim)); cross.addLine(to: CGPoint(x: mid.x, y: mid.y + rim))
            c.stroke(cross, with: .color(.primary.opacity(0.16)), lineWidth: 1)
            // The port's offset on a scale that opens up near the centre: 10 cm to 1 km.
            func spread(_ v: SIMD2<Double>) -> CGPoint {
                let l = simd_length(v) * 1000, q = l < 1e-6 ? 0 : (log10(1 + l / 0.1) / 4).clamped(0, 1) * rim
                return l < 1e-6 ? mid : CGPoint(x: mid.x - v.x * 1000 / l * q, y: mid.y + v.y * 1000 / l * q)
            }
            let port = captured ? mid : spread(r.lateral), size0 = (6 + 16 * exp(-r.range / 0.05))
            c.stroke(ring(port, size0), with: .color(tint), lineWidth: 2.2)
            c.stroke(ring(port, size0 * 0.55), with: .color(tint.opacity(0.7)), lineWidth: 1.2)
            // Drift of the port against the nose.
            if !captured, simd_length(r.drift) > 2e-6 { var a = Path(); a.move(to: port); let l = min(rim * 0.5, simd_length(r.drift) * 1000 * 60); let u = r.drift / simd_length(r.drift); a.addLine(to: CGPoint(x: port.x - u.x * l, y: port.y + u.y * l)); c.stroke(a, with: .color(Theme.gold), lineWidth: 1.6) }
            // The nose, with its roll.
            let nose = captured ? mid : CGPoint(x: mid.x + (r.pointing.x / 30).clamped(-1, 1) * rim, y: mid.y - (r.pointing.y / 30).clamped(-1, 1) * rim), t = captured ? 0 : r.roll.radians
            var mark = Path()
            for a in [0.0, .pi / 2, .pi, 1.5 * .pi] { let u = CGPoint(x: sin(a + t), y: -cos(a + t)); mark.move(to: CGPoint(x: nose.x + u.x * 5, y: nose.y + u.y * 5)); mark.addLine(to: CGPoint(x: nose.x + u.x * (a == 0 ? 17 : 12), y: nose.y + u.y * (a == 0 ? 17 : 12))) }
            c.stroke(mark, with: .color(Theme.gold), lineWidth: 1.8)
        }
        .accessibilityLabel("Docking scope")
    }
}

/// The stations, with ways to reach them.
struct DockingPanel: View {
    @ObservedObject var model: AppModel
    @ObservedObject var store: TelemetryStore
    var body: some View {
        let sim = model.simulation
        VStack(alignment: .leading, spacing: 8) {
            Caption("Stations")
            ForEach(Station.table) { s in
                let on = sim.docking?.station == s.id, here = sim.ship.reference == s.body
                Button { model.chooseStation(on ? nil : s.id) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack { Text(s.name).fontWeight(.semibold); Spacer(minLength: 2); Text(here ? Readout.distance(sim.dockingReadings(s.id).range) : s.body.name).monospacedDigit().foregroundStyle(.secondary) }
                        Text("\(s.body.name) orbit · \(Readout.distance(s.altitude)) · \(Readout.duration(s.period))").font(.system(size: 10.5)).foregroundStyle(.secondary)
                    }
                    .font(.system(size: 12)).padding(.horizontal, 8).padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 7).fill(on ? Theme.accent.opacity(0.38) : Color.primary.opacity(0.05))).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
            if let d = sim.docking {
                let s = d.station.station
                Text(s.summary).font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if sim.ship.reference == s.body { ActionButton("Fly to the station", icon: "location.north.line.fill", primary: true) { model.meetStation(d.station) }.disabled(sim.voyage != nil || sim.isDocked) }
                ActionButton("Start beside the port", icon: "arrow.right.to.line") { model.placeAtStation(d.station) }.disabled(sim.isDocked || sim.voyage != nil)
                Text("Capture needs under \(DockingHUD.rate(DockingLimits.closing)) closing, \(Int(DockingLimits.lateral * 1e5)) cm off the axis and \(Int(DockingLimits.angle))° of attitude error.").font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else { Text("Choose a station to turn on the docking guide.").font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        }.hudCard()
    }
}

// MARK: Probes

struct ProbePanel: View {
    @ObservedObject var model: AppModel
    @ObservedObject var store: TelemetryStore
    var body: some View {
        let sim = model.simulation, probes = sim.fleet?.probes ?? []
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 7) {
                HStack { Caption("Release a probe"); Spacer(); Text("\(probes.count) of \(Probe.limit) out").font(.system(size: 11)).foregroundStyle(.secondary) }
                LazyVGrid(columns: [GridItem(spacing: 5), GridItem()], spacing: 5) {
                    ForEach(ProbeAim.directions, id: \.self) { a in aim(a, a.title) }
                    if sim.target != .sol, sim.target != sim.ship.reference { aim(.flyby(sim.target), "Pass \(sim.target.name)") }
                }
                if case .flyby(let id) = model.probeAim {
                    Text("The kick stage aims for a close pass of \(id.name) and uses the speed that takes.").font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                } else {
                    HStack(spacing: 8) {
                        Text("Speed").font(.system(size: 12)).foregroundStyle(.secondary)
                        Slider(value: $model.probeSpeed, in: 0...Probe.kick).controlSize(.small)
                        Text(Readout.speed(model.probeSpeed)).font(.system(size: 11.5, weight: .semibold)).monospacedDigit().frame(width: 62, alignment: .trailing)
                    }
                }
                ActionButton("Release", icon: "paperplane.fill", primary: true) { model.launchProbe() }.disabled(probes.count >= Probe.limit)
            }.hudCard()
            if !probes.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Caption("Probes out")
                    ForEach(probes) { p in
                        let on = sim.fleet?.selected == p.id
                        Button { model.order(.selectProbe(on ? nil : p.id)) } label: {
                            HStack(spacing: 6) {
                                Image(systemName: p.isActive ? "dot.radiowaves.left.and.right" : "xmark.circle").font(.system(size: 10, weight: .bold)).foregroundStyle(p.isActive ? Color(red: 0.86, green: 0.70, blue: 1) : Theme.red).frame(width: 14)
                                Text(p.name).fontWeight(on ? .semibold : .regular)
                                Spacer(minLength: 2)
                                Text(p.impact.map { "Hit \($0.name)" } ?? Readout.distance(sim.telemetry(of: p).rangeToShip)).monospacedDigit().foregroundStyle(.secondary)
                            }.font(.system(size: 11.5)).padding(.horizontal, 5).padding(.vertical, 3)
                                .background(RoundedRectangle(cornerRadius: 5).fill(on ? Theme.accent.opacity(0.35) : .clear)).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                    if let p = probes.first(where: { $0.id == sim.fleet?.selected }) { details(p, sim) }
                }.hudCard()
            }
        }
    }
    private func aim(_ a: ProbeAim, _ name: String) -> some View {
        let on = model.probeAim == a
        return Button { model.probeAim = a } label: {
            Text(name).font(.system(size: 11, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal, 6).padding(.vertical, 5).frame(maxWidth: .infinity)
                .background(RoundedRectangle(cornerRadius: 6).fill(on ? Theme.accent : Color.primary.opacity(0.08))).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
    @ViewBuilder private func details(_ p: Probe, _ sim: Simulation) -> some View {
        Divider()
        if p.isActive {
            let t = sim.telemetry(of: p)
            SmallRow("Near", t.reference.name); SmallRow("Altitude", Readout.distance(t.altitude)); SmallRow("Speed", Readout.speed(t.speed))
            SmallRow("Range to Earth", Readout.distance(t.rangeToEarth)); SmallRow("Signal delay", Readout.lightTime(t.signalDelay)); SmallRow("Temperature", String(format: "%.0f K", t.temperature))
            SmallRow("Data now", String(format: "%.2f Mb/s", t.dataRate))
            if let push = t.push, let drift = t.drift { SmallRow("Push of sunlight", push > 0 ? Readout.push(push) : "None, in shadow"); SmallRow("Carried by sunlight", Readout.distance(drift)) }
        }
        SmallRow("Out for", Readout.duration(sim.time - p.launched)); SmallRow("Aim", p.aim.title)
        SmallRow("Science data", p.data >= 1000 ? Readout.grouped(p.data / 1000, digits: 1) + " Gb" : Readout.grouped(p.data) + " Mb")
        ForEach(p.passes.suffix(3), id: \.time) { x in SmallRow("Closest, \(x.body.name)", "\(Readout.distance(x.altitude)) · \(Readout.speed(x.speed))") }
        ActionButton("Remove", icon: "trash") { model.order(.removeProbe(p.id)) }.padding(.top, 3)
    }
}
