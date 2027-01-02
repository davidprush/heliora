import SwiftUI

/// Collects Flight Deck geometry only when a layout check attaches a recorder.
final class FlightLayoutRecorder {
    var frames: [String: [CGRect]] = [:]
}

private struct FlightLayoutRecorderKey: EnvironmentKey {
    static let defaultValue: FlightLayoutRecorder? = nil
}
extension EnvironmentValues {
    var flightLayoutRecorder: FlightLayoutRecorder? {
        get { self[FlightLayoutRecorderKey.self] }
        set { self[FlightLayoutRecorderKey.self] = newValue }
    }
}

private struct FlightLayoutPreference: PreferenceKey {
    static let defaultValue: [String: [CGRect]] = [:]
    static func reduce(value: inout [String: [CGRect]], nextValue: () -> [String: [CGRect]]) {
        for (key, frames) in nextValue() { value[key, default: []].append(contentsOf: frames) }
    }
}

private struct FlightLayoutModifier: ViewModifier {
    @Environment(\.flightLayoutRecorder) private var recorder
    let name: String
    func body(content: Content) -> some View {
        if recorder != nil {
            content.background {
                GeometryReader { g in
                    Color.clear.preference(key: FlightLayoutPreference.self, value: [name: [g.frame(in: .global)]])
                }
            }
        } else {
            content
        }
    }
}

private struct CollectFlightLayout: ViewModifier {
    @Environment(\.flightLayoutRecorder) private var recorder
    func body(content: Content) -> some View {
        if let recorder {
            content.onPreferenceChange(FlightLayoutPreference.self) { recorder.frames = $0 }
        } else {
            content
        }
    }
}

extension View {
    func flightLayout(_ name: String) -> some View { modifier(FlightLayoutModifier(name: name)) }
    func collectFlightLayout() -> some View { modifier(CollectFlightLayout()) }
}
