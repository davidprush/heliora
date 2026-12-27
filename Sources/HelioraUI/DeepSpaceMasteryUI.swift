import HelioraAudio
import HelioraCore
import HelioraMetal
import HelioraMLX
import SwiftUI

// MARK: - Docking Alignment Cam Crosshair Reticle (1.11.0)

struct DockingAlignmentReticleView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var store: TelemetryStore

    var body: some View {
        let readings = model.simulation.docking.map { model.simulation.dockingReadings($0.station) }
            ?? Station.table.first(where: { $0.body == store.now.reference }).map { model.simulation.dockingReadings($0.id) }
        if model.flightCamera.preset == .docking {
            ZStack {
                Canvas { ctx, size in
                    let c = CGPoint(x: size.width / 2, y: size.height / 2)
                    let r = min(size.width, size.height) * 0.19
                    let cyan = Color(red: 0.25, green: 0.88, blue: 1.0)
                    let gold = Color(red: 1.0, green: 0.78, blue: 0.30)

                    // Outer alignment ring
                    ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                               with: .color(cyan.opacity(0.45)), lineWidth: 1.25)
                    // Inner capture bullseye
                    let rIn = r * 0.30
                    ctx.stroke(Path(ellipseIn: CGRect(x: c.x - rIn, y: c.y - rIn, width: rIn * 2, height: rIn * 2)),
                               with: .color(cyan.opacity(0.65)), lineWidth: 1.2)

                    // Crosshair ticks
                    var cross = Path()
                    cross.move(to: CGPoint(x: c.x - r * 1.18, y: c.y))
                    cross.addLine(to: CGPoint(x: c.x - rIn * 1.15, y: c.y))
                    cross.move(to: CGPoint(x: c.x + rIn * 1.15, y: c.y))
                    cross.addLine(to: CGPoint(x: c.x + r * 1.18, y: c.y))
                    cross.move(to: CGPoint(x: c.x, y: c.y - r * 1.18))
                    cross.addLine(to: CGPoint(x: c.x, y: c.y - rIn * 1.15))
                    cross.move(to: CGPoint(x: c.x, y: c.y + rIn * 1.15))
                    cross.addLine(to: CGPoint(x: c.x, y: c.y + r * 1.18))
                    ctx.stroke(cross, with: .color(cyan.opacity(0.55)), lineWidth: 1.1)

                    // Lateral offset pip
                    if let d = readings {
                        let latX = (d.lateral.x * 1000 / 25.0).clamped(-1, 1) * r * 0.78
                        let latY = (-d.lateral.y * 1000 / 25.0).clamped(-1, 1) * r * 0.78
                        let pip = CGPoint(x: c.x + latX, y: c.y + latY)
                        let pipColor = d.isAligned ? Color(red: 0.28, green: 0.94, blue: 0.62) : gold
                        ctx.stroke(Path(ellipseIn: CGRect(x: pip.x - 7, y: pip.y - 7, width: 14, height: 14)),
                                   with: .color(pipColor), lineWidth: 1.8)
                        var ticks = Path()
                        ticks.move(to: CGPoint(x: pip.x - 11, y: pip.y)); ticks.addLine(to: CGPoint(x: pip.x - 5, y: pip.y))
                        ticks.move(to: CGPoint(x: pip.x + 5, y: pip.y)); ticks.addLine(to: CGPoint(x: pip.x + 11, y: pip.y))
                        ticks.move(to: CGPoint(x: pip.x, y: pip.y - 11)); ticks.addLine(to: CGPoint(x: pip.x, y: pip.y - 5))
                        ticks.move(to: CGPoint(x: pip.x, y: pip.y + 5)); ticks.addLine(to: CGPoint(x: pip.x, y: pip.y + 11))
                        ctx.stroke(ticks, with: .color(pipColor), lineWidth: 1.4)

                        // Roll alignment marker on outer ring
                        let rollRad = d.roll.radians - .pi / 2
                        let rx = c.x + cos(rollRad) * (r + 8)
                        let ry = c.y + sin(rollRad) * (r + 8)
                        ctx.fill(Path(ellipseIn: CGRect(x: rx - 4, y: ry - 4, width: 8, height: 8)), with: .color(pipColor))
                    }
                }
                .allowsHitTesting(false)

                if let d = readings {
                    VStack {
                        Spacer()
                        HStack(spacing: 14) {
                            reticleMetric("STATION", d.station.name)
                            reticleMetric("RANGE", String(format: "%.0f m", d.range * 1000))
                            reticleMetric("CLOSING", String(format: "%+.2f m/s", d.closing * 1000))
                            reticleMetric("LATERAL", String(format: "%.1f m", hypot(d.lateral.x, d.lateral.y) * 1000))
                            reticleMetric("ROLL", String(format: "%+.1f°", d.roll))
                            Text(d.isAligned ? "ALIGNED" : "GUIDANCE")
                                .font(.system(size: 10, weight: .bold))
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .foregroundStyle(.white)
                                .background(Capsule().fill(d.isAligned ? Theme.green : Theme.accent))
                        }
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .glass()
                        .coversLabels()
                        .padding(.bottom, 132)
                    }
                }
            }
            .allowsHitTesting(false)
        }
    }

    private func reticleMetric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.system(size: 8.5, weight: .bold)).foregroundStyle(.secondary)
            Text(value).font(.system(size: 11, weight: .semibold)).monospacedDigit().lineLimit(1)
        }
    }
}

