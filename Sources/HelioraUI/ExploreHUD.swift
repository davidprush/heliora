import HelioraCore
import SwiftUI

/// Caption, live numbers and controls of the showcase.
struct TourHUD: View {
    @ObservedObject var model: AppModel
    @ObservedObject var store: ExploreStore
    let height: Double

    var body: some View {
        let t = store.tour, science = model.science
        HStack(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: 10) {
                if science.scale { ScaleCard(now: store.science, height: height).frame(maxWidth: .infinity, alignment: .trailing) }
                card(t)
            }.frame(maxWidth: 800).frame(maxWidth: .infinity)
            if !science.isEmpty { SciencePanel(model: model, store: store).frame(width: 262) }
        }
        .fillFrame(.bottom)
    }

    private func card(_ t: TourCard) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                Text(t.title).font(.system(size: 20, weight: .semibold)).fontWidth(.expanded).lineLimit(1).minimumScaleFactor(0.7)
                Text("\(t.stop + 1) / \(t.total)").font(.system(size: 12, weight: .bold)).monospacedDigit().padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(Color.primary.opacity(0.10)))
                Spacer(minLength: 8)
                if t.isPaused { Label("Paused", systemImage: "pause.fill").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(ScienceTint()) }
                else if t.isTravelling { Label("On the way", systemImage: "arrow.forward").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.secondary) }
                Text(t.time).font(.system(size: 11.5, weight: .medium)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1).fixedSize()
            }
            // Two lines are always kept, so the card never changes size.
            Text(t.caption).font(.system(size: 14.5)).lineSpacing(2).lineLimit(2, reservesSpace: true).frame(maxWidth: .infinity, alignment: .leading)
            HStack(alignment: .top, spacing: 14) {
                ForEach(t.facts) { f in
                    VStack(alignment: .leading, spacing: 2) {
                        Caption(f.name)
                        Text(f.value).font(.system(size: 14, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                    }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
                }
            }
            TourProgress(card: t) { model.goToStop($0) }.frame(height: 14)
            HStack(spacing: 6) {
                SceneChip("", icon: "backward.end.fill", help: "Previous stop") { model.previousStop() }
                SceneChip(t.isPaused ? "Play" : "Pause", icon: t.isPaused ? "play.fill" : "pause.fill", on: true) { model.toggleTourPause() }
                SceneChip("", icon: "forward.end.fill", help: "Next stop") { model.nextStop() }
                SceneChip("Loop", icon: "repeat", on: model.settings.loopsTour) { model.toggleTourLoop() }
                Text("\(clock(t.elapsed)) · \(clock(t.remaining)) left").font(.system(size: 11.5, weight: .medium)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1).fixedSize().padding(.leading, 6)
                Spacer(minLength: 6)
                SceneChip("Science", icon: "atom", on: !model.science.isEmpty) { model.science = model.science.isEmpty ? .all : .none }
                SceneChip("Fly from here", icon: "paperplane.fill") { model.flyFromHere() }
                SceneChip("Exit", icon: "xmark", help: "Back to Free Flight") { model.returnToFlight() }
            }
        }
        .sceneCard(padding: 15)
    }
    private func clock(_ s: Double) -> String { String(format: "%d:%02d", Int(s) / 60, Int(s) % 60) }
}

/// One bar for each stop. A press goes to that stop.
private struct TourProgress: View {
    let card: TourCard
    let go: (Int) -> Void
    var body: some View {
        GeometryReader { g in
            ForEach(card.marks.indices, id: \.self) { i in
                let m = card.marks[i], x = m.lowerBound * g.size.width, w = max(4, (m.upperBound - m.lowerBound) * g.size.width - 3), filled = ((card.progress - m.lowerBound) / max(1e-9, m.upperBound - m.lowerBound)).clamped(0, 1)
                Button { go(i) } label: {
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(i == card.stop ? 0.22 : 0.12))
                        if filled > 0 { Capsule().fill(i == card.stop ? Theme.accent : Theme.accent.opacity(0.55)).frame(width: max(5, w * filled)) }
                    }.frame(width: w, height: 5).frame(height: 14).contentShape(Rectangle())
                }.buttonStyle(.plain).offset(x: x).help("Stop \(i + 1)").accessibilityLabel("Stop \(i + 1)")
            }
        }
    }
}

/// Brief, live numbers and controls of a preset.
struct PresetHUD: View {
    @ObservedObject var model: AppModel
    @ObservedObject var store: ExploreStore
    let preset: ExplorationPreset, height: Double
    /// The group on show when it is not the one of the preset.
    @State private var group: ExplorationPreset.Group?

