import HelioraCore
import SwiftUI

// MARK: - 1.15.0 Shared Exploration Panels: Co-Op Challenges, Guided Tour, Flight Log & Sky Events Calendar

/// Co-Op Challenges panel (Rank 3): 6 non-combat shared challenges with live crew telemetry and milestone pills.
struct CoopChallengesPanel: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let active = model.challengeEngine.activeChallenge
        let prog = model.challengeEngine.progressByID[active] ?? CoopChallengeProgress(challengeID: active)

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Caption("Shared Exploration · Non-Combat")
                    Text("Co-Op Challenges")
                        .font(.system(size: 16, weight: .bold))
                }
                Spacer()
                Text("\(model.challengeEngine.completedCount) of \(CoopChallengeID.allCases.count) complete")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Theme.gold)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Theme.gold.opacity(0.16), in: Capsule())
            }

            Divider()

            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Caption("Challenges")
                    ForEach(CoopChallengeID.allCases) { id in
                        let entry = model.challengeEngine.progressByID[id] ?? CoopChallengeProgress(challengeID: id)
                        let selected = id == active
                        Button { model.selectChallenge(id) } label: {
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(id.title)
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .lineLimit(1)
                                    Text(id.subtitle)
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 4)
                                Text(entry.isCompleted ? "Complete" : (selected ? "Active" : "Open"))
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(entry.isCompleted ? Theme.green : (selected ? Color.white : .secondary))
                                    .padding(.horizontal, 7).padding(.vertical, 2.5)
                                    .background(entry.isCompleted ? Theme.green.opacity(0.16) : (selected ? Theme.accent : Color.primary.opacity(0.08)), in: Capsule())
                            }
                            .padding(.horizontal, 8).padding(.vertical, 6)
                            .background(Color.primary.opacity(selected ? 0.11 : 0.04), in: RoundedRectangle(cornerRadius: 8))
                        }.buttonStyle(.plain)
                    }
                }
                .frame(width: 310)

                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Caption("Active Challenge")
                            Spacer()
                            Text(String(format: "%.0f%%", prog.fractionComplete * 100))
                                .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(Theme.ice)
                        }
                        Text(active.title)
                            .font(.system(size: 15, weight: .bold))
                        Text(active.briefing)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                        ProgressView(value: prog.fractionComplete)
                            .tint(Theme.accent)
                        HStack(spacing: 6) {
                            ForEach(active.steps, id: \.self) { step in
                                let done = prog.completedSteps.contains(step)
                                Text((done ? "✓ " : "") + step)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(done ? Theme.green : .primary)
                                    .padding(.horizontal, 7).padding(.vertical, 3)
                                    .background(done ? Theme.green.opacity(0.16) : Color.primary.opacity(0.08), in: Capsule())
                                    .lineLimit(1)
                            }
                        }
                    }
                    .padding(12)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))

                    HStack(spacing: 8) {
                        Button("Log Next Step") { model.advanceActiveChallengeStep() }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                        Button("Save Postcard") { model.saveFlightPostcard() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        Spacer()
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(16)
        .frame(width: 740)
        .hudCard()
    }
}

/// Guided Tour (scripted offline narration), Flight Log & Sky Events Calendar panel (Ranks 4, 5, 6).
struct GuidedTourFlightLogPanel: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let ch = model.guidedTour.activeChapter

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Caption("Scripted Offline Narration · Deterministic")
                    Text("Guided Tour, Flight Log & Sky Events")
                        .font(.system(size: 16, weight: .bold))
                }
                Spacer()
                Text("Chapter \(ch.rawValue) of \(GuidedTourChapter.allCases.count)")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Theme.ice)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Theme.ice.opacity(0.15), in: Capsule())
            }

            // Chapter strip
            HStack(spacing: 5) {
                ForEach(GuidedTourChapter.allCases) { item in
                    let on = item == ch
                    Button { model.selectGuidedChapter(item) } label: {
                        Text(item.shortTitle)
                            .font(.system(size: 10.5, weight: on ? .bold : .medium))
                            .foregroundStyle(on ? Color.white : .primary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(on ? Theme.accent : Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
                            .lineLimit(1)
                    }.buttonStyle(.plain)
                }
            }

            HStack(alignment: .top, spacing: 12) {
                // Left: Narration Card + Sky Events Calendar
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Caption("Narration Card")
                            Spacer()
                            Text(model.guidedTour.captionsEnabled ? "Captions On" : "Captions Off")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Theme.gold)
                        }
                        Text(ch.headline)
                            .font(.system(size: 14, weight: .bold))
                        Text(ch.scriptedNarration)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                        HStack(spacing: 5) {
                            ForEach(ch.factPills, id: \.self) { fact in
                                Text(fact)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(Theme.ice)
                                    .padding(.horizontal, 7).padding(.vertical, 2.5)
                                    .background(Theme.ice.opacity(0.14), in: Capsule())
                                    .lineLimit(1)
                            }
                        }
                        HStack(spacing: 6) {
                            Button("Previous") { model.guidedTour.previousChapter() }.buttonStyle(.bordered).controlSize(.small)
                            Button(model.guidedTour.isPlaying ? "Pause" : "Play") { model.guidedTour.isPlaying.toggle() }.buttonStyle(.borderedProminent).controlSize(.small)
                            Button("Next") { model.guidedTour.nextChapter() }.buttonStyle(.bordered).controlSize(.small)
                            Spacer()
                            Button("Instant Reset") { model.guidedTour.resetChapter() }.buttonStyle(.bordered).controlSize(.small)
                        }
                    }
                    .padding(10)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))

                    VStack(alignment: .leading, spacing: 5) {
                        Caption("Solar System Sky Events Calendar")
                        ForEach(model.solarSystemEvents.prefix(4)) { ev in
                            HStack(spacing: 8) {
                                Text(ev.title)
                                    .font(.system(size: 11, weight: .semibold))
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                Text(ev.durationLabel)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                Button("Jump") { model.jumpToSolarSystemEvent(ev) }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                            }
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 7))
                        }
                    }
                    .padding(10)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
                }
                .frame(maxWidth: .infinity)

                // Right: Flight Log & Postcard
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Caption("Flight Log & Postcards")
                        Spacer()
                        Text("\(model.flightLogEntries.count) moments")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Theme.gold)
                    }
                    ForEach(model.flightLogEntries.prefix(5)) { entry in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.title)
                                .font(.system(size: 11.5, weight: .semibold))
                                .lineLimit(1)
                            Text("\(entry.location) · Sol \(entry.simulationSol) · \(entry.crewSummary)")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.62)
                                .allowsTightening(true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 8).padding(.vertical, 6)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                    }
                    Spacer(minLength: 0)
                    Button("Save Captioned Postcard") { model.saveFlightPostcard() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }
                .frame(width: 260)
            }
        }
        .padding(16)
        .frame(width: 760)
        .hudCard()
    }
}
