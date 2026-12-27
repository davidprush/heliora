import HelioraCore
import HelioraMetal
import HelioraMLX
import SwiftUI

// MARK: - MLX Multi-Hop Interplanetary Mission Planner Card

struct MultiHopPlannerCard: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Caption("MLX multi-hop itinerary")
                Spacer()
                if let plan = model.multiHopItinerary {
                    Text(plan.usesGPU ? "MLX GPU" : "CPU")
                        .font(.system(size: 9.5, weight: .bold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill((plan.usesGPU ? Theme.green : Theme.accent).opacity(0.20)))
                        .foregroundStyle(plan.usesGPU ? Theme.green : Theme.accent)
                }
            }
            Menu {
                ForEach(MultiHopPreset.allCases) { p in
                    Button(p.title) { model.multiHopPreset = p; model.solveMultiHop() }
                }
            } label: {
                HStack {
                    Text(model.multiHopPreset.title).font(.system(size: 11.5, weight: .semibold)).lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 9.5))
                }
                .padding(.horizontal, 8).padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.07)))
            }
            .menuStyle(.borderlessButton)

            HStack(spacing: 4) {
                ForEach(MultiHopPreference.allCases) { pref in
                    Button {
                        model.multiHopPreference = pref
                        model.solveMultiHop()
                    } label: {
                        Text(pref.title)
                            .font(.system(size: 10.5, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                            .foregroundStyle(model.multiHopPreference == pref ? .white : .primary)
                            .background(RoundedRectangle(cornerRadius: 6).fill(model.multiHopPreference == pref ? Theme.accent : Color.primary.opacity(0.06)))
                    }.buttonStyle(.plain)
                }
            }

            if let plan = model.multiHopItinerary {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(plan.legs) { leg in
                        HStack(spacing: 6) {
                            Text("\(Catalog.body(leg.origin).name) → \(Catalog.body(leg.destination).name)")
                                .font(.system(size: 11, weight: .semibold)).lineLimit(1)
                            Spacer()
                            Text(String(format: "%.0fd", leg.durationDays))
                                .font(.system(size: 10.5)).monospacedDigit().foregroundStyle(.secondary)
                            Text(String(format: "%.1f km/s", leg.totalDeltaV))
                                .font(.system(size: 10.5, weight: .semibold)).monospacedDigit()
                        }
                        if leg.assistSavings > 0.05 {
                            Text(String(format: "  Gravity assist saves %.2f km/s", leg.assistSavings))
                                .font(.system(size: 9.5)).foregroundStyle(Theme.green)
                        }
                    }
                }
                .padding(.vertical, 2)

                // Fuel budget bar
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(String(format: "Total %.1f km/s · %.0f d", plan.totalDeltaV, plan.totalDays))
                            .font(.system(size: 10.5, weight: .semibold)).monospacedDigit()
                        Spacer()
                        Text(String(format: "Fuel %.0f%%", min(plan.fuelFraction * 100, 199)))
                            .font(.system(size: 10.5, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(plan.fuelFraction <= 0.95 ? Theme.green : Theme.gold)
                    }
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.primary.opacity(0.10))
                            Capsule().fill(plan.fuelFraction <= 0.95 ? Theme.accent : Theme.gold)
                                .frame(width: g.size.width * min(1, max(0.04, plan.fuelFraction)))
                        }
                    }.frame(height: 5)
                }

                // Trade-off comparison strip
                HStack(spacing: 4) {
                    ForEach(plan.tradeoffs, id: \.preference) { item in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.preference.title).font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
                            Text(String(format: "%.1f km/s", item.totalDeltaV)).font(.system(size: 9.5, weight: .semibold)).monospacedDigit()
                            Text(String(format: "%.0f d", item.totalDays)).font(.system(size: 9)).monospacedDigit().foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(5)
                        .background(RoundedRectangle(cornerRadius: 6).fill(item.preference == plan.preference ? Theme.accent.opacity(0.14) : Color.primary.opacity(0.04)))
                    }
                }

                Button {
                    model.executeMultiHopAutopilot()
                } label: {
                    HStack {
                        Image(systemName: "paperplane.fill").font(.system(size: 11))
                        Text("Execute Autopilot").font(.system(size: 11.5, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 6)
                    .foregroundStyle(.white)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Theme.accent))
                }.buttonStyle(.plain)
            }
        }
        .hudCard()
        .onAppear { if model.multiHopItinerary == nil { model.solveMultiHop() } }
    }
}

// MARK: - One-Click Autopilot Burn Execution Banner