// MARK: - Navball Orbital & Burn Vector Readout Strip (1.11.0)

struct NavballOrbitStrip: View {
    let t: Telemetry
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Ap").font(.system(size: 9.5, weight: .bold)).foregroundStyle(.secondary)
                Text(Readout.distance(t.orbit.apoapsis)).font(.system(size: 10.5, weight: .semibold)).monospacedDigit().lineLimit(1)
                Spacer()
                Text("Pe").font(.system(size: 9.5, weight: .bold)).foregroundStyle(.secondary)
                Text(Readout.distance(t.orbit.periapsis)).font(.system(size: 10.5, weight: .semibold)).monospacedDigit().lineLimit(1)
            }
            if let node = t.node {
                let burnFrac = (1.0 - max(0, node.time) / max(node.burn + max(0, node.time), 1.0)).clamped(0.08, 1.0)
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text("Δv burn").font(.system(size: 9.5, weight: .bold)).foregroundStyle(Theme.gold)
                        Spacer()
                        Text(String(format: "%.2f km/s · T-%@", node.deltaV, Readout.duration(max(0, node.time)))).font(.system(size: 9.5, weight: .semibold)).monospacedDigit().lineLimit(1)
                    }
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.primary.opacity(0.12))
                            Capsule().fill(Theme.gold).frame(width: g.size.width * burnFrac)
                        }
                    }.frame(height: 5)
                }
            } else {
                HStack {
                    Text("e").font(.system(size: 9.5, weight: .bold)).foregroundStyle(.secondary)
                    Text(String(format: "%.3f", t.orbit.eccentricity)).font(.system(size: 10.5, weight: .semibold)).monospacedDigit()
                    Spacer()
                    Text("T").font(.system(size: 9.5, weight: .bold)).foregroundStyle(.secondary)
                    Text(t.orbit.period.isFinite ? Readout.duration(t.orbit.period) : "Open").font(.system(size: 10.5, weight: .semibold)).monospacedDigit().lineLimit(1)
                }
            }
        }
    }
}

// MARK: - MLX Live Spectral & Surface Anomaly Scanner Panel (1.11.0)