    var body: some View {
        let now = store.science
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) { brief(now).sceneCard(padding: 13); Spacer(minLength: 0); others.sceneCard() }.frame(width: 262)
            VStack(alignment: .leading, spacing: 10) {
                Spacer(minLength: 0)
                HStack(alignment: .bottom, spacing: 10) {
                    if model.science.scale { ScaleCard(now: now, height: height) }
                    if preset == .molniya { Spacer(minLength: 0); TrackCard(model: model, store: store) }
                }
                controls(now).frame(maxWidth: .infinity)
            }
            VStack(spacing: 8) {
                if model.showsMachine { MachinePanel(store: model.machine) { model.toggleMachine() }.sceneCard() }
                if preset.isEntry { EntryCard(store: model.telemetry).sceneCard(padding: 13) }
                if preset == .transferSweep { SweepCard(desk: model.sweep).sceneCard() }
                if !preset.isShowpiece { SciencePanel(model: model, store: store) }
            }.frame(width: 262)
        }
        .fillFrame()
    }

    private func brief(_ now: ScienceNow) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Caption("Preset", gold: true)
            Text(preset.title).font(.system(size: 16, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
            Text(preset.note).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if preset == .galilean { ResonanceDiagram(angles: now.angles).frame(height: 128).padding(.vertical, 2) }
            if !preset.isEntry { VStack(spacing: 3) { ForEach(now.facts) { SmallRow($0.name, $0.value) } } }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var others: some View {
        VStack(alignment: .leading, spacing: 1) {
            let shown = group ?? preset.group
            Caption("Presets").padding(.bottom, 4)
            Choice(options: ExplorationPreset.Group.allCases.map { ($0, $0.title) }, selection: Binding(get: { shown }, set: { group = $0 }), stretch: true).padding(.bottom, 5)
            ForEach(ExplorationPreset.allCases.filter { $0.group == shown }) { p in
                let on = p == preset
                Button { group = nil; model.explore(p) } label: {
                    HStack(spacing: 7) { Image(systemName: p.symbol).frame(width: 16); Text(p.title).lineLimit(1); Spacer(minLength: 0) }
                        .font(.system(size: 11.5, weight: on ? .semibold : .regular)).padding(.horizontal, 7).padding(.vertical, 4).foregroundStyle(on ? .white : .primary)
                        .background(RoundedRectangle(cornerRadius: 6).fill(on ? Theme.accent : .clear)).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    private func controls(_ now: ScienceNow) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Text(now.time).font(.system(size: 12.5, weight: .semibold)).monospacedDigit().lineLimit(1).fixedSize()
                Spacer(minLength: 6)
                if preset.stage == .orbit { SceneChip("+30 days", icon: "forward.fill", on: model.run.lapse > 0, help: "Run ahead by 30 days") { model.lapse(days: 30) } }
                SceneChip("", icon: now.isPaused ? "play.fill" : "pause.fill", on: now.isPaused, help: now.isPaused ? "Resume" : "Pause") { model.togglePause() }
                if !preset.isShowpiece {
                    SceneChip("", icon: "minus", help: "Slower") { model.changeWarp(-1) }
                    Text(Readout.warp(now.warp)).font(.system(size: 12.5, weight: .bold)).monospacedDigit().frame(width: 66)
                    SceneChip("", icon: "plus", help: "Faster") { model.changeWarp(1) }
                }
                SceneChip("", icon: "cpu", on: model.showsMachine, help: "Metal and MLX readings") { model.toggleMachine() }
            }
            HStack(spacing: 6) {
                ForEach(preset.seats.indices, id: \.self) { i in SceneChip(preset.seats[i], on: model.run.view == i) { model.chooseView(i) } }
                Spacer(minLength: 6)
                if !preset.isObservatory { SceneChip(preset == .transferSweep ? "Planner" : "Fly from here", icon: "paperplane.fill", help: preset == .transferSweep ? "Open this sweep in the planner" : "Take the ship from here") { model.flyFromHere() } }
                SceneChip("Free Flight", icon: "xmark", on: true, help: "Return to Free Flight") { model.returnToFlight() }
            }
        }.frame(maxWidth: 560).sceneCard()
    }
}

/// Io, Europa and Ganymede around Jupiter, seen from above its north pole.
struct ResonanceDiagram: View {
    @Environment(\.colorScheme) private var scheme
    let angles: [Double]
    var body: some View {
        Canvas { context, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2), most = min(size.width, size.height) / 2 - 7, far = Catalog.body(.ganymede).semiMajorAxis
            func ring(_ r: Double) -> Path { Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)) }
            let ink: Color = scheme == .dark ? .white : .black
            context.fill(ring(7), with: .color(Color(red: 0.86, green: 0.66, blue: 0.46)))
            for (i, id) in LaplaceResonance.moons.enumerated() where i < angles.count {
                let r = most * Catalog.body(id).semiMajorAxis / far, a = angles[i], p = CGPoint(x: c.x + cos(a) * r, y: c.y - sin(a) * r), tint = [Color(red: 0.90, green: 0.70, blue: 0.16), Theme.accent, Color(red: 0.55, green: 0.52, blue: 0.50)][i]
                context.stroke(ring(r), with: .color(ink.opacity(0.22)), lineWidth: 1)
                context.fill(Path(ellipseIn: CGRect(x: p.x - 4.5, y: p.y - 4.5, width: 9, height: 9)), with: .color(tint))
                let name = context.resolve(Text(Catalog.body(id).name).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(ink.opacity(0.85))), box = name.measure(in: size), left = p.x > size.width / 2
                context.draw(name, in: CGRect(x: left ? p.x + 7 : p.x - 7 - box.width, y: p.y - box.height / 2, width: box.width, height: box.height))
            }
        }.accessibilityLabel("Io, Europa and Ganymede around Jupiter")
    }
}
