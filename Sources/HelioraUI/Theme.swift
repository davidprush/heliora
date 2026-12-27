import AppKit
import SwiftUI

public enum AppearanceChoice: String, CaseIterable, Codable, Identifiable {
    case system, light, dark
    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
    public var scheme: ColorScheme? { self == .system ? nil : self == .light ? .light : .dark }
    var appearance: NSAppearance? { self == .system ? nil : NSAppearance(named: self == .light ? .aqua : .darkAqua) }
}

enum Theme {
    static let accent = Color(red: 0.04, green: 0.52, blue: 1.0)
    static let gold = Color(red: 1.0, green: 0.78, blue: 0.40)
    static let ice = Color(red: 0.56, green: 0.82, blue: 1.0)
    static let green = Color(red: 0.36, green: 0.86, blue: 0.62)
    static let red = Color(red: 1.0, green: 0.42, blue: 0.36)

    static func tint(_ s: ColorScheme) -> Color { s == .dark ? Color(red: 0.016, green: 0.028, blue: 0.060).opacity(0.62) : Color(red: 0.93, green: 0.95, blue: 0.985).opacity(0.52) }
    static func card(_ s: ColorScheme) -> Color { s == .dark ? Color(red: 0.045, green: 0.075, blue: 0.135).opacity(0.62) : .white.opacity(0.70) }
    static func border(_ s: ColorScheme) -> Color { s == .dark ? Color(red: 0.42, green: 0.60, blue: 0.86).opacity(0.26) : Color(red: 0.10, green: 0.22, blue: 0.42).opacity(0.16) }
    /// Gold text needs a darker shade on light backgrounds.
    static func goldText(_ s: ColorScheme) -> Color { s == .dark ? gold : Color(red: 0.60, green: 0.36, blue: 0.0) }
    static func greenText(_ s: ColorScheme) -> Color { s == .dark ? green : Color(red: 0.02, green: 0.46, blue: 0.28) }
    static func caption(_ s: ColorScheme) -> Color { s == .dark ? Color(red: 0.60, green: 0.74, blue: 0.94) : Color(red: 0.22, green: 0.35, blue: 0.55) }
}

/// The suite's window backing: hudWindow material blended with what is behind the window.
struct WindowBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

struct CardStyle: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    var padding: CGFloat = 14
    var overScene = false
    func body(content: Content) -> some View {
        content.padding(padding)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(overScene ? Color(red: 0.012, green: 0.025, blue: 0.055).opacity(0.95) : Theme.card(scheme)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(overScene ? Color(red: 0.45, green: 0.66, blue: 0.95).opacity(0.30) : Theme.border(scheme), lineWidth: 1))
    }
}

extension View {
    func card(padding: CGFloat = 14) -> some View { modifier(CardStyle(padding: padding)) }
    /// Cards above the 3D view stay dark in both themes, because space is dark in both.
    func hudCard(padding: CGFloat = 12) -> some View { modifier(CardStyle(padding: padding, overScene: true)).coversLabels().environment(\.colorScheme, .dark) }
    func fillFrame(_ alignment: Alignment = .topLeading) -> some View { frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment) }
}

struct Caption: View {
    @Environment(\.colorScheme) private var scheme
    let text: String
    var gold = false
    init(_ text: String, gold: Bool = false) { self.text = text; self.gold = gold }
    var body: some View {
        Text(text.uppercased()).font(.system(size: 10, weight: .semibold)).fontWidth(.expanded).tracking(0.7)
            .foregroundStyle(gold ? Theme.goldText(scheme) : Theme.caption(scheme)).lineLimit(1)
    }
}

struct Row: View {
    let name: String, value: String
    var tint: Color?
    init(_ name: String, _ value: String, tint: Color? = nil) { self.name = name; self.value = value; self.tint = tint }
    var body: some View {
        HStack(spacing: 8) {
            Text(name).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 4)
            Text(value).fontWeight(.semibold).monospacedDigit().foregroundStyle(tint ?? .primary).lineLimit(1).minimumScaleFactor(0.7)
        }
        .font(.system(size: 12))
        .accessibilityElement(children: .combine)
    }
}

struct Meter: View {
    let value: Double
    var colors: [Color] = [Theme.accent, Theme.ice]
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.12))
                Capsule().fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)).frame(width: max(5, g.size.width * min(1, max(0, value))))
            }
        }
        .frame(height: 6)
    }
}

/// A row of choices with one selected, drawn the same in every theme.
struct Choice<Value: Hashable>: View {
    @Environment(\.colorScheme) private var scheme
    let options: [(Value, String)]
    @Binding var selection: Value
    var stretch = false
    var body: some View {
        HStack(spacing: 6) {
            ForEach(options.indices, id: \.self) { i in
                let on = options[i].0 == selection
                Button { selection = options[i].0 } label: {
                    Text(options[i].1).font(.system(size: 12, weight: .medium)).lineLimit(1).fixedSize(horizontal: !stretch, vertical: true)
                        .padding(.horizontal, 10).padding(.vertical, 5).frame(maxWidth: stretch ? .infinity : nil)
                        .foregroundStyle(on ? .white : .primary)
                        .background(RoundedRectangle(cornerRadius: 7).fill(on ? Theme.accent : Color.primary.opacity(0.05)))
                        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(on ? .clear : Theme.border(scheme)))
                        .contentShape(RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

struct ActionButton: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var enabled
    let title: String
    var icon: String?
    var primary = false
    let action: () -> Void
    init(_ title: String, icon: String? = nil, primary: Bool = false, action: @escaping () -> Void) { self.title = title; self.icon = icon; self.primary = primary; self.action = action }
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon) }
                Text(title).lineLimit(1).minimumScaleFactor(0.8)
            }
            .font(.system(size: 12, weight: .semibold)).padding(.horizontal, 12).padding(.vertical, 7).frame(maxWidth: .infinity)
            .foregroundStyle(primary ? .white : .primary)
            .background(RoundedRectangle(cornerRadius: 8).fill(primary ? Theme.accent : Color.primary.opacity(0.07)))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(primary ? .clear : Theme.border(scheme)))
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain).opacity(enabled ? 1 : 0.45)
    }
}