struct SpectralScannerPanel: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Caption("MLX spectral scanner")
                Spacer()
                if let r = model.spectralReading {
                    Text(r.usesGPU ? "MLX GPU" : "CPU")
                        .font(.system(size: 9.5, weight: .bold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill((r.usesGPU ? Theme.green : Theme.accent).opacity(0.20)))
                        .foregroundStyle(r.usesGPU ? Theme.green : Theme.accent)
                }
            }

            if let reading = model.spectralReading {
                HStack {
                    Text(reading.body.fullName)
                        .font(.system(size: 11.5, weight: .semibold)).lineLimit(1)
                    Spacer()
                    Text(String(format: "SNR %.0f · %.2f ms", reading.signalToNoise, reading.milliseconds))
                        .font(.system(size: 9.5)).monospacedDigit().foregroundStyle(.secondary)
                }

                // 64-band reflectance / absorption spectrum curve
                Canvas { ctx, size in
                    let w = size.width, h = size.height
                    // Grid lines
                    for k in 1...3 {
                        let y = h * CGFloat(k) / 4.0
                        var g = Path(); g.move(to: CGPoint(x: 0, y: y)); g.addLine(to: CGPoint(x: w, y: y))
                        ctx.stroke(g, with: .color(Color.primary.opacity(0.08)), lineWidth: 0.7)
                    }
                    // Anomaly band highlight
                    if let anom = reading.anomaly {
                        let frac = CGFloat((anom.wavelengthMicrons - SpectralReading.minMicrons) / (SpectralReading.maxMicrons - SpectralReading.minMicrons))
                        let x = frac * w
                        var band = Path(); band.move(to: CGPoint(x: x, y: 0)); band.addLine(to: CGPoint(x: x, y: h))
                        ctx.stroke(band, with: .color(Theme.gold.opacity(0.75)), style: StrokeStyle(lineWidth: 1.5, dash: [3, 2]))
                    }
                    // Spectrum curve
                    var curve = Path(), fill = Path()
                    let n = reading.reflectance.count
                    for i in 0..<n {
                        let x = w * CGFloat(i) / CGFloat(max(1, n - 1))
                        let y = h * (1.0 - CGFloat(Double(reading.reflectance[i]).clamped(0, 1)))
                        if i == 0 { curve.move(to: CGPoint(x: x, y: y)); fill.move(to: CGPoint(x: x, y: h)); fill.addLine(to: CGPoint(x: x, y: y)) }
                        else { curve.addLine(to: CGPoint(x: x, y: y)); fill.addLine(to: CGPoint(x: x, y: y)) }
                    }
                    fill.addLine(to: CGPoint(x: w, y: h)); fill.closeSubpath()
                    ctx.fill(fill, with: .linearGradient(Gradient(colors: [Theme.ice.opacity(0.32), Theme.ice.opacity(0.03)]), startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: h)))
                    ctx.stroke(curve, with: .color(Theme.ice), lineWidth: 1.8)
                }
                .frame(height: 68)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.05)))

                HStack {
                    Text("0.4 µm").font(.system(size: 8.5)).foregroundStyle(.secondary)
                    Spacer()
                    Text("1.5 µm").font(.system(size: 8.5)).foregroundStyle(.secondary)
                    Spacer()
                    Text("2.8 µm").font(.system(size: 8.5)).foregroundStyle(.secondary)
                    Spacer()
                    Text("4.2 µm").font(.system(size: 8.5)).foregroundStyle(.secondary)
                }

                // Composition breakdown bars
                VStack(spacing: 4) {
                    ForEach(reading.composition.entries, id: \.name) { item in
                        HStack(spacing: 6) {
                            Text(item.formula)
                                .font(.system(size: 9.5, weight: .bold)).monospacedDigit()
                                .frame(width: 34, alignment: .leading)
                            GeometryReader { g in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.primary.opacity(0.10))
                                    Capsule().fill(Theme.accent).frame(width: g.size.width * CGFloat(Double(item.share).clamped(0, 1)))
                                }
                            }.frame(height: 5)
                            Text(String(format: "%2.0f%%", item.share * 100))
                                .font(.system(size: 9.5)).monospacedDigit().foregroundStyle(.secondary)
                                .frame(width: 28, alignment: .trailing)
                        }
                    }
                }

                if let anom = reading.anomaly {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Image(systemName: "sparkle.magnifyingglass").font(.system(size: 10)).foregroundStyle(Theme.gold)
                            Text(anom.title).font(.system(size: 10.5, weight: .semibold)).lineLimit(1)
                            Spacer()
                            Text(String(format: "%.0f%%", anom.confidence * 100))
                                .font(.system(size: 9.5, weight: .bold)).foregroundStyle(Theme.green)
                        }
                        Text(anom.detail).font(.system(size: 9.5)).foregroundStyle(.secondary).lineLimit(2)
                    }
                    .padding(7)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Theme.gold.opacity(0.10)))
                }

                HStack(spacing: 6) {
                    Button {
                        model.refreshSpectralScan(chime: true)
                    } label: {
                        Label("Rescan", systemImage: "waveform.path.ecg")
                            .font(.system(size: 10.5, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                            .foregroundStyle(.white)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Theme.accent))
                    }.buttonStyle(.plain)

                    if AtmosphereProfile.of(reading.body) != nil {
                        Button {
                            model.computeLiveAerobrakeCorridor(for: reading.body)
                        } label: {
                            Text("Corridor")
                                .font(.system(size: 10.5, weight: .semibold))
                                .padding(.horizontal, 10).padding(.vertical, 4)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.10)))
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
        .hudCard()
    }
}

