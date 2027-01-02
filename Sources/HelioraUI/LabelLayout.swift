import SwiftUI

/// Where names go over a 3D view, so that no panel, button or edge covers them.
enum LabelLayout {
    /// Space kept between a name and a panel, and between a name and the edge of the view.
    static let gap: CGFloat = 5, edge: CGFloat = 4

    /// The place of a name, or nil where it would be covered. The gap is the way from the body to the text, above it when negative.
    static func place(_ size: CGSize, at point: CGPoint, gap lift: CGFloat, in view: CGSize, covered: [CGRect], taken: (CGRect) -> Bool = { _ in false }, tries: Int = 0) -> CGRect? {
        guard !covered.contains(where: { $0.contains(point) }) else { return nil }
        let below = lift >= 0, off = abs(lift), field = CGRect(origin: .zero, size: view).insetBy(dx: edge, dy: edge)
        guard size.width < field.width, size.height < field.height else { return nil }
        /// Moves a name that runs over the edge back into the view.
        func inside(_ r: CGRect) -> CGRect { CGRect(x: min(max(r.minX, field.minX), field.maxX - r.width), y: min(max(r.minY, field.minY), field.maxY - r.height), width: r.width, height: r.height) }
        func row(_ under: Bool) -> CGRect { inside(CGRect(x: point.x - size.width / 2, y: point.y + (under ? off + 3 : -off - size.height), width: size.width, height: size.height)) }
        func isClear(_ r: CGRect) -> Bool { field.insetBy(dx: -0.5, dy: -0.5).contains(r) && !covered.contains { $0.insetBy(dx: -gap + 0.5, dy: -gap + 0.5).intersects(r) } }
        // First its own place, then the other side of the body, then a step to the side that still leaves it next to the body.
        for r in [row(below), row(!below)] {
            var spots = [r]
            for c in covered where c.insetBy(dx: -gap, dy: -gap).intersects(r) { for x in [c.minX - gap - size.width, c.maxX + gap] where abs(x - r.minX) <= size.width / 2 + 16 { spots.append(CGRect(x: x, y: r.minY, width: size.width, height: size.height)) } }
            spots.sort { abs($0.minX - r.minX) < abs($1.minX - r.minX) }
            for s in spots {
                // Names in each other's way move apart in small steps.
                for k in 0...tries { let q = s.offsetBy(dx: 0, dy: CGFloat(k) * (r.midY >= point.y ? 7 : -7)); if isClear(q), !taken(q) { return q } }
            }
            // Only a panel sends a name to the other side. Where another name is in the way, it is left out as before.
            if isClear(r) { return nil }
        }
        return nil
    }
}

/// Frames of the panels over a 3D view.
struct PanelFrames: PreferenceKey {
    static let defaultValue: [CGRect] = []
    static func reduce(value: inout [CGRect], nextValue: () -> [CGRect]) { value += nextValue() }
}
private struct CoveredFrames: EnvironmentKey { static let defaultValue: [CGRect] = [] }
extension EnvironmentValues { var coveredFrames: [CGRect] { get { self[CoveredFrames.self] } set { self[CoveredFrames.self] = newValue } } }

private struct LabelSpace: ViewModifier {
    @State private var covered: [CGRect] = []
    func body(content: Content) -> some View {
        content.environment(\.coveredFrames, covered).coordinateSpace(.named("labels"))
            .onPreferenceChange(PanelFrames.self) { [$covered] v in if $covered.wrappedValue != v { $covered.wrappedValue = v } }
    }
}
extension View {
    /// Tells the names in the 3D view behind to keep clear of this panel.
    func coversLabels() -> some View { background { GeometryReader { g in Color.clear.preference(key: PanelFrames.self, value: [g.frame(in: .named("labels"))]) } }.flightLayout("panel") }
    /// A 3D view with its panels. The view must fill it.
    func labelSpace() -> some View { modifier(LabelSpace()) }
}
