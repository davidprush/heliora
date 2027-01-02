import HelioraCore
import HelioraMetal
import simd
import SwiftUI

struct FlightDeckView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        ZStack {
            SceneView(model: model, kind: .flight)
            if model.deck == .preset(.andromeda) { Eyepiece() }
            DockingAlignmentReticleView(model: model, store: model.telemetry)
            Color.black.opacity(model.curtain).allowsHitTesting(false)
            GeometryReader { g in
                switch model.deck {
                case .flight where model.isOutside: OutsideHUD(model: model, store: model.telemetry).padding(12)
                case .flight: FlightHUD(model: model, store: model.telemetry, height: g.size.height).padding(12)
                case .showcase: TourHUD(model: model, store: model.explore, height: g.size.height).padding(12)
                case .preset(let p): PresetHUD(model: model, store: model.explore, preset: p, height: g.size.height).padding(12)
                }
            }
        }
        .overlay {
            if model.showsCrossNetLobbyPanel {
                CrossNetworkCoopLobbyPanel(model: model)
                    .contentShape(Rectangle())
                    .flightLayout("lobby")
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            }
        }
        .flightLayout("deck")
        .collectFlightLayout()
        .labelSpace()
    }
}

/// The round field of a telescope: cross hairs and a rim over the full view.
private struct Eyepiece: View {
    var body: some View {
        Canvas { c, size in
            let m = CGPoint(x: size.width / 2, y: size.height / 2), r = min(size.width, size.height) * 0.485, line = Color(red: 0.55, green: 0.85, blue: 1)
            var outside = Path(CGRect(origin: .zero, size: size)); outside.addEllipse(in: CGRect(x: m.x - r, y: m.y - r, width: 2 * r, height: 2 * r))
            c.fill(outside, with: .color(.black.opacity(0.55)), style: FillStyle(eoFill: true))
            c.stroke(Path(ellipseIn: CGRect(x: m.x - r, y: m.y - r, width: 2 * r, height: 2 * r)), with: .color(line.opacity(0.35)), lineWidth: 1)
            var p = Path()
            for k in 0..<72 { let a = Double(k) * .pi / 36, s = k % 18 == 0 ? 0.90 : k % 6 == 0 ? 0.965 : 0.982; p.move(to: CGPoint(x: m.x + cos(a) * r, y: m.y + sin(a) * r)); p.addLine(to: CGPoint(x: m.x + cos(a) * r * s, y: m.y + sin(a) * r * s)) }
            c.stroke(p, with: .color(line.opacity(0.35)), lineWidth: 1)
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Pages of the Flight Deck's left column.
enum DeckPage: CaseIterable {
    case catalog, instruments, surface, science, docking, probes
    var title: String { switch self { case .catalog: "Catalog"; case .instruments: "Flight"; case .surface: "Surface"; case .science: "Science"; case .docking: "Docking"; case .probes: "Probes" } }
}
extension AppModel {
    var deckPage: DeckPage {
        get { showsDocking ? .docking : showsProbes ? .probes : showsScience ? .science : showsSurface ? .surface : showsCatalog ? .catalog : .instruments }
        set { showsDocking = newValue == .docking; showsProbes = newValue == .probes; showsScience = newValue == .science; showsSurface = newValue == .surface; if newValue == .catalog || newValue == .instruments { showsCatalog = newValue == .catalog } }
    }
}
private struct ScaleReader: View {
    @ObservedObject var store: ExploreStore
    let height: Double
    var body: some View { ScaleCard(now: store.science, height: height) }
}

struct FlightHUD: View {
    @ObservedObject var model: AppModel
    @ObservedObject var store: TelemetryStore
    let height: Double

    var body: some View {
        let t = store.now
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 10) {
                LazyVGrid(columns: [GridItem(spacing: 5), GridItem(spacing: 5), GridItem()], spacing: 5) {
                    ForEach(DeckPage.allCases, id: \.self) { p in Button { model.deckPage = p } label: { pill(p.title, on: model.deckPage == p, wide: true) }.buttonStyle(.plain) }
                }
                if model.showsDocking { DockingPanel(model: model, store: store); Spacer(minLength: 0); FlightStrip(t: t) } else if model.showsProbes { ProbePanel(model: model, store: store); Spacer(minLength: 0) } else if model.showsScience { SciencePanel(model: model, store: model.explore); Spacer(minLength: 0) } else if model.showsSurface { SurfacePanel(model: model, t: t) } else if model.showsCatalog { CatalogDrawer(model: model, t: t); FlightStrip(t: t) } else {
                VStack(alignment: .leading, spacing: 8) {
                    Caption("6-DOF navball")
                    Navball(t: t).environment(\.colorScheme, .dark).frame(width: 150, height: 150).frame(maxWidth: .infinity)
                    Text(t.hold == .free ? "Free attitude" : "Holding \(t.hold.title)").font(.system(size: 11)).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                    NavballOrbitStrip(t: t)
                }
                .frame(width: 180).hudCard()
                Spacer(minLength: 0)
                telemetryCard(t).frame(width: 212)
                }
            }.frame(width: 240, alignment: .leading)
            .flightLayout("left")
            VStack(spacing: 8) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        cameraButtons(Array(CameraPreset.allCases))
                        cameraTools
                    }
                    VStack(spacing: 6) {
                        HStack(spacing: 6) {
                            cameraButtons(Array(CameraPreset.allCases.prefix(5)))
                        }
                        HStack(spacing: 6) {
                            cameraButtons(Array(CameraPreset.allCases.dropFirst(5)))
                            cameraTools
                        }
                    }
                }
                .flightLayout("cameras")
                HStack(spacing: 6) {
                    ForEach(DeckFeature.allCases, id: \.self) { feature in
                        Button { model.openDeckFeature(feature) } label: { pill(feature.buttonTitle, on: model.isDeckFeatureOpen(feature)) }
                            .buttonStyle(.plain)
                            .help("\(feature.menuTitle) (\(feature.shortcutLabel))")
                            .accessibilityLabel(feature.buttonTitle)
                    }
                }
                Text(t.time + (t.paused ? " · Paused" : "") + (t.sunlight.share < 0.999 && t.shadedBy != nil ? " · In the shadow of \(t.shadedBy!.name)" : "")).font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(.primary).padding(.horizontal, 11).padding(.vertical, 4).glass().coversLabels()
                if let a = t.advice, a.action != .hold { advice(a) }
                AutopilotBanner(model: model)
                ShowcaseDirectorBanner(model: model)
                HStack(alignment: .top, spacing: 8) {
                    Spacer(minLength: 0)
                    if model.showsSpectralDrawer {
                        VStack(spacing: 8) {
                            SpectralScannerPanel(model: model).frame(width: 332)
                            LiveAerobrakeCorridorCard(model: model).frame(width: 332)
                        }
                    }
                    if model.showsStationBuilder {
                        OrbitalStationBuilderPanel(model: model).frame(width: 288)
                    }
                    if model.showsEVAPanel && model.simulation.eva.isActive {
                        EVAHUDPanel(model: model).frame(width: 288)
                    }
                    if model.showsAutopilotTourHUD {
                        AutopilotShowcaseTourPanel(model: model).frame(width: 344)
                    }
                    if model.showsCinemaPanel && model.simulation.cinemaMode.isActive {
                        CinemaModePanel(model: model).frame(width: 304)
                    }
                    if model.showsJovianEventsPanel {
                        JovianSystemHUDPanel(model: model).frame(width: 336)
                    }
                    if model.showsTelemetryLab {
                        TelemetryLabPanel(model: model).frame(width: 296)
                    }
                    VStack(alignment: .trailing, spacing: 8) {
                        if model.showsDemoDirectorPanel {
                            DemoDirectorPanel(model: model).frame(width: 324)
                        }
                        if model.showsOrbitToSurfacePanel && model.simulation.orbitToSurface.isActive {
                            OrbitToSurfaceHUDPanel(model: model).frame(width: 324)
                        }
                    }
                    if model.showsTritonOuterPanel {
                        OuterSystemTritonPanel(model: model).frame(width: 322)
                    }
                    if model.showsInterstellarCometPanel {
                        InterstellarCometHUDPanel(model: model).frame(width: 316)
                    }
                    if model.showsContractPanel {
                        OrbitalSurfaceContractPanel(model: model).frame(width: 302)
                    }
                    if model.showsCoopPanel {
                        CoopFlightDeckPanel(model: model).frame(width: 326)
                    }
                    if model.showsPeerPairingPanel {
                        PeerPairingPanel(model: model)
                    }
                    if model.showsCoopChallengesPanel {
                        CoopChallengesPanel(model: model)
                    }
                    if model.showsExpeditionsPanel {
                        ExpeditionPanel(model: model)
                    }
                    if model.showsGuidedTourPanel {
                        GuidedTourFlightLogPanel(model: model)
                    }
                    if model.showsSurfaceOutpostPanel && model.simulation.surface.isLanded {
                        SurfaceOutpostPanel(model: model).frame(width: 296)
                    }
                    if model.showsRendezvousPanel {
                        RendezvousGuidancePanel(model: model).frame(width: 292)
                    }
                    if model.showsMachine {
                        MachinePanel(store: model.machine) { model.toggleMachine() }.frame(width: 238).hudCard()
                    }
                }
                Spacer(minLength: 0)
                if model.science.scale { ScaleReader(store: model.explore, height: height).frame(maxWidth: 536, alignment: .leading) }
                if let s = t.shadow, !t.rules.hasSystems { ShadowCard(report: s) }
                if model.photoMode.isActive {
                    PhotoModePanel(model: model)
                } else if model.showsFlightReplayBar && model.simulation.flightReplay.isActive {
                    FlightReplayCinemaBar(model: model)
                } else {
                    controls(t)
                }
            }.frame(maxWidth: .infinity)
            .flightLayout("center")
            VStack(spacing: 10) {
                if model.simulation.docking != nil, t.readings.regime == .space { DockingHUD(model: model, store: store) } else if t.readings.regime != .space { SurfaceCard(model: model, t: t) } else if !t.rules.hasSystems { TelescopeCard(model: model, t: t) }
                if model.showsVoyage { VoyageCard(model: model, store: store).hudCard() }
                shipCard(t)
                if t.rules.hasSystems { contactsCard(t) }
                Spacer(minLength: 0)
                if t.transfer == nil, t.readings.regime == .space, t.node == nil || t.rules.hasSystems, model.simulation.docking == nil, !model.showsVoyage { orbitCard(t) }
            }.frame(width: 274)
            .flightLayout("right")
        }
    }

    @ViewBuilder private func cameraButtons(_ cameras: [CameraPreset]) -> some View {
        ForEach(cameras) { c in
            Button { model.chooseCamera(c) } label: { pill(c.title, on: model.flightCamera.preset == c) }.buttonStyle(.plain)
        }
    }

    @ViewBuilder private var cameraTools: some View {
        Button { model.showsSpectralDrawer.toggle(); if model.showsSpectralDrawer { model.refreshSpectralScan(); model.computeLiveAerobrakeCorridor(for: model.simulation.ship.reference) } } label: { pill("Spectral", on: model.showsSpectralDrawer) }.buttonStyle(.plain).help("MLX Live Spectral Scanner & Aerobraking Corridor")
        Button { model.toggleMachine() } label: { pill("GPU", on: model.showsMachine) }.buttonStyle(.plain).help("Metal and MLX readings (\\ key)")
        AudioTogglePill(model: model)
    }

    private func pill(_ text: String, on: Bool, wide: Bool = false) -> some View {
        Text(text).font(.system(size: 11, weight: .semibold)).lineLimit(1).fixedSize().padding(.horizontal, wide ? 4 : 9).padding(.vertical, 5).frame(maxWidth: wide ? .infinity : nil).foregroundStyle(on ? .white : .primary)
            .background { if on { Capsule().fill(Theme.accent) } else { GlassFill(radius: 11.5) } }.contentShape(Capsule()).coversLabels()
    }

    private func shipCard(_ t: Telemetry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Caption("ISV Meridian · D-He³ torch")
            Row("Drive", drive(t), tint: t.throttleLimit < 1 || t.thrustFactor < 0.999 ? Theme.gold : t.throttle > 0 ? Theme.ice : nil)
            if t.rules.hasSystems { hullRow(t) }
            if !model.showsVoyage { Row("Orbiting", t.reference.name) }
            Row("Target", t.target.name, tint: Theme.gold)
            Row("Range", Readout.distance(t.targetRange))
            Row("Closing", Readout.speed(t.targetClosing))
            if let x = t.transfer {
                Divider()
                Caption(x.phase.title, gold: true)
                Row("Arrives in", Readout.duration(x.remaining))
                Meter(value: x.progress, colors: [Theme.gold, Theme.ice])
                ActionButton("Cancel transfer", icon: "xmark") { model.cancelTransfer() }
            } else if let n = t.node {
                Divider()
                Caption(n.armed ? "Burn armed" : "Planned burn", gold: true)
                Row(n.time >= 0 ? "Starts in" : "Overdue", Readout.duration(n.time - n.burn / 2))
                Row("Δv · length", "\(Readout.speed(n.deltaV)) · \(Readout.duration(n.burn))")
                ActionButton(n.armed ? "Autopilot has the ship" : "Execute burn", icon: "flame", primary: !n.armed) { model.executeNode() }.disabled(n.armed)
            } else if !model.showsVoyage {
                ActionButton("Torch to \(t.target.name)", icon: "paperplane.fill", primary: true) { model.beginTransfer(t.target) }.disabled(t.target == t.reference).padding(.top, 2)
            }
        }
        .hudCard()
    }

    private func drive(_ t: Telemetry) -> String {
        if t.thermal.state == .shutdown { return "Heat shutdown" }
        if t.thrustFactor <= 0 { return "Out of action" }
        guard t.throttle > 0 else { return t.thrustFactor < 0.999 ? "Standby, \(Int((t.thrustFactor * 100).rounded()))% thrust" : "Standby" }
        return "Torch \(Int((min(t.throttle, t.throttleLimit) * t.thrustFactor * 100).rounded()))%"
    }

    private func hullRow(_ t: Telemetry) -> some View {
        let n = t.damage.damaged.count, worst = t.damage.worst
        return Row("Hull", worst.map { "\($0.title) \(Int((t.damage[$0].integrity * 100).rounded()))%" } ?? (n > 0 ? "\(n) sealed" : "All sound"), tint: worst == nil ? nil : t.damage[worst!].integrity < 0.5 ? Theme.red : Theme.gold)
    }

    /// AURELIA-9's best suggestion, with one press to carry it out.
    private func advice(_ a: TacticalRecommendation) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Caption("AURELIA-9 · \(Int((a.confidence * 100).rounded()))%", gold: true)
                Text(a.reason).font(.system(size: 11.5)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if !a.action.commands.isEmpty { ActionButton(a.action.title) { model.takeAdvice() }.fixedSize() }
        }
        .frame(width: 430).hudCard(padding: 10)
    }

    static func color(_ c: ContactLine) -> Color {
        if c.isDisabled { return .primary.opacity(0.45) }
        switch c.side {
        case .crew: return Theme.green
        case .neutral: return Theme.ice
        case .hostile: return Theme.red
        case nil: return Theme.gold
        }
    }

    private func contactsCard(_ t: Telemetry) -> some View {
        // The nearest few, and the chosen one wherever it is.
        let near = Array(t.contacts.prefix(t.transfer == nil && t.node == nil ? 3 : 1)), shown = near + t.contacts.filter { c in c.id == t.selected && !near.contains { $0.id == c.id } }
        return VStack(alignment: .leading, spacing: 5) {
            HStack { Caption("Contacts"); Spacer(); Text("\(t.contacts.count) tracked").font(.system(size: 11)).foregroundStyle(.secondary) }
            if shown.isEmpty { Text(t.damage.sensorFactor > 0 ? "Nothing in range" : "Sensors are out of action").font(.system(size: 12)).foregroundStyle(.secondary) }
            ForEach(shown) { c in
                let on = c.id == t.selected
                Button { model.selectContact(on ? nil : c.id) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: c.status == .locked ? "scope" : c.status == .coasting ? "circle.dotted" : "diamond.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(FlightHUD.color(c)).frame(width: 12)
                        Text(c.name).fontWeight(on ? .semibold : .regular).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(Readout.distance(c.range)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
                    }
                    .font(.system(size: 11.5)).padding(.horizontal, 5).padding(.vertical, 2.5)
                    .background(RoundedRectangle(cornerRadius: 5).fill(on ? Theme.accent.opacity(0.35) : .clear)).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            if let c = t.chosen {
                Divider()
                Row(c.detail, c.status.title, tint: FlightHUD.color(c))
                Row("Bearing", c.bearing)
                Row("Closing", Readout.speed(c.closing))
                Row("Error", "± " + Readout.distance(c.uncertainty))
                HStack(spacing: 8) { Text(c.source.title).font(.system(size: 11)).foregroundStyle(.secondary); Meter(value: c.confidence, colors: [Theme.gold, Theme.green]); Text("\(Int((c.confidence * 100).rounded()))%").font(.system(size: 11, weight: .semibold)).monospacedDigit() }
            }
            HStack(spacing: 5) {
                Button { model.order(.radar(!t.radarOn)) } label: { chip("Radar", on: t.radarOn) }.buttonStyle(.plain)
                Button { model.order(.lidar(!t.lidarOn)) } label: { chip("Lidar", on: t.lidarOn) }.buttonStyle(.plain)
                Spacer(minLength: 0)
                if let c = t.chosen {
                    Button { model.setHold(.contact) } label: { chip("Face", on: t.hold == .contact) }.buttonStyle(.plain)
                    if c.side == .hostile, !c.isDisabled { Button { model.perform(.fire) } label: { chip("Fire", on: false) }.buttonStyle(.plain).opacity(t.mountProblems.count < 3 ? 1 : 0.45) }
                }
            }.padding(.top, 2)
        }
        .hudCard()
    }

    private func gauge(_ name: String, _ text: String, _ value: Double, _ colors: [Color]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack { Caption(name); Spacer(); Text(text).font(.system(size: 11, weight: .semibold)).monospacedDigit() }.padding(.top, 3)
            Meter(value: value, colors: colors)
        }
    }

    private func telemetryCard(_ t: Telemetry) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Caption("Flight telemetry")
            Row("Velocity", Readout.speed(t.speed))
            Row("Altitude", Readout.distance(t.altitude))
            Row("g-load", String(format: "%.2f g", t.acceleration))
            Row("Δv remaining", Readout.speed(t.deltaV))
            HStack { Caption("Propellant"); Spacer(); Text("\(Int((t.propellant * 100).rounded()))%").font(.system(size: 11, weight: .semibold)).monospacedDigit() }.padding(.top, 3)
            Meter(value: t.propellant)
            HStack { Caption("Radiators"); Spacer(); Text("\(Int((t.radiatorLoad * 100).rounded()))% · \(Int(t.radiatorTemperature)) K").font(.system(size: 11, weight: .semibold)).monospacedDigit() }.padding(.top, 3)
            Meter(value: t.radiatorLoad, colors: t.radiatorLoad > 0.85 ? [Theme.gold, Theme.red] : [Theme.ice, Theme.gold])
            if t.rules.hasSystems {
                gauge("Heat sink", "\(Int((t.thermal.sinkLevel * 100).rounded()))%", t.thermal.sinkLevel, [Theme.ice, Theme.gold])
                Row("Heat state", t.thermal.state.title, tint: t.thermal.state == .nominal ? nil : t.thermal.state == .warning ? Theme.gold : Theme.red).padding(.top, 2)
                Row("Visible from", Readout.distance(t.exposure))
                HStack(spacing: 5) {
                    Spacer(minLength: 0)
                    Button { model.order(.radiators(1)) } label: { chip("Out", on: t.thermal.command >= 1) }.buttonStyle(.plain)
                    Button { model.order(.radiators(0.5)) } label: { chip("Half", on: t.thermal.command == 0.5) }.buttonStyle(.plain)
                    Button { model.order(.radiators(0)) } label: { chip("Folded", on: t.thermal.command <= 0) }.buttonStyle(.plain)
                    Spacer(minLength: 0)
                }.padding(.top, 2)
            }
        }
        .hudCard()
    }

    private func orbitCard(_ t: Telemetry) -> some View {
        let r = Catalog.body(t.reference).radius
        return VStack(alignment: .leading, spacing: 5) {
            Caption("Orbit · \(t.reference.name)")
            Row("Periapsis", Readout.distance(t.orbit.periapsis - r), tint: t.orbit.periapsis < r ? Theme.red : nil)
            Row("Apoapsis", t.orbit.isBound ? Readout.distance(t.orbit.apoapsis - r) : "Escape")
            Row("Inclination", String(format: "%.1f°", t.orbit.inclination.degrees))
            Row("Period", t.orbit.isBound ? Readout.duration(t.orbit.period) : "Open")
            if !t.rules.hasSystems {
                Row("Time to Pe", Readout.duration(t.orbit.timeToPeriapsis))
            }
        }
        .hudCard()
    }

    private func controls(_ t: Telemetry) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                Caption("Throttle").frame(width: 86, alignment: .leading)
                Slider(value: Binding(get: { t.throttle }, set: { model.setThrottle($0) }), in: 0...1).controlSize(.small).disabled(t.transfer != nil).accessibilityLabel("Throttle")
                Text("\(Int((t.throttle * 100).rounded()))%").font(.system(size: 12, weight: .semibold)).monospacedDigit().frame(width: 40, alignment: .trailing)
            }
            HStack(spacing: 5) {
                Caption("Hold").frame(width: 86, alignment: .leading)
                ForEach([AttitudeHold.free, .stabilize, .prograde, .retrograde, .normal, .radialOut, .target]) { h in
                    Button { model.setHold(h) } label: { chip(h == .radialOut ? "Radial" : h.title, on: t.hold == h) }.buttonStyle(.plain).disabled(t.transfer != nil)
                }
            }
            HStack(spacing: 5) {
                Caption("Time warp").frame(width: 86, alignment: .leading)
                Button { model.togglePause() } label: { chip(t.paused ? "Resume" : "Pause", on: t.paused) }.buttonStyle(.plain)
                Button { model.changeWarp(-1) } label: { chip("−", on: false) }.buttonStyle(.plain).accessibilityLabel("Slower")
                Text(Readout.warp(t.requestedWarp)).font(.system(size: 13, weight: .bold)).monospacedDigit().frame(width: 74)
                Button { model.changeWarp(1) } label: { chip("+", on: false) }.buttonStyle(.plain).accessibilityLabel("Faster")
                if t.warp < t.requestedWarp * 0.99 { Text("Held to \(Readout.warp(t.warp)) near \(t.reference.name)").font(.system(size: 11)).foregroundStyle(Theme.gold).lineLimit(1) }
                Spacer(minLength: 0)
            }
            Divider()
            HStack(spacing: 5) {
                keys(["W", "A", "S", "D", "Q", "E"], "turn"); keys(["⇧", "⌃"], "throttle"); if t.readings.regime == .space { keys(["␣"], "SAS"); keys(["⇥"], "target"); keys([",", "."], "warp") }; keys(["C"], "camera"); if t.readings.regime != .space { keys(["Y"], "gear"); keys(["M"], "hover"); keys(["8"], "land") }
                Spacer(minLength: 0)
                if let c = model.controllerName { Label(c, systemImage: "gamecontroller.fill").font(.system(size: 11)).foregroundStyle(Theme.green).lineLimit(1) }
            }
        }
        .frame(maxWidth: 536).hudCard()
    }

    private func chip(_ text: String, on: Bool) -> some View {
        Text(text).font(.system(size: 11, weight: .semibold)).lineLimit(1).fixedSize().padding(.horizontal, 7).padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 6).fill(on ? Theme.accent : .primary.opacity(0.08))).overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.primary.opacity(on ? 0 : 0.16))).contentShape(Rectangle())
    }
    private func keys(_ names: [String], _ what: String) -> some View {
        HStack(spacing: 2) {
            ForEach(names, id: \.self) { Text($0).font(.system(size: 9.5, weight: .bold)).frame(minWidth: 15, minHeight: 15).background(RoundedRectangle(cornerRadius: 3.5).fill(.primary.opacity(0.13))) }
            Text(what).font(.system(size: 10.5)).foregroundStyle(.secondary).fixedSize().padding(.trailing, 4)
        }
    }
}

