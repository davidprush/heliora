import HelioraCore
import SwiftUI

struct ExpeditionPanel: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Label("Exploration Expeditions", systemImage: "map.fill")
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                Button { model.showsExpeditionsPanel = false } label: {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
                }.buttonStyle(.plain)
            }

            if let active = model.expeditionSession.active {
                Text(active.title)
                    .font(.system(size: 13.5, weight: .semibold))
                Text(active.briefing)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(active.disclaimer)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.gold)
                    .fixedSize(horizontal: false, vertical: true)

                Divider()

                VStack(alignment: .leading, spacing: 6) {
                    ForEach(model.expeditionSession.objectives) { obj in
                        HStack(alignment: .top, spacing: 7) {
                            Image(systemName: obj.isComplete ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(obj.isComplete ? Theme.green : .secondary)
                                .font(.system(size: 12))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(obj.title)
                                    .font(.system(size: 12, weight: .medium))
                                    .fixedSize(horizontal: false, vertical: true)
                                Text("\(obj.readingLabel): \(obj.readingValue)")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                            Spacer(minLength: 4)
                            if !obj.isComplete {
                                Button("Log") { model.completeExpeditionObjective(obj.id) }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                            }
                        }
                    }
                }

                HStack(spacing: 8) {
                    Button {
                        model.finishActiveExpedition()
                    } label: {
                        Label("Complete & Log", systemImage: "flag.checkered")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)

                    Button {
                        model.exitExpedition()
                    } label: {
                        Text(model.expeditionSession.isCoopViewer ? "Leave & Restore Flight" : "Exit & Restore Flight")
                            .font(.system(size: 11.5))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            } else {
                Text("Guided solo or co-op flights. Exiting always restores your previous flight.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                ForEach(ExpeditionDefinition.all) { def in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                HStack(spacing: 5) {
                                    Text(def.title).font(.system(size: 12.5, weight: .semibold))
                                    if model.expeditionSession.completedIDs.contains(def.id) {
                                        Image(systemName: "checkmark.seal.fill").foregroundStyle(Theme.green).font(.system(size: 11))
                                    }
                                }
                                Text(def.subtitle).font(.system(size: 11)).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Start") { model.startExpedition(def.id) }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                        }
                        Text(def.disclaimer).font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                    .padding(8)
                    .background(GlassFill(radius: 8))
                }
            }
        }
        .frame(width: 332)
        .hudCard()
    }
}
