import Darwin
import Foundation
import HelioraCore
import HelioraMetal
import HelioraMLX
import SwiftUI

/// What the graphics chip is doing, for the panel.
public struct MachineReadings: Equatable {
    public var framesPerSecond = 0.0, frame = 0.0
    public var passes: [FramePass: Double] = [:]
    /// The engine of the particles, their number and the time of one step.
    public var engine = "", usesGPU = false, particles = 0, particleTime = 0.0
    public var sweepTime = 0.0, sweepRate = 0.0
    public var bodies = 0
    /// Bytes: the whole app, what Metal holds and what MLX holds.
    public var app = 0, metal = 0, mlx = 0
    /// Longest pass time of a frame at 60 pictures a second.
    public static let budget = 1000.0 / 60
}

public final class MachineStore: ObservableObject {
    @Published public internal(set) var now = MachineReadings()
    var pace = 0.0
    /// Memory that counts against the app, as Activity Monitor shows it.
    public static func footprint() -> Int {
        var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let ok = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
        return ok == KERN_SUCCESS ? Int(info.phys_footprint) : 0
    }
}

extension AppModel {
    /// The panel shows by itself in the four scenes about the machine. Everywhere else it is a choice.
    public var showsMachine: Bool { deck.preset?.isShowpiece == true && tab == .flight ? run.hidesMachine == (deck.preset?.isEntry == true) : settings.graphics.showMachine }
    public func toggleMachine() {
        sound.play(.click)
        if deck.preset?.isShowpiece == true, tab == .flight { run.hidesMachine.toggle(); objectWillChange.send() } else { settings.graphics.showMachine.toggle() }
        machine.now = MachineReadings()
        refreshMachine()
    }
    /// Lets particles and sweeps run beside the drawing, as they do in the live app, without leaving any out. For measurements.
    public func overlapCompute() { scenes.particles.runsAhead = true; scenes.particles.nonBlockingInit = true; sweep.runsAhead = true }
    /// What the particles and the sweep of the scene on show took, in one line.
    public var computeLine: String? {
        let e = scenes.particles.engine, l = scenes.particles.load; var out: [String] = []
        if deck == .preset(.ringSkim) || deck == .preset(.transferSweep) { out.append(String(format: "%@ particles on %@, %.2f ms a step", (deck == .preset(.ringSkim) ? ParticleKind.ice : .belt).count.formatted(), e.name, l.milliseconds)) }
        if deck == .preset(.transferSweep), sweep.runs > 0 { out.append(String(format: "%@ date combinations on %@, %.2f ms a sweep", sweep.evaluations.formatted(), sweep.engine, sweep.milliseconds)) }
        return out.isEmpty ? nil : out.joined(separator: " | ")
    }
    func refreshMachine() {
        let shows = showsMachine || showsMachinePage
        if let c = renderer?.passClock, c.isOn != shows { c.isOn = shows; c.reset() }
        guard shows, let renderer else { return }
        var m = MachineReadings()
        let t = renderer.passClock?.times
        m.framesPerSecond = machine.pace; m.frame = t?.frame ?? 0; m.passes = t?.passes ?? [:]
        let l = scenes.particles.load, e = scenes.particles.engine
        m.engine = e.name; m.usesGPU = e.usesGPU; m.particles = renderer.drawn.particles; m.particleTime = renderer.drawn.particles > 0 ? l.milliseconds : 0
        if deck == .preset(.transferSweep) || (tab == .planner && plannerMode == .sweep) { m.sweepTime = sweep.milliseconds; m.sweepRate = sweep.perSecond }
        m.bodies = renderer.drawn.bodies
        m.app = MachineStore.footprint(); m.metal = renderer.device.currentAllocatedSize; m.mlx = ComputeBackends.memory(usesGPU: e.usesGPU)
        machine.now = m
        if showsMachinePage { fillDeckMachine(m) }
    }
    /// Plays the scene for some frames at full size and fills the panel with what they took. For pictures without a window.
    public func measureMachine(frames: Int = 90, width: Int = 2560, height: Int = 1600) throws {
        guard let renderer else { return }
        renderer.passClock?.isOn = true
        // The first pictures of a scene include making its programs, so they are left out of the readings.
        if showsMachinePage { _ = try renderer.benchmark(name: "", width: width, height: height, frames: 40) { i in deckScene([Float(width), Float(height)], clock: 39 + Double(i) / 60) }; scenes.deckMachine.history = [] }
        renderer.passClock?.reset()
        let s = try renderer.benchmark(name: "", width: width, height: height, frames: showsMachinePage ? max(frames, 110) : frames) { i in playDeck(1.0 / 60); updateCabin(1.0 / 60); if showsMachinePage, i % 2 == 0 { refreshMachine() }; return deckScene([Float(width), Float(height)], clock: 40 + Double(i) / 60) }
        machine.pace = min(s.framesPerSecond, Double(settings.graphics.frameCap))
        refreshMachine(); refresh()
    }
}

