import HelioraCore
import SwiftUI

public struct RootView: View {
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var scheme
    public init(model: AppModel) { self.model = model }

    public var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(Theme.border(scheme)).frame(height: 1)
            page.fillFrame()
        }
        .background {
            ZStack {
                if model.isStill { scheme == .dark ? Color(red: 0.035, green: 0.050, blue: 0.085) : Color(red: 0.84, green: 0.88, blue: 0.93) } else { WindowBackdrop() }
                Theme.tint(scheme)
            }
            .ignoresSafeArea()
        }
        .overlay(alignment: .top) {
            if let n = model.notice {
                Text(n).font(.system(size: 13, weight: .semibold)).padding(.horizontal, 16).padding(.vertical, 9).hudCard(padding: 0)
                    .padding(.top, 92).transition(.move(edge: .top).combined(with: .opacity)).allowsHitTesting(false)
            }
        }
        .animation(.easeOut(duration: 0.2), value: model.notice)
        .frame(minWidth: 1180, minHeight: 780)
        .ignoresSafeArea(edges: .top)
    }

    private var header: some View {
        VStack(spacing: 7) {
            Text("Heliora (2549) · \(model.tab.title)").font(.system(size: 12.5, weight: .semibold)).frame(height: 22)
            HStack(spacing: 5) {
                ForEach(AppTab.allCases) { t in
                    let on = model.tab == t
                    Button { model.tab = t } label: {
                        Text(t.title).font(.system(size: 12, weight: on ? .semibold : .medium)).fontWidth(.expanded)
                            .padding(.horizontal, 12).padding(.vertical, 5.5)
                            .foregroundStyle(on ? .white : .secondary)
                            .background(RoundedRectangle(cornerRadius: 7).fill(on ? Theme.accent : .clear))
                            .contentShape(RoundedRectangle(cornerRadius: 7))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
        .padding(.top, 5).padding(.bottom, 9).frame(maxWidth: .infinity)
        .overlay(alignment: .bottomTrailing) { RulesPill(store: model.telemetry).padding(.trailing, 14).padding(.bottom, 11) }
        .background(scheme == .dark ? Color.black.opacity(0.18) : Color.white.opacity(0.28))
    }

    @ViewBuilder private var page: some View {
        switch model.tab {
        case .flight: FlightDeckView(model: model)
        case .orrery: OrreryView(model: model)
        case .planner: PlannerView(model: model)
        case .atlas: AtlasView(model: model)
        case .engineering: EngineeringView(model: model)
        case .settings: SettingsView(model: model, store: model.telemetry)
        }
    }
}

/// The flight mode, always in view.
private struct RulesPill: View {
    @ObservedObject var store: TelemetryStore
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(Theme.green).frame(width: 7, height: 7)
            Text(store.now.rules.title).font(.system(size: 11.5, weight: .semibold))
        }
        .padding(.horizontal, 11).padding(.vertical, 4.5)
        .background(Capsule().fill(Color.primary.opacity(0.06))).overlay(Capsule().strokeBorder(Theme.border(scheme)))
        .accessibilityLabel("Flight mode: \(store.now.rules.title)")
    }
}
