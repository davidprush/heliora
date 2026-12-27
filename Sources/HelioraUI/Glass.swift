import AppKit
import CoreImage
import HelioraMetal
import SwiftUI

/// Native frosted glass for the panels over a 3D view.
///
/// The window itself uses the same material behind the window. A panel over the 3D view blurs what lies under it inside the window, because the view below is opaque and blurring the desktop there would cut a hole into space.
struct GlassPane: NSViewRepresentable {
    var radius: CGFloat
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = GlassPane.pane()
        v.maskImage = GlassPane.mask(radius)
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) { if v.maskImage?.capInsets.top != radius { v.maskImage = GlassPane.mask(radius) } }

    static func pane() -> NSVisualEffectView {
        let v = GlassLayerView()
        v.material = .hudWindow; v.blendingMode = .withinWindow; v.state = .active
        return v
    }
    /// A round-cornered shape that stretches to any size. The material is cut to it, so its corners stay clean.
    static func mask(_ r: CGFloat) -> NSImage {
        let side = r * 2 + 1, i = NSImage(size: NSSize(width: side, height: side), flipped: false) { NSColor.black.setFill(); NSBezierPath(roundedRect: $0, xRadius: r, yRadius: r).fill(); return true }
        i.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r); i.resizingMode = .stretch
        return i
    }
    /// The glass never takes a press from the buttons on it or the view under it.
    private final class GlassLayerView: NSVisualEffectView { override func hitTest(_ point: NSPoint) -> NSView? { nil } }
}

/// Still pictures cannot photograph the system's live blur. For them the 3D view is blurred once and shown under each panel.
final class StillGlass: ObservableObject {
    nonisolated(unsafe) static let shared = StillGlass()     // only the main thread draws stills
    @Published var isOn = false
    @Published private(set) var image: CGImage?
    @Published private(set) var frame = CGRect.zero

    func show(_ picture: CGImage, at frame: CGRect) {
        guard frame != self.frame || image == nil || key != ObjectIdentifier(picture) else { return }
        key = ObjectIdentifier(picture); image = StillGlass.blur(picture); self.frame = frame
    }
    private var key: ObjectIdentifier?
    private static let context = CIContext()
    /// A quarter of the size is plenty for a blur.
    static func blur(_ picture: CGImage) -> CGImage? {
        let small = CIImage(cgImage: picture).transformed(by: CGAffineTransform(scaleX: 0.25, y: 0.25))
        let soft = small.clampedToExtent().applyingGaussianBlur(sigma: 11).applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.35]).cropped(to: small.extent)
        return context.createCGImage(soft, from: small.extent)
    }
}

/// How strong the tint over the blur is. It keeps small text readable over the Sun in the dark look, and over black space in the light one.
enum GlassTint {
    static func fill(_ s: ColorScheme) -> Color { s == .dark ? Color(red: 0.020, green: 0.036, blue: 0.072).opacity(0.60) : Color(red: 0.955, green: 0.968, blue: 0.988).opacity(0.66) }
    static func edge(_ s: ColorScheme) -> LinearGradient {
        LinearGradient(colors: s == .dark ? [Color(red: 0.70, green: 0.84, blue: 1.0).opacity(0.42), Color(red: 0.45, green: 0.62, blue: 0.90).opacity(0.16)] : [.white.opacity(0.95), Color(red: 0.35, green: 0.45, blue: 0.62).opacity(0.30)], startPoint: .top, endPoint: .bottom)
    }
    /// What the system material adds to a blurred picture, for stills.
    static func material(_ s: ColorScheme) -> Color { s == .dark ? Color(white: 0.10).opacity(0.42) : Color(white: 0.95).opacity(0.58) }
}

/// The blur, the tint and a bright upper edge.
struct GlassFill: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var still = StillGlass.shared
    var radius: CGFloat = 12
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            if still.isOn {
                GeometryReader { g in
                    let f = g.frame(in: .global)
                    if let i = still.image, still.frame.width > 1 {
                        Image(decorative: i, scale: 1).resizable().interpolation(.high).frame(width: still.frame.width, height: still.frame.height).offset(x: still.frame.minX - f.minX, y: still.frame.minY - f.minY)
                    }
                    GlassTint.material(scheme)
                }.clipShape(shape)
            } else { GlassPane(radius: radius) }
            shape.fill(GlassTint.fill(scheme))
            shape.strokeBorder(GlassTint.edge(scheme), lineWidth: 1)
        }.allowsHitTesting(false)
    }
}

extension View {
    /// Frosted glass behind small things over a 3D view, such as buttons and the clock.
    func glass(_ radius: CGFloat = 11) -> some View { background(GlassFill(radius: radius)) }
}