// MARK: - Live MLX Aerobraking Corridor HUD Card (1.11.0)

struct LiveAerobrakeCorridorCard: View {
    @ObservedObject var model: AppModel

    var body: some View {
        if let result = model.liveAerobrakeResult {
            let safeCount = result.cells.filter { $0.x > 0 && $0.z < Float(Aerodynamics.heatLimit) }.count
            let skipCount = result.cells.filter { $0.x < 0 }.count
            let hotCount  = result.cells.count - safeCount - skipCount
            let total = max(1, result.cells.count)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Caption("MLX aerobrake corridor")
                    Spacer()
                    Text(result.usesGPU ? "MLX GPU" : "CPU")
                        .font(.system(size: 9.5, weight: .bold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill((result.usesGPU ? Theme.green : Theme.accent).opacity(0.20)))
                        .foregroundStyle(result.usesGPU ? Theme.green : Theme.accent)
                }
                Text(String(format: "%@ entry envelope · %.2f ms", Catalog.body(result.request.body).name, result.milliseconds))
                    .font(.system(size: 10.5, weight: .semibold)).lineLimit(1)
                // Visual corridor band bar (Thermal Overload | Safe Capture | Skip-Out)
                GeometryReader { g in
                    HStack(spacing: 1) {
                        Rectangle().fill(Theme.red.opacity(0.85)).frame(width: g.size.width * CGFloat(hotCount) / CGFloat(total))
                        Rectangle().fill(Theme.green.opacity(0.90)).frame(width: g.size.width * CGFloat(safeCount) / CGFloat(total))
                        Rectangle().fill(Theme.ice.opacity(0.85)).frame(width: g.size.width * CGFloat(skipCount) / CGFloat(total))
                    }
                    .clipShape(Capsule())
                }.frame(height: 8)
                HStack(spacing: 8) {
                    legendDot(Theme.red, "Thermal \(Int(round(Double(hotCount) * 100 / Double(total))))%")
                    legendDot(Theme.green, "Safe \(Int(round(Double(safeCount) * 100 / Double(total))))%")
                    legendDot(Theme.ice, "Skip \(Int(round(Double(skipCount) * 100 / Double(total))))%")
                }
            }
            .hudCard()
        }
    }

    private func legendDot(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 3) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label).font(.system(size: 9.5, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

// MARK: - HUD Audio Mute / Volume Toggle (1.11.0)

struct AudioTogglePill: View {
    @ObservedObject var model: AppModel
    @State private var showPopover = false

    var body: some View {
        Button {
            model.settings.audio.isOn.toggle()
        } label: {
            Image(systemName: model.settings.audio.isOn ? "speaker.wave.2.fill" : "speaker.slash.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(model.settings.audio.isOn ? .white : .primary)
                .padding(.horizontal, 8).padding(.vertical, 5)
                .background {
                    if model.settings.audio.isOn { Capsule().fill(Theme.accent) } else { Capsule().fill(.clear).glass() }
                }
        }
        .buttonStyle(.plain)
        .help(model.settings.audio.isOn ? "Mute procedural audio" : "Enable procedural audio")
        .contextMenu {
            Button(model.settings.audio.isOn ? "Mute Audio" : "Enable Audio") { model.settings.audio.isOn.toggle() }
            Button("Cinematic (Hull Conduction)") { model.settings.audio.mode = .cinematic; model.settings.audio.isOn = true }
            Button("Realistic Vacuum") { model.settings.audio.mode = .vacuum; model.settings.audio.isOn = true }
        }
    }
}
