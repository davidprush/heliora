import HelioraCore
import SwiftUI

// MARK: - 1.15.0 Cross-Network Co-Op Lobby & Peer Pairing HUD Panels (Light & Dark Blurred-Glass)

/// Cross-network Co-Op Lobby panel: ordered fallback (LAN -> Tailscale), Link Quality, Shared Demo Director, and Reconnect status.
struct CrossNetworkCoopLobbyPanel: View {
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Caption("Multi-Mac Co-Op · Protocol v2")
                    Text("Cross-Network Co-Op Lobby")
                        .font(.system(size: 16, weight: .bold))
                }
                Spacer(minLength: 8)
                pill(model.crossNetLinkHealth.label, color: healthColor)
                pill(model.crossNetActivePath.label, color: Theme.ice)
                pill("Encrypted", color: Theme.green)
                Button { model.closeCrossNetworkLobby() } label: {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.plain)
                .help("Close co-op lobby (Esc)")
                .accessibilityLabel("Close co-op lobby")
            }

            Divider()

            HStack(alignment: .top, spacing: 12) {
                // Left column: Crew + Ordered Fallback
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Caption("Crew · \(model.simulation.coopDeck.sessionID)")
                            Spacer()
                            Text("\(model.simulation.coopDeck.peers.count) of 4 seats")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        ForEach(model.simulation.coopDeck.peers) { peer in
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(peer.isLocal ? Theme.accent : Theme.green)
                                    .frame(width: 8, height: 8)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(peer.callsign)
                                        .font(.system(size: 12, weight: .semibold))
                                        .lineLimit(1)
                                    Text(peer.role.title)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 4)
                                pill(peer.isLocal ? "Local" : (peer.pingMs > 10 ? "Tailscale direct" : "LAN · Bonjour"),
                                     color: peer.isLocal ? Theme.accent : (peer.pingMs > 10 ? Theme.ice : Theme.green))
                                Text(peer.isLocal ? "—" : String(format: "%.0f ms", peer.pingMs))
                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                    .frame(width: 44, alignment: .trailing)
                            }
                            .padding(.horizontal, 8).padding(.vertical, 6)
                            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Caption("Ordered Connection Fallback")
                        HStack(spacing: 6) {
                            fallbackStep("1", "LAN Bonjour", model.crossNetActivePath == .lanBonjour ? "Connected" : "Tried first", active: model.crossNetActivePath == .lanBonjour)
                            fallbackStep("2", "Last LAN", model.crossNetActivePath == .lanDirect ? "Connected" : "2 s timeout", active: model.crossNetActivePath == .lanDirect)
                            fallbackStep("3", "Tailscale", (model.crossNetActivePath == .tailscaleDirect || model.crossNetActivePath == .tailscaleRelayed) ? "Connected" : "5 s timeout", active: model.crossNetActivePath == .tailscaleDirect || model.crossNetActivePath == .tailscaleRelayed)
                            fallbackStep("4", "Manual", "Solo fallback", active: model.crossNetActivePath == .manualFallback)
                        }
                        HStack(spacing: 6) {
                            TextField("Tailscale MagicDNS name or 100.x address", text: $model.crossNetPeerAddressInput)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11, design: .monospaced))
                            Button("Connect") { model.connectCrossNetworkPeer() }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                            Button("Pair Mac") { model.openPeerPairingPanel() }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                        }
                    }
                }
                .frame(maxWidth: .infinity)

                // Right column: Link Quality + Shared Demo Director + Reconnect
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Caption("Link Quality")
                        metricRow("Round-trip time", String(format: "%.0f ms", model.crossNetRTTMs))
                        metricRow("Jitter", String(format: "%.0f ms", model.crossNetJitterMs))
                        metricRow("Interpolation buffer", "100 ms")
                        metricRow("Snapshot rate", model.crossNetRTTMs > 150 ? "10 Hz" : "20 Hz")
                        metricRow("Authority", "Host: session · Each Mac: own ship")
                    }
                    .padding(10)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Caption("Shared Demo Director")
                            Spacer()
                            pill("Host Director", color: Theme.gold)
                        }
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5)], spacing: 5) {
                            ForEach(DemoDirectorPreset.allCases) { p in
                                let active = p == model.simulation.demoDirector.activePreset && model.simulation.demoDirector.isActive
                                Button { model.broadcastDirectorPreset(p) } label: {
                                    Text(p.title)
                                        .font(.system(size: 10.5, weight: active ? .bold : .medium))
                                        .foregroundStyle(active ? Color.white : .primary)
                                        .frame(maxWidth: .infinity)
                                        .padding(.horizontal, 6).padding(.vertical, 5)
                                        .background(active ? Theme.accent : Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                                        .lineLimit(1)
                                }.buttonStyle(.plain)
                            }
                        }
                        HStack(spacing: 6) {
                            Button("Instant Reset") { model.resetDemoDirectorPreset() }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            Spacer()
                            Toggle("Follow Director Camera", isOn: $model.crossNetSettings.followDirectorCamera)
                                .toggleStyle(.switch)
                                .controlSize(.mini)
                                .font(.system(size: 10.5))
                        }
                    }
                    .padding(10)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))

                    HStack(spacing: 8) {
                        Text("If the link drops, local flight keeps running and retries for 30 s.")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Solo Offline") { model.switchToSoloOffline() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                }
                .frame(width: 310)
            }
        }
        .padding(16)
        .frame(width: 760)
        .hudCard()
        .overlay(alignment: .bottom) {
            if model.pendingDirectorCue != nil {
                HStack(spacing: 8) {
                    Text("Director cue waiting for approval")
                        .font(.system(size: 11, weight: .semibold))
                    Spacer()
                    Button("Decline") { model.declinePendingDirectorCue() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button("Allow cue") { model.acceptPendingDirectorCue() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }
                .padding(8)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                .padding(10)
            }
        }
    }

    private var healthColor: Color {
        switch model.crossNetLinkHealth {
        case .synced: return Theme.green
        case .weakLink, .reconnecting: return Theme.gold
        case .soloOffline: return .secondary
        }
    }

    private func pill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(color.opacity(0.15), in: Capsule())
            .lineLimit(1)
    }

    private func fallbackStep(_ num: String, _ title: String, _ status: String, active: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Text(num)
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 16, height: 16)
                    .background(active ? Theme.green : Color.secondary.opacity(0.6), in: Circle())
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold))
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            Text(status)
                .font(.system(size: 9.5))
                .foregroundStyle(active ? Theme.green : .secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(7)
        .background(Color.primary.opacity(active ? 0.10 : 0.04), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(active ? Theme.green.opacity(0.6) : Theme.border(scheme), lineWidth: 1))
    }

    private func metricRow(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k).font(.system(size: 11)).foregroundStyle(.secondary)
            Spacer(minLength: 6)
            Text(v).font(.system(size: 11, weight: .semibold)).lineLimit(1)
        }
    }
}

