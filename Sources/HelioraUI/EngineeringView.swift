import HelioraCore
import HelioraMetal
import SwiftUI

struct EngineeringView: View {
    @ObservedObject var model: AppModel
    var body: some View { EngineeringPage(model: model, store: model.telemetry).padding(12) }
}

private struct EngineeringPage: View {
    @ObservedObject var model: AppModel
    @ObservedObject var store: TelemetryStore
    @Environment(\.colorScheme) private var scheme
    @State private var picture: (key: String, image: CGImage, pose: CameraPose)?

    @State private var picked = Compartment.reactor

    private struct Callout { let title, detail: String; let anchor: Vec3; let left: Bool; let row: Int; let parts: [Compartment] }
    /// Free Flight has no mounts, so the same place on the hull shows its keel.
    private var callouts: [Callout] { model.simulation.systems.rules.hasSystems ? EngineeringPage.systemsCallouts : EngineeringPage.plainCallouts }
    private static let plainCallouts = systemsCallouts.map { $0.parts == [.mountSpinal] ? Callout(title: "Dorsal keel", detail: "Carries thrust from nozzle to nose", anchor: $0.anchor, left: true, row: 1, parts: [.structure]) : $0 }
    private static let systemsCallouts: [Callout] = [
        Callout(title: "Faceted canopy", detail: "Flight deck behind white armour", anchor: [-3, 2.2, 5.3], left: true, row: 0, parts: [.flightDeck]),
        Callout(title: "Torch and nozzle", detail: "Three coil rings, blue-white plume", anchor: [-35, 2.5, 3.6], left: false, row: 0, parts: [.nozzle]),
        Callout(title: "Graphene radiators", detail: "Six panels that glow with load", anchor: [-19, 13.5, 2.6], left: false, row: 1, parts: Compartment.radiators),
        Callout(title: "Spinal mount", detail: "Railgun hardpoint, aimed by the ship", anchor: [12, 0, 3.8], left: true, row: 1, parts: [.mountSpinal]),
        Callout(title: "Carbon-carbon chines", detail: "Frame and thermal shielding", anchor: [2, 12.4, 0.2], left: false, row: 2, parts: [.structure]),
        Callout(title: "Thruster clusters", detail: "14 ports at the bow and stern", anchor: [26, 5.4, 0.3], left: true, row: 2, parts: Compartment.thrusters)
    ]