struct AutopilotBanner: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let ap = model.simulation.autopilot
        if ap.stage != .idle {
            HStack(spacing: 10) {
                Image(systemName: ap.stage == .overridden ? "hand.raised.fill" : "bolt.horizontal.circle.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(ap.stage == .overridden ? Theme.gold : ap.stage == .complete ? Theme.green : Theme.accent)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Autopilot · \(ap.stage.title)")
                        .font(.system(size: 11.5, weight: .semibold))
                    if let dest = ap.destination {
                        let extra: String = switch ap.stage {
                        case .countdown: String(format: "T-%.1fs · %.2f km/s to %@", ap.countdownSeconds, ap.targetDeltaV, Catalog.body(dest).name)
                        case .burning: String(format: "Δv rem %.2f km/s · Leg %d/%d", ap.remainingDeltaV, ap.legIndex + 1, ap.totalLegs)
                        case .overridden: "Manual flight controls active"
                        case .complete: "Captured at \(Catalog.body(dest).name)"
                        default: "Leg \(ap.legIndex + 1)/\(ap.totalLegs) → \(Catalog.body(dest).name)"
                        }
                        Text(extra).font(.system(size: 10)).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                Spacer(minLength: 8)
                Button(ap.stage.isActive ? "Manual Override" : "Dismiss") {
                    if ap.stage.isActive { model.overrideAutopilot() } else { model.dismissAutopilot() }
                }
                .font(.system(size: 10.5, weight: .semibold))
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Capsule().fill(Color.primary.opacity(0.10)))
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12).padding(.vertical, 7)
            .glass()
            .coversLabels()
            .frame(maxWidth: 420)
        }
    }
}

// MARK: - Visible 3D Surface Rover & Science Beacons Section

struct RoverAndBeaconsSection: View {
    @ObservedObject var model: AppModel
    let t: Telemetry

    var body: some View {
        if t.surface.isLanded {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Caption("Surface rover")
                    Spacer()
                    if model.simulation.rover.isDeployed {
                        Text(String(format: "%.1f m/s", abs(model.simulation.rover.speed)))
                            .font(.system(size: 10.5, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.accent)
                    }
                }
                HStack(spacing: 6) {
                    Button {
                        model.toggleSurfaceRover()
                    } label: {
                        Label(model.simulation.rover.isDeployed ? "Stow Rover" : "Deploy Rover", systemImage: "car.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .frame(maxWidth: .infinity).padding(.vertical, 5)
                            .foregroundStyle(model.simulation.rover.isDeployed ? .white : .primary)
                            .background(RoundedRectangle(cornerRadius: 6).fill(model.simulation.rover.isDeployed ? Theme.accent : Color.primary.opacity(0.08)))
                    }.buttonStyle(.plain)

                    if model.simulation.rover.isDeployed {
                        Button {
                            model.toggleRoverCamera()
                        } label: {
                            Text(model.simulation.rover.cameraMode == .thirdPersonChase ? "Mast Cam" : "Chase Cam")
                                .font(.system(size: 10.5, weight: .semibold))
                                .padding(.horizontal, 8).padding(.vertical, 5)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.08)))
                        }.buttonStyle(.plain)
                    }
                }

                // 3-World Surface Rover Outpost Switcher (Luna · Mars · Titan)
                HStack(spacing: 4) {
                    ForEach(RoverWorld.allCases) { world in
                        Button {
                            model.deployRoverOutpost(world)
                        } label: {
                            Text(world.title)
                                .font(.system(size: 10, weight: .semibold)).lineLimit(1)
                                .frame(maxWidth: .infinity).padding(.vertical, 4)
                                .foregroundStyle(t.reference == world.body ? .white : .primary)
                                .background(RoundedRectangle(cornerRadius: 6).fill(t.reference == world.body ? Theme.accent : Color.primary.opacity(0.08)))
                        }.buttonStyle(.plain)
                    }
                }

                if model.simulation.rover.isDeployed {
                    HStack(spacing: 6) {
                        Button {
                            model.toggleRoverHeadlights()
                        } label: {
                            Label(model.simulation.rover.headlightsOn ? "Lights On" : "Lights Off", systemImage: "headlight.high.beam.fill")
                                .font(.system(size: 10, weight: .semibold))
                                .padding(.horizontal, 7).padding(.vertical, 4)
                                .foregroundStyle(model.simulation.rover.headlightsOn ? .white : .primary)
                                .background(Capsule().fill(model.simulation.rover.headlightsOn ? Theme.gold : Color.primary.opacity(0.08)))
                        }.buttonStyle(.plain)
                        Text(String(format: "Tilt %+.1f° / %+.1f°", model.simulation.rover.pitch.degrees, model.simulation.rover.roll.degrees))
                            .font(.system(size: 10)).monospacedDigit().foregroundStyle(.secondary)
                    }
                }