/// Approved-Peer Pairing & Allowlist panel following Scintora's 1 Find -> 2 Compare -> 3 Allow flow.
/// Pairing digits are one-time comparison digits inside this dialog; no reusable pairing/invite code sits in Settings.
struct PeerPairingPanel: View {
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var scheme

    private let steps = ["Find", "Compare", "Allow"]

    private static func astronomySymbolIcon(_ name: String) -> String {
        switch name.lowercased() {
        case "orbit": return "circle.dashed"
        case "moon": return "moon.fill"
        case "star": return "star.fill"
        case "comet": return "sparkle"
        case "ring": return "circle.circle"
        case "aurora": return "rays"
        case "corona": return "sun.max.fill"
        case "pulsar": return "dot.radiowaves.left.and.right"
        case "nebula": return "cloud.fill"
        case "eclipse": return "moon.circle.fill"
        case "transit": return "circle.and.line.horizontal"
        case "aphelion": return "arrow.up.right.circle"
        case "zenith": return "arrow.up.circle"
        case "solstice": return "sun.horizon.fill"
        case "nova": return "sparkles"
        default: return "sparkle"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "link")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 1) {
                    Caption("Approved-Peer Model · Keychain Identity")
                    Text("Pair a Mac")
                        .font(.system(size: 16, weight: .bold))
                }
                Spacer()
                // Scintora-style 1 Find -> 2 Compare -> 3 Allow step breadcrumb
                HStack(spacing: 6) {
                    ForEach(1...3, id: \.self) { i in
                        let current = model.pairingStepIndex
                        Text("\(i) \(steps[i - 1])")
                            .font(.system(size: 11, weight: i == current ? .semibold : .regular))
                            .foregroundStyle(i == current ? Theme.accent : (i < current ? Theme.green : .secondary))
                        if i < 3 {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 8))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Divider()

            HStack(alignment: .top, spacing: 12) {
                // Left: Find -> Compare -> Allow interactive flow
                VStack(alignment: .leading, spacing: 10) {
                    // Step 1: Find
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Caption("1 · Find the other Mac")
                            Spacer()
                            Text("LAN Bonjour or Tailscale")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Theme.ice)
                        }
                        HStack(spacing: 6) {
                            TextField("Address of the other Mac, such as explorer-mac.tailnet-example.ts.net", text: $model.crossNetPeerAddressInput)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11, design: .monospaced))
                            Button("Connect") { model.startPairingWithInputHost() }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                        }
                        HStack(spacing: 6) {
                            Button(model.crossNetHosting ? "Hosting" : "Host This Mac") { model.hostCrossNetworkFromGUI() }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .disabled(model.crossNetHosting)
                            if model.crossNetHosting {
                                Text(String(model.pairingCodeDisplay.prefix(3)) + " " + String(model.pairingCodeDisplay.suffix(3)))
                                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                                    .foregroundStyle(Theme.accent)
                                Text("port \(model.crossNetListeningPort)")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 4)
                        }
                        TextField("Pairing code shown on the other Mac", text: $model.pairingCodeInput)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11, design: .monospaced))
                    }
                    .padding(10)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))

                    // Step 2: Compare 4 astronomy symbols & 6 one-time digits (stays visible in dialog; not a reusable Settings code)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Caption("2 · Compare symbols & digits", minimumScale: 0.72)
                            Spacer()
                            Text("One-time · expires in \(model.pairingSecondsRemaining) s")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Theme.goldText(scheme))
                        }
                        Text("Both Macs should show the same four astronomy symbols and six digits. If they differ, cancel immediately.")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                        HStack(spacing: 8) {
                            HStack(spacing: 5) {
                                ForEach(Array(model.pairingVerification.symbols.prefix(4).enumerated()), id: \.offset) { _, sym in
                                    VStack(spacing: 2) {
                                        Image(systemName: Self.astronomySymbolIcon(sym))
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(Theme.ice)
                                        Text(sym)
                                            .font(.system(size: 9, weight: .semibold))
                                            .lineLimit(1)
                                    }
                                    .frame(minWidth: 40)
                                    .padding(.vertical, 5)
                                    .padding(.horizontal, 4)
                                    .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 7))
                                }
                            }
                            Text(model.pairingVerification.number)
                                .font(.system(size: 20, weight: .bold, design: .monospaced))
                                .foregroundStyle(Theme.accent)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                    .padding(10)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))

                    // Step 3: Allow
                    VStack(alignment: .leading, spacing: 6) {
                        Caption("3 · Allow on this Mac")
                        HStack(spacing: 6) {
                            ForEach(["Crew & Director", "Demo Viewer", "Ask Each Time"], id: \.self) { perm in
                                let selected = model.pairingPermissionChoice == perm
                                Button { model.pairingPermissionChoice = perm } label: {
                                    Text(perm)
                                        .font(.system(size: 10.5, weight: selected ? .bold : .medium))
                                        .foregroundStyle(selected ? Color.white : .primary)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 5)
                                        .background(selected ? Theme.accent : Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
                                }.buttonStyle(.plain)
                            }
                        }
                        HStack(spacing: 8) {
                            Button("They Differ") { model.rejectPendingPairedPeer() }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            Spacer()
                            Button("They Match · Allow") { model.approvePendingPairedPeer() }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                        }
                    }
                    .padding(10)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
                }
                .frame(width: 350)

                // Right: Approved Peers Allowlist + Session Protection
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Caption("Approved Peers Allowlist")
                            Spacer()
                            Text("\(model.approvedPeers.count) paired")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        ForEach(model.approvedPeers) { peer in
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(peer.displayName)
                                        .font(.system(size: 12, weight: .semibold))
                                        .lineLimit(1)
                                    Text(peer.id)
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 4)
                                Text(peer.lastPath.label)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(Theme.ice)
                                    .lineLimit(1)
                                Button("Revoke") { model.revokeApprovedPeer(peer.id) }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                            }
                            .padding(.horizontal, 8).padding(.vertical, 6)
                            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Caption("Session Protection")
                        Toggle("Ask before a paired peer joins", isOn: $model.crossNetSettings.askBeforePairedPeerJoins)
                            .toggleStyle(.switch).controlSize(.mini).font(.system(size: 11))
                        Toggle("Allow legacy LAN peers (unencrypted)", isOn: $model.crossNetSettings.allowLegacyLANPeers)
                            .toggleStyle(.switch).controlSize(.mini).font(.system(size: 11))
                        Toggle("LAN only (refuse non-LAN peers)", isOn: $model.crossNetSettings.lanOnlyMode)
                            .toggleStyle(.switch).controlSize(.mini).font(.system(size: 11))
                    }
                    .padding(10)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(16)
        .frame(width: 760)
        .hudCard()
    }
}