    var body: some View {
        let t = store.now, ship = model.simulation.specification
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                GeometryReader { g in hero(g.size, t) }.card(padding: 0)
                if t.rules.hasSystems { compartments(t).frame(width: 336) } else { instruments(t, ship).frame(width: 336) }
            }
            HStack(spacing: 12) {
                panel("Rocket equation") {
                    big(Readout.speed(t.deltaV), "Δv = vₑ ln(m₀ / m₁)")
                    Row("Propellant", "\(Readout.grouped(t.propellant * ship.propellantCapacity / 1000)) of 640 t")
                    Row("Leak", t.damage.leakRate > 0 ? String(format: "%.1f kg/s", t.damage.leakRate) : "None", tint: t.damage.leakRate > 0 ? Theme.red : nil)
                    Meter(value: t.propellant)
                    Spacer(minLength: 0)
                    ActionButton(t.rules.hasSystems ? "Refuel and restock" : "Refuel", icon: "drop.fill") { model.refuel() }.disabled(t.propellant > 0.999 && t.damage.spares >= ShipDamage.fullSpares)
                }
                panel("Reactor and nozzle") {
                    big(String(format: "%.2f g", ship.acceleration(propellant: t.propellant * ship.propellantCapacity) * t.thrustFactor / Astro.standardGravity), "Full-throttle acceleration now")
                    Row("Thrust", String(format: "%.2f MN", ship.maxThrust * t.thrustFactor / 1e6), tint: t.thrustFactor < 0.999 ? warn : nil)
                    Row("Jet power", String(format: "%.2f TW", ship.jetPower * t.thrustFactor / 1e12))
                    Row("Fuel flow", String(format: "%.2f kg/s", ship.massFlow * t.thrustFactor))
                    Row("Heat limit", t.throttleLimit >= 1 ? "Full throttle" : "\(Int((t.throttleLimit * 100).rounded()))% throttle", tint: t.throttleLimit < 1 ? Theme.red : nil)
                }
                if t.rules.hasSystems { thermal(t, ship); radiators(t) } else { plainThermal(t, ship); freeFlight(t) }
            }
            .frame(height: 216)
        }
    }

    private var warn: Color { Theme.goldText(scheme) }

    private func big(_ value: String, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(size: 20, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(note).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    private func watts(_ w: Double) -> String { abs(w) >= 1e9 ? String(format: "%.2f GW", w / 1e9) : String(format: "%.1f MW", w / 1e6) }

    private func thermal(_ t: Telemetry, _ ship: ShipSpecification) -> some View {
        let b = t.thermal.budget
        return panel("Heat balance") {
            big("\(Int((t.radiatorLoad * 100).rounded()))% · \(Int(t.radiatorTemperature)) K", t.thermal.state == .nominal ? "Coolant loop, limit \(Int(ship.maxRadiatorTemperature)) K" : t.thermal.state.title)
            Meter(value: t.radiatorLoad, colors: t.radiatorLoad > 0.85 ? [Theme.gold, Theme.red] : [Theme.ice, Theme.gold])
            Row("Torch · reactor", "\(watts(b.torch)) · \(watts(b.reactor))")
            Row("Sensors · Sun", "\(watts(b.sensors + b.electronics)) · \(watts(b.sunlight))")
            Row("Radiated", "\(watts(b.radiated)) of \(watts(t.heatCapacity))")
            Row("Heat sink", "\(Int((t.thermal.sinkLevel * 100).rounded()))%" + (b.sink > 1e5 ? ", filling" : b.sink < -1e5 ? ", emptying" : ""))
        }
    }

    private func radiators(_ t: Telemetry) -> some View {
        panel("Radiators and stealth") {
            big(t.thermal.isMoving ? "Moving, \(Int((t.thermal.deployment * 100).rounded()))%" : t.thermal.deployment >= 1 ? "Extended" : t.thermal.deployment <= 0 ? "Folded" : "\(Int((t.thermal.deployment * 100).rounded()))% out", "Folded panels hide the ship and trap its heat")
            Choice(options: [(1.0, "Out"), (0.5, "Half"), (0.0, "Folded")], selection: Binding(get: { t.thermal.command }, set: { model.order(.radiators($0)) }), stretch: true)
            Row("Infrared signature", watts(t.signature))
            Row("Visible from", Readout.distance(t.exposure))
            Row("Coolant", "\(Int((t.damage.coolant * 100).rounded()))%", tint: t.damage.coolant < 0.9 ? Theme.red : nil)
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                ActionButton("Radar", icon: "dot.radiowaves.right", primary: t.radarOn) { model.order(.radar(!t.radarOn)) }
                ActionButton("Lidar", icon: "rays", primary: t.lidarOn) { model.order(.lidar(!t.lidarOn)) }
            }
        }
    }

    private func plainThermal(_ t: Telemetry, _ ship: ShipSpecification) -> some View {
        panel("Heat balance") {
            big("\(Int((t.radiatorLoad * 100).rounded()))% load", "Radiators at \(Int(t.radiatorTemperature)) K, limit \(Int(ship.maxRadiatorTemperature)) K")
            Row("At full throttle", "\(Int((ThermalModel.load(temperature: ThermalModel.equilibrium(throttle: 1, ship: ship), ship: ship) * 100).rounded()))%")
            Row("Heat rejected at limit", String(format: "%.2f GW", ship.radiatorLimit / 1e9)); Row("Radiator area", "\(Readout.grouped(ship.radiatorArea)) m²")
            Meter(value: t.radiatorLoad, colors: [Theme.ice, Theme.gold])
        }
    }
    private func freeFlight(_ t: Telemetry) -> some View {
        panel("Sunlight at the ship", gold: true) {
            big(t.sunlight.region == .sunlit ? "In sunlight" : t.sunlight.region == .penumbra ? "In half shadow" : "In shadow", t.shadedBy.map { "\($0.name) is in front of the Sun" } ?? "Nothing between the ship and the Sun")
            let sun = t.sees(.body(.sol)), flux = 1361 * pow(Astro.au / max(sun.range, 1), 2)
            Row("Sunlight", Readout.grouped(flux * t.sunlight.share) + " W/m²")
            Row("Sun distance", Readout.distance(sun.range))
            Row("Sun light time", Readout.lightTime(sun.lightTime))
            Row("Sun width", Readout.arc(sun.angularDiameter))
            Meter(value: t.sunlight.share, colors: [Theme.gold, Theme.gold])
        }
    }

    /// What the ship is and what it can see, in place of the damage panel.
    private func instruments(_ t: Telemetry, _ ship: ShipSpecification) -> some View {
        let seen = t.sees(.body(t.target)), scope = model.telescope(for: t.target)
        return VStack(alignment: .leading, spacing: 6) {
            Caption("Optical telescope", gold: true)
            Text("\(String(format: "%.1f", Telescope.aperture)) m mirror on \(t.target.name)").font(.system(size: 15, weight: .medium)).fontWidth(.expanded).lineLimit(1).minimumScaleFactor(0.8)
            Row("Smallest detail", Readout.arc(Telescope.resolution) + " at 550 nm")
            Row("Highest power", Readout.warp(Telescope.maximumMagnification))
            Row("Power now", Readout.warp(scope.magnification))
            Row("Target disc", Telescope.resolves(seen.angularDiameter) ? Readout.arc(seen.angularDiameter) : "Point source")
            Row("Detail on target", Readout.distance(seen.range * Telescope.resolution * Observation.arcsecond))
            Row("Light-time", Readout.lightTime(seen.lightTime))
            Divider().padding(.vertical, 3)
            Caption("Ship")
            Row("Length", "\(Int(ship.length)) m")
            Row("Dry mass", "\(Readout.grouped(ship.dryMass / 1000)) t")
            Row("Full mass", "\(Readout.grouped(ship.wetMass / 1000)) t")
            Row("Exhaust speed", Readout.speed(ship.exhaustVelocity))
            Row("Turn rate limit", String(format: "%.0f°/s", ship.maxSlewRate.degrees))
            Row("Thruster force", String(format: "%.0f kN", ship.rcsThrust / 1000))
            Spacer(minLength: 0)
        }
        .fillFrame().card()
    }

    // MARK: Compartments

    private func tint(_ s: CompartmentStatus) -> Color {
        if s.isIsolated { return .secondary }
        switch s.condition {
        case .nominal: return scheme == .dark ? Theme.green : Color(red: 0.06, green: 0.50, blue: 0.30)
        case .degraded: return warn
        case .critical, .lost: return scheme == .dark ? Theme.red : Color(red: 0.78, green: 0.16, blue: 0.12)
        }
    }

    private func compartments(_ t: Telemetry) -> some View {
        let s = t.damage[picked], busy = t.damage.repairing == picked
        return VStack(alignment: .leading, spacing: 7) {
            HStack { Caption("Compartments"); Spacer(); Text("Spares \(Int(t.damage.spares)) kg").font(.system(size: 11)).monospacedDigit().foregroundStyle(.secondary) }
            ForEach(Compartment.core) { line($0, t) }
            group("Radiators", Compartment.radiators, ["P1", "P2", "P3", "S1", "S2", "S3"], t)
            HStack(spacing: 10) {
                group("Thrusters", Compartment.thrusters, ["Bow P", "Bow S", "Aft P", "Aft S"], t)
                group("Mounts", Compartment.mounts, ["Spine", "Dorsal", "Belly"], t)
            }
            Divider()
            HStack {
                Text(picked.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                Spacer()
                Text(s.isIsolated ? "Sealed" : s.condition.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(tint(s))
            }
            Text(effect(picked, t)).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(2).frame(maxWidth: .infinity, minHeight: 30, alignment: .topLeading)
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                ActionButton(busy ? "Stop" : "Repair", icon: "wrench.adjustable.fill", primary: !busy && s.integrity < 1) { model.order(.repair(busy ? nil : picked)) }.disabled(s.integrity >= 1)
                ActionButton(s.isIsolated ? "Reopen" : "Seal", icon: s.isIsolated ? "lock.open.fill" : "lock.fill") { model.order(.isolate(picked, !s.isIsolated)) }
                ActionButton("Drill", icon: "burst.fill") { model.order(.damageDrill) }.help("Runs a practice hit on the ship")
            }
        }
        .fillFrame().card().disabled(!t.rules.hasSystems).opacity(t.rules.hasSystems ? 1 : 0.55)
        .onChange(of: t.damage.worst) { _, now in if let now, t.damage[picked].integrity >= 0.9 { picked = now } }
        .onAppear { if let w = store.now.damage.worst { picked = w } }
    }

    private func line(_ c: Compartment, _ t: Telemetry) -> some View {
        let s = t.damage[c]
        return Button { picked = c } label: {
            HStack(spacing: 8) {
                Text(c.title).lineLimit(1).frame(width: 138, alignment: .leading)
                Meter(value: s.integrity, colors: [tint(s), tint(s)])
                if t.damage.repairing == c { Image(systemName: "wrench.adjustable.fill").font(.system(size: 10)).foregroundStyle(Theme.accent) }
                if s.isIsolated { Image(systemName: "lock.fill").font(.system(size: 10)).foregroundStyle(.secondary) }
                Text("\(Int((s.integrity * 100).rounded()))%").fontWeight(.semibold).monospacedDigit().frame(width: 38, alignment: .trailing)
            }
            .font(.system(size: 12)).padding(.horizontal, 6).padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 6).fill(picked == c ? Theme.accent.opacity(0.22) : .clear)).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private func group(_ name: String, _ list: [Compartment], _ short: [String], _ t: Telemetry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Caption(name)
            HStack(spacing: 5) {
                ForEach(list.indices, id: \.self) { i in
                    let c = list[i], s = t.damage[c]
                    Button { picked = c } label: {
                        VStack(spacing: 2) {
                            Text(short[i]).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                            Text(s.isIsolated ? "Sealed" : "\(Int((s.integrity * 100).rounded()))").font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(tint(s)).lineLimit(1).minimumScaleFactor(0.6)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 6).fill(picked == c ? Theme.accent.opacity(0.22) : Color.primary.opacity(0.05)))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(t.damage.repairing == c ? Theme.accent : .clear))
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel("\(c.title), \(Int((s.integrity * 100).rounded())) percent")
                }
            }
        }
    }

    /// What the damage does, in one or two short sentences.
    private func effect(_ c: Compartment, _ t: Telemetry) -> String {
        let s = t.damage[c], share = Int((s.performance * 100).rounded())
        guard s.isIsolated || s.integrity < 0.9 else { return "Working normally." }
        switch c {
        case .tanks: return s.isIsolated ? "No leak. The crossfeed gives half thrust." : String(format: "Losing %.0f kg of propellant a second. Seal to stop it.", t.damage.leakRate)
        case .reactor, .nozzle: return s.isIsolated ? "The drive is off." : "Works at \(share)%. Thrust is down to \(Int((t.thrustFactor * 100).rounded()))%."
        case .avionics: return s.isIsolated || share == 0 ? "The ship is blind." : "Sensors work at \(share)%, so they see less far."
        case .structure: return "The frame limits thrust to \(Int((t.thrustFactor * 100).rounded()))%."
        case .flightDeck: return "Assisted turns are slower."
        case .mountSpinal, .mountDorsal, .mountVentral: return share > 20 ? "The mount still works." : "The mount cannot fire."
        default:
            if Compartment.thrusters.contains(c) { return "The ship turns slower and drifts off axis." }
            return s.isIsolated ? "No coolant leak. The panel gives no cooling." : "Cools at \(share)% and leaks coolant. Seal to stop the leak."
        }
    }

    private func panel(_ title: String, gold: Bool = false, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 5) { Caption(title, gold: gold); content() }.fillFrame().card()
    }

    private func render(_ size: CGSize, _ t: Telemetry) -> (key: String, image: CGImage, pose: CameraPose)? {
        guard size.width > 50, let renderer = model.renderer else { return nil }
        let throttle = (min(t.throttle, t.throttleLimit) * t.thrustFactor * 10).rounded() / 10, heat = (t.radiatorLoad * 10).rounded() / 10, out = (t.thermal.deployment * 12).rounded() / 12, panels = (0..<6).map { Int(t.damage.panelFactor($0) * 5) }, key = "\(Int(size.width))x\(Int(size.height))-\(throttle)-\(heat)-\(out)-\(panels)"
        if let p = picture, p.key == key { return p }
        var o = RenderOptions()
        o.bloom = 0.5
        let scene = model.scenes.shipPortrait(size: SIMD2(Float(size.width * 2), Float(size.height * 2)), options: o, clock: 3, yaw: 0.98, pitch: 0.46, distance: 142, throttle: t.thrustFactor > 0 && t.thermal.state != .shutdown ? throttle : 0, heat: max(heat, 0.18), systems: model.simulation.systems)
        guard let i = try? renderer.image(scene, width: Int(size.width * 2), height: Int(size.height * 2)) else { return nil }
        return (key, i, scene.pose)
    }

    @ViewBuilder private func hero(_ size: CGSize, _ t: Telemetry) -> some View {
        let shown = render(size, t)
        ZStack(alignment: .topLeading) {
            RadialGradient(colors: [Color(red: 0.03, green: 0.07, blue: 0.15), .black], center: .center, startRadius: 20, endRadius: size.width * 0.6)
            if let shown {
                Image(decorative: shown.image, scale: 2).blendMode(.screen)
                Canvas { context, _ in
                    for c in callouts {
                        guard let p = shown.pose.project(c.anchor / 1000 - shown.pose.position, aspect: size.width / size.height) else { continue }
                        let end = CGPoint(x: p.x * size.width, y: p.y * size.height), y = rowY(c.row, size) + 22, start = CGPoint(x: c.left ? 206 : size.width - 206, y: y)
                        var path = Path()
                        path.move(to: start); path.addLine(to: end)
                        context.stroke(path, with: .color(mark(c, t).opacity(0.8)), lineWidth: 1)
                        context.fill(Path(ellipseIn: CGRect(x: end.x - 3, y: end.y - 3, width: 6, height: 6)), with: .color(hurt(c, t) == nil ? .white : mark(c, t)))
                    }
                }
            }
            ForEach(callouts.indices, id: \.self) { i in
                let c = callouts[i]
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(hurt(c, t) == nil ? .white : mark(c, t)).lineLimit(1).minimumScaleFactor(0.8)
                    Text(hurt(c, t).map { "\($0.title) at \(Int((t.damage[$0].integrity * 100).rounded()))%" } ?? c.detail).font(.system(size: 11)).foregroundStyle(.white.opacity(0.65)).lineLimit(1).minimumScaleFactor(0.8)
                }
                .frame(width: 172, alignment: .leading).hudCard(padding: 10).offset(x: c.left ? 14 : size.width - 206, y: rowY(c.row, size))
            }
            Text("ISV Meridian").font(.system(size: 22, weight: .medium)).fontWidth(.expanded).foregroundStyle(.white).frame(width: size.width).offset(y: 14)
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onChange(of: shown?.key) { picture = shown }
        .onAppear { picture = shown }
    }
    private func hurt(_ c: Callout, _ t: Telemetry) -> Compartment? { c.parts.filter { t.damage[$0].integrity < 0.9 }.min { t.damage[$0].integrity < t.damage[$1].integrity } }
    private func mark(_ c: Callout, _ t: Telemetry) -> Color { hurt(c, t).map { t.damage[$0].integrity < 0.5 ? Theme.red : Theme.gold } ?? Theme.ice }
    private func rowY(_ row: Int, _ size: CGSize) -> CGFloat { 20 + CGFloat(row) * max(66, (size.height - 90) / 2) }
}
