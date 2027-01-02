import HelioraAudio
import HelioraCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var store: TelemetryStore
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 12) { appearance; audio }
            VStack(spacing: 12) { controls }
            VStack(spacing: 12) { graphics; assists }
        }
        .padding(12)
    }

    private func section(_ title: String, _ icon: String, spacing: CGFloat = 11, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: spacing) {
            Label(title, systemImage: icon).font(.system(size: 16, weight: .medium)).fontWidth(.expanded)
            Rectangle().fill(Theme.border(scheme)).frame(height: 1)
            content()
        }
        .fillFrame().card(padding: 16)
    }
    private func note(_ s: String) -> some View { Text(s).font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
    private func toggle(_ name: String, _ b: Binding<Bool>) -> some View {
        HStack { Text(name).font(.system(size: 13)); Spacer(); Choice(options: [(true, "On"), (false, "Off")], selection: b) }
    }
    private func slider(_ name: String, _ b: Binding<Double>, _ range: ClosedRange<Double>, _ format: @escaping (Double) -> String = { "\(Int(($0 * 100).rounded()))%" }) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack { Text(name).font(.system(size: 13)); Spacer(); Text(format(b.wrappedValue)).font(.system(size: 12.5, weight: .semibold)).monospacedDigit() }
            // A drawn track keeps still pictures and the live window alike.
            if model.isStill { StillSlider(value: (b.wrappedValue - range.lowerBound) / (range.upperBound - range.lowerBound)) } else { Slider(value: b, in: range).controlSize(.small).accessibilityLabel(name) }
        }
    }

    private var appearance: some View {
        section("Appearance", "circle.lefthalf.filled") {
            Choice(options: AppearanceChoice.allCases.map { ($0, $0.title) }, selection: $model.settings.appearance, stretch: true)
            note("System follows the macOS light or dark setting. The space view stays dark in both.")
        }.frame(height: 142)
    }

    private var audio: some View {
        section("Audio", "speaker.wave.3.fill") {
            toggle("Sound", $model.settings.audio.isOn)
            Caption("Sound model")
            Choice(options: [(SoundMode.cinematic, "Cinematic"), (.vacuum, "Realistic vacuum")], selection: $model.settings.audio.mode, stretch: true)
            note(model.settings.audio.mode == .cinematic ? "You hear the torch and thrusters through the hull." : "Space is silent. You hear only the cabin and the instruments.")
            slider("Master volume", $model.settings.audio.master, 0...1)
            slider("Effects", $model.settings.audio.effects, 0...1)
            slider("Ambience", $model.settings.audio.ambience, 0...1)
            Caption(model.isSoundOn ? "Listen" : "Listen · turn sound on first").padding(.top, 2)
            LazyVGrid(columns: [GridItem(spacing: 8), GridItem()], spacing: 8) {
                ActionButton("Target lock", icon: "scope") { model.sound.play(.targetLock) }
                ActionButton("Burn start", icon: "flame") { model.sound.play(.burnStart) }
                ActionButton("Arrival", icon: "flag.checkered") { model.sound.play(.arrival) }
                ActionButton("Heat alarm", icon: "thermometer.high") { model.sound.play(.heatCritical) }
                ActionButton("Screen page", icon: "rectangle.stack") { model.sound.play(.page) }
                ActionButton("Touchdown", icon: "arrow.down.to.line") { model.sound.play(.touchdown) }
                if store.now.rules.hasSystems {
                    ActionButton("Contact lock", icon: "dot.scope") { model.sound.play(.contactLock) }
                    ActionButton("Hull hit", icon: "burst") { model.sound.play(.hullAlert); model.sound.play(.impact) }
                }
            }.disabled(!model.isSoundOn)
            Spacer(minLength: 0)
            Row("Output", model.soundStatus)
            note("Off until you turn it on. Every sound is made live, with no recordings.")
        }
    }

    private var controls: some View {
        section("Controls", "gamecontroller.fill") {
            toggle("Keyboard and mouse", $model.settings.controls.keyboardEnabled)
            toggle("Game controller", $model.settings.controls.controllerEnabled)
            HStack(spacing: 8) {
                Circle().fill(model.controllerName == nil ? Color.secondary : Theme.green).frame(width: 8, height: 8)
                Text(model.controllerName ?? "No controller connected").font(.system(size: 12.5, weight: .medium))
                Spacer()
                Text("Xbox · PlayStation · MFi").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            slider("Stick dead zone", $model.settings.controls.deadzone, 0...0.5)
            slider("Turn sensitivity", $model.settings.controls.sensitivity, 0.2...2)
            slider("Mouse sensitivity", $model.settings.controls.mouseSensitivity, 0.2...2)
            toggle("Invert pitch", $model.settings.controls.invertPitch)
            Rectangle().fill(Theme.border(scheme)).frame(height: 1)
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6.5) {
                GridRow { Caption("Action"); Caption("Keys"); Caption("Controller") }
                help("Pitch and yaw", "W S · A D", "Left stick")
                help("Roll", "Q E", "Left click + stick")
                help("Move sideways", "I K J L U O", "Left click + right")
                help("Throttle", "⇧ up · ⌃ down · Z X", "RT · LT · B")
                help("SAS", "Space", "A")
                help("Target", "Tab · ⇧Tab", "D-pad ← →")
                help("Time warp", ", and .", "LB · RB")
                help("Camera", "C · drag · scroll", "Y · right stick")
                help("Execute burn", "N", "X")
                help("Pause", "P", "Menu")
                help("Deck screens", "[ · = · ]", "Left click + X Y B")
                help("Walk outside", ";", "Left click + A")
                help("Sound", "`", "—")
                if store.now.rules.hasSystems {
                    help("Radiators · radar", "R · G", "Left click + ↑ · ←")
                    help("Next contact · face it", "V · B", "Left click + → · RS")
                    help("Fire · take advice", "F · H", "Left click + ↓ · View")
                } else {
                    help("Telescope power", "Scroll on its picture", "—")
                }
            }
            Spacer(minLength: 0)
        }
    }
    private func help(_ a: String, _ k: String, _ c: String) -> some View {
        GridRow { Text(a); Text(k).foregroundStyle(.secondary); Text(c).foregroundStyle(.secondary) }.font(.system(size: 12)).lineLimit(1)
    }

    private var graphics: some View {
        section("Graphics", "sparkles", spacing: 9) {
            Caption("Quality tier")
            VStack(spacing: 5) {
                Choice(options: [QualityTierChoice.automatic, .essential, .balanced].map { ($0, $0.title) }, selection: $model.settings.graphics.qualityTier, stretch: true)
                Choice(options: [QualityTierChoice.high, .classic].map { ($0, $0.title) }, selection: $model.settings.graphics.qualityTier, stretch: true)
            }
            note("\(model.hardwareSummary) · Active: \(model.activeQualityProfile.name)")
            slider("Resolution scale", Binding(get: { model.settings.graphics.resolutionScale }, set: { model.settings.graphics.resolutionScale = $0; model.settings.graphics.qualityTier = .custom }), 0.5...1)
            Caption("Atmosphere quality")
            Choice(options: AtmosphereQuality.allCases.map { ($0, $0.title) }, selection: Binding(get: { model.settings.graphics.atmosphere }, set: { model.settings.graphics.atmosphere = $0; model.settings.graphics.qualityTier = .custom }), stretch: true)
            slider("Bloom", $model.settings.graphics.bloom, 0...1)
            HStack { Text("Anti-aliasing").font(.system(size: 13)); Spacer(); Choice(options: [(1, "Off"), (2, "2×"), (4, "4×")], selection: Binding(get: { model.settings.graphics.samples }, set: { model.settings.graphics.samples = $0; model.settings.graphics.qualityTier = .custom })) }
            HStack { Text("Frame rate cap").font(.system(size: 13)); Spacer(); Choice(options: FrameCapMode.allCases.map { ($0, $0.title) }, selection: Binding(get: { model.settings.graphics.frameCapMode }, set: { model.settings.graphics.frameCapMode = $0; model.settings.graphics.frameCap = $0.legacyCap })) }
            Caption("Compute")
            Choice(options: ComputePreference.allCases.map { ($0, $0.title) }, selection: $model.settings.graphics.compute, stretch: true)
            note("In use: \(model.computeName). Particles and trip searches. No AI model.")
            Spacer(minLength: 0)
        }
    }


    private func show(_ name: String, _ on: Binding<Bool>) -> some View {
        ActionButton(name, icon: on.wrappedValue ? "eye.fill" : "eye.slash", primary: on.wrappedValue) { on.wrappedValue.toggle() }.accessibilityValue(on.wrappedValue ? "Shown" : "Hidden")
    }
    private var rulesNote: String {
        switch store.now.rules {
        case .freeFlight: "The Solar System simulator: real gravity, real light, every body open to visit."
        case .fullSystems: "Heat, damage and sensors matter. Changing to Free Flight clears damage."
        case .hardcore: "Full systems, and sensors show contacts as they were when their light left."
        }
    }

    private var assists: some View {
        section("Flight view", "scope", spacing: 9) {
            HStack(spacing: 6) {
                show("Orbits", $model.settings.showOrbits); show("Paths", $model.settings.showTrajectory); show("Labels", $model.settings.showMarkers)
            }
            HStack(spacing: 6) {
                show("Auroras", $model.settings.graphics.showEffects); show("Particles", $model.settings.graphics.showParticles); show("3D deck", $model.settings.graphics.showFlightDeck)
            }
            toggle("Head motion under load", $model.settings.graphics.cabinMotion)
            Caption("Flight rules")
            Choice(options: FlightRules.allCases.map { ($0, $0.title) }, selection: Binding(get: { store.now.rules }, set: { model.setRules($0) }), stretch: true)
            note(rulesNote)
        }.frame(height: 252)
    }
}

struct StillSlider: View {
    let value: Double
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.14)).frame(height: 4)
                Capsule().fill(Theme.accent).frame(width: g.size.width * value, height: 4)
                Circle().fill(.white).shadow(color: .black.opacity(0.35), radius: 1.5, y: 0.5).frame(width: 14, height: 14).offset(x: (g.size.width - 14) * value)
            }.frame(maxHeight: .infinity)
        }.frame(height: 16)
    }
}