/// Attitude sphere: blue away from the body, brown towards it, with orbit markers.
struct Navball: View {
    let t: Telemetry
    var body: some View {
        Canvas { context, size in
            let r = min(size.width, size.height) / 2 - 4, c = CGPoint(x: size.width / 2, y: size.height / 2), inverse = t.attitude.inverse
            let circle = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            // Ship axes: x towards the viewer, y left, z up.
            func local(_ v: Vec3) -> Vec3 { inverse.act(v) }
            func point(_ v: Vec3, _ k: Double = 1) -> CGPoint { CGPoint(x: c.x - v.y * r * k, y: c.y - v.z * r * k) }
            context.fill(circle, with: .radialGradient(Gradient(colors: [Color(red: 0.36, green: 0.66, blue: 0.95), Color(red: 0.05, green: 0.17, blue: 0.40)]), center: CGPoint(x: c.x - r * 0.3, y: c.y - r * 0.4), startRadius: 2, endRadius: r * 1.6))
            let up = local(t.radialUp)
            // Ground half: the visible arc of the horizon, closed along the rim.
            let rim = up.cross([1, 0, 0])
            var ground = Path()
            if rim.length > 1e-4 {
                let e = rim.normalizedOrZero, f0 = e.cross(up).normalizedOrZero, f = f0.x >= 0 ? f0 : -f0
                let down = Vec3(0, -up.y, -up.z).normalizedOrZero
                for i in 0...40 { let a = Double(i) / 40 * .pi, p = point(e * cos(a) + f * sin(a)); if i == 0 { ground.move(to: p) } else { ground.addLine(to: p) } }
                for i in 0...40 { let a = Double(i) / 40 * .pi; ground.addLine(to: point(-e * cos(a) + down * sin(a))) }
                ground.closeSubpath()
            } else if up.x < 0 { ground = circle }
            context.fill(ground, with: .linearGradient(Gradient(colors: [Color(red: 0.42, green: 0.29, blue: 0.18), Color(red: 0.16, green: 0.10, blue: 0.07)]), startPoint: point(up * 0.0), endPoint: point(-up)))
            let east = local(t.prograde - t.prograde.dot(t.radialUp) * t.radialUp).normalizedOrZero, north = up.cross(east)
            func line(_ width: Double, _ opacity: Double, _ f: (Double) -> Vec3) {
                var path = Path(), open = false
                for i in 0...72 { let v = f(Double(i) / 72 * 2 * .pi); if v.x > 0 { if open { path.addLine(to: point(v)) } else { path.move(to: point(v)); open = true } } else { open = false } }
                context.stroke(path, with: .color(.white.opacity(opacity)), lineWidth: width)
            }
            for lat in [-60.0, -30, 0, 30, 60] { let a = lat.radians; line(lat == 0 ? 1.6 : 0.7, lat == 0 ? 0.95 : 0.38) { (east * cos($0) + north * sin($0)) * cos(a) + up * sin(a) } }
            for k in 0..<6 { let a = Double(k) / 6 * .pi; line(0.6, 0.28) { (east * cos(a) + north * sin(a)) * cos($0) + up * sin($0) } }
            context.stroke(circle, with: .color(Theme.ice.opacity(0.8)), lineWidth: 1.4)
            func marker(_ v: Vec3, _ color: Color, _ draw: (CGPoint) -> Path) { let l = local(v); if l.x > 0.05 { context.stroke(draw(point(l, 0.97)), with: .color(color), lineWidth: 1.8) } }
            func ring(_ p: CGPoint, spokes: [(Double, Double)]) -> Path {
                var q = Path(ellipseIn: CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10))
                for s in spokes { q.move(to: CGPoint(x: p.x + s.0 * 5, y: p.y + s.1 * 5)); q.addLine(to: CGPoint(x: p.x + s.0 * 9, y: p.y + s.1 * 9)) }
                return q
            }
            marker(t.prograde, Theme.green) { ring($0, spokes: [(0, -1), (-1, 0), (1, 0)]) }
            marker(-t.prograde, Theme.red) { p in var q = ring(p, spokes: []); q.move(to: CGPoint(x: p.x - 3.5, y: p.y - 3.5)); q.addLine(to: CGPoint(x: p.x + 3.5, y: p.y + 3.5)); q.move(to: CGPoint(x: p.x + 3.5, y: p.y - 3.5)); q.addLine(to: CGPoint(x: p.x - 3.5, y: p.y + 3.5)); return q }
            marker(t.normal, Color(red: 0.85, green: 0.55, blue: 1.0)) { p in Path { $0.move(to: CGPoint(x: p.x, y: p.y - 6)); $0.addLine(to: CGPoint(x: p.x + 6, y: p.y + 5)); $0.addLine(to: CGPoint(x: p.x - 6, y: p.y + 5)); $0.closeSubpath() } }
            marker(t.targetDirection, Theme.gold) { p in Path { $0.move(to: CGPoint(x: p.x, y: p.y - 6)); $0.addLine(to: CGPoint(x: p.x + 6, y: p.y)); $0.addLine(to: CGPoint(x: p.x, y: p.y + 6)); $0.addLine(to: CGPoint(x: p.x - 6, y: p.y)); $0.closeSubpath() } }
            // The ship itself: fixed wings at the centre.
            var wings = Path()
            wings.move(to: CGPoint(x: c.x - 26, y: c.y)); wings.addLine(to: CGPoint(x: c.x - 10, y: c.y)); wings.addLine(to: CGPoint(x: c.x, y: c.y + 8)); wings.addLine(to: CGPoint(x: c.x + 10, y: c.y)); wings.addLine(to: CGPoint(x: c.x + 26, y: c.y))
            context.stroke(wings, with: .color(.black.opacity(0.6)), lineWidth: 4.5)
            context.stroke(wings, with: .color(Theme.gold), lineWidth: 2.4)
        }
        .accessibilityLabel("Navball")
    }
}

extension AppModel {
    func isDeckFeatureOpen(_ feature: DeckFeature) -> Bool {
        switch feature {
        case .expeditions: showsExpeditionsPanel
        case .photoMode: photoMode.isActive
        case .crossNetworkLobby: showsCrossNetLobbyPanel
        }
    }
}