/// Live readings of Metal and MLX.
struct MachinePanel: View {
    @ObservedObject var store: MachineStore
    let close: () -> Void
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let m = store.now
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "cpu").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.caption(scheme))
                Caption("Metal and MLX")
                Spacer(minLength: 4)
                Button(action: close) { Image(systemName: "xmark").font(.system(size: 9.5, weight: .bold)).padding(4).contentShape(Rectangle()) }.buttonStyle(.plain).foregroundStyle(.secondary).help("Hide the readings").accessibilityLabel("Hide the readings")
            }
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(m.framesPerSecond > 0 ? String(format: "%.0f", m.framesPerSecond) : "–").font(.system(size: 25, weight: .semibold)).monospacedDigit(); Text("FPS").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Text(String(format: "%.1f", m.frame)).font(.system(size: 19, weight: .semibold)).monospacedDigit(); Text("ms GPU").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            }
            VStack(spacing: 4) {
                ForEach(FramePass.allCases.filter { m.passes[$0] != nil }, id: \.self) { p in bar(p, m.passes[p]!) }
            }
            Divider()
            VStack(spacing: 3) {
                SmallRow("Particles", m.particles.formatted())
                SmallRow("One step on \(m.usesGPU ? "MLX GPU" : "Swift CPU")", m.particleTime > 0 ? String(format: "%.2f ms", m.particleTime) : "–")
                if m.particleTime > 0 { SmallRow("Rate", String(format: "%.0f million a second", Double(m.particles) / m.particleTime / 1000)) }
                if m.sweepTime > 0 { SmallRow("Trip sweep", String(format: "%.2f ms", m.sweepTime)) }
                SmallRow("Bodies in view", m.bodies.formatted())
            }
            Divider()
            VStack(spacing: 3) { SmallRow("Unified memory", size(m.app)); SmallRow("Held by Metal", size(m.metal)); if m.usesGPU { SmallRow("Held by MLX", size(m.mlx)) } }
        }.accessibilityElement(children: .contain).accessibilityLabel("Metal and MLX readings")
    }
    private func size(_ b: Int) -> String { b >= 1 << 30 ? String(format: "%.2f GB", Double(b) / 1_073_741_824) : String(format: "%.0f MB", Double(b) / 1_048_576) }
    private func bar(_ p: FramePass, _ ms: Double) -> some View {
        HStack(spacing: 6) {
            Text(p.title).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).frame(width: 96, alignment: .leading)
            GeometryReader { g in
                Capsule().fill(Color.primary.opacity(0.10))
                Capsule().fill(p == .scene ? Theme.accent : Theme.accent.opacity(0.7)).frame(width: max(2, g.size.width * (ms / MachineReadings.budget).clamped(0, 1)))
            }.frame(height: 5)
            Text(String(format: "%.2f", ms)).font(.system(size: 11, weight: .semibold)).monospacedDigit().frame(width: 34, alignment: .trailing)
        }
    }
}