                HStack(spacing: 5) {
                    Button {
                        model.deploySurfaceBeacon()
                    } label: {
                        Label("Beacon", systemImage: "antenna.radiowaves.left.and.right")
                            .font(.system(size: 10.5, weight: .semibold)).lineLimit(1)
                            .frame(maxWidth: .infinity).padding(.vertical, 5)
                            .foregroundStyle(.white)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Theme.green.opacity(0.85)))
                    }.buttonStyle(.plain)

                    Button {
                        model.drillRoverCoreSample()
                    } label: {
                        Label("Drill Core", systemImage: "arrow.down.to.line.compact")
                            .font(.system(size: 10.5, weight: .semibold)).lineLimit(1)
                            .frame(maxWidth: .infinity).padding(.vertical, 5)
                            .foregroundStyle(.white)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Theme.accent))
                    }.buttonStyle(.plain)
                }

                // Elevation Profile & Rover-to-Orbit Telemetry Link
                let profile = model.simulation.roverElevationProfile(samples: 14)
                if profile.count >= 2 {
                    let lo = profile.min() ?? 0, hi = max((profile.max() ?? 1), lo + 0.5)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text("Elevation profile").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.secondary)
                            Spacer()
                            Text(String(format: "%.0f–%.0f m", lo, hi)).font(.system(size: 9)).monospacedDigit().foregroundStyle(.secondary)
                        }
                        Canvas { ctx, size in
                            var p = Path()
                            for i in profile.indices {
                                let x = size.width * CGFloat(i) / CGFloat(profile.count - 1)
                                let y = size.height * (1.0 - CGFloat((profile[i] - lo) / (hi - lo)))
                                if i == 0 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
                            }
                            ctx.stroke(p, with: .color(Theme.gold), lineWidth: 1.5)
                        }
                        .frame(height: 22)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.05)))
                    }
                }

                let link = model.simulation.roverTelemetryLink()
                HStack(spacing: 4) {
                    Circle().fill(link.isLocked ? Theme.green : Theme.gold).frame(width: 6, height: 6)
                    Text(link.relayName).font(.system(size: 9.5, weight: .semibold)).lineLimit(1)
                    Spacer()
                    Text(String(format: "%.0f dB · %.0f kbps", link.signalDb, link.uplinkKbps))
                        .font(.system(size: 9)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
                }

                let bodyBeacons = model.simulation.beacons.filter { $0.body == t.reference }
                if let latest = bodyBeacons.last {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(latest.label) (\(bodyBeacons.count) deployed)")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(String(format: "g=%.2f m/s² · P=%.3f bar · T=%.0f K", latest.gravity, latest.pressure, latest.temperature))
                            .font(.system(size: 9.5)).monospacedDigit().foregroundStyle(.secondary)
                        Text(latest.geology)
                            .font(.system(size: 9.5)).foregroundStyle(Theme.accent).lineLimit(1)
                    }
                    .padding(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05)))
                }
            }
            .hudCard()
        }
    }
}

// MARK: - Curated Showcase / Grand Tour Director Caption Card

struct ShowcaseDirectorBanner: View {
    @ObservedObject var model: AppModel

    var body: some View {
        if let preset = model.activeShowcasePreset {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Image(systemName: preset.symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.accent)
                    Text(preset.title).font(.system(size: 12.5, weight: .semibold))
                    Spacer()
                    Button("Take Control") { model.takeoverFromShowcase() }
                        .font(.system(size: 10.5, weight: .semibold))
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .foregroundStyle(.white)
                        .background(Capsule().fill(Theme.accent))
                        .buttonStyle(.plain)
                }
                Text(preset.caption)
                    .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 5) {
                    ForEach(ShowcasePreset.allCases) { p in
                        Button {
                            model.launchShowcasePreset(p)
                        } label: {
                            Text(p.title)
                                .font(.system(size: 10.5, weight: .semibold)).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                                .frame(maxWidth: .infinity)
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .foregroundStyle(p == preset ? .white : .primary)
                                .background(Capsule().fill(p == preset ? Theme.accent : Color.primary.opacity(0.08)))
                        }.buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .glass()
            .coversLabels()
            .frame(maxWidth: 660)
        }
    }
}
