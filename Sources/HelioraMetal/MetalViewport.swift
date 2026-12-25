import AppKit
import MetalKit
import SwiftUI

/// Hosts the live renderer. The owner supplies a scene for every frame.
public final class HelioraMetalView: MTKView, MTKViewDelegate {
    public var makeScene: ((SIMD2<Float>, Double) -> RenderScene?)?
    public var renderScale = 1.0
    /// A small view that sits on top of the main one.
    public var isInset = false
    /// Draws even when the window is covered. Only the self check needs this.
    public static var drawsWhenHidden = false
    public var onDrag: ((Double, Double) -> Void)?
    public var onZoom: ((Double) -> Void)?
    /// Click position in 0...1 from the top left.
    public var onClick: ((SIMD2<Double>) -> Void)?
    private let renderer: Renderer
    private var last = CACurrentMediaTime()
    private var dragged = false

    public init(renderer: Renderer) {
        self.renderer = renderer
        super.init(frame: .zero, device: renderer.device)
        colorPixelFormat = .bgra8Unorm
        colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        delegate = self
        preferredFramesPerSecond = 60
    }
    @available(*, unavailable) required init(coder: NSCoder) { fatalError("not used") }

    public override var acceptsFirstResponder: Bool { true }
    public override func mouseDown(with event: NSEvent) { dragged = false; window?.makeFirstResponder(self) }
    public override func mouseDragged(with event: NSEvent) {
        if abs(event.deltaX) + abs(event.deltaY) > 0 { dragged = true }
        onDrag?(event.deltaX, event.deltaY)
    }
    public override func mouseUp(with event: NSEvent) {
        guard !dragged, bounds.width > 0, bounds.height > 0 else { return }
        let p = convert(event.locationInWindow, from: nil)
        onClick?(SIMD2(p.x / bounds.width, 1 - p.y / bounds.height))
    }
    public override func rightMouseDragged(with event: NSEvent) { onDrag?(event.deltaX, event.deltaY) }
    public override func scrollWheel(with event: NSEvent) { onZoom?(exp(-event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 0.004 : 0.08))) }
    public override func magnify(with event: NSEvent) { onZoom?(1 / (1 + event.magnification)) }

    public func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
    public func draw(in view: MTKView) {
        let now = CACurrentMediaTime(), dt = now - last
        last = now
        guard HelioraMetalView.drawsWhenHidden || window?.occlusionState.contains(.visible) == true, drawableSize.width > 16, drawableSize.height > 16,
              let scene = makeScene?(SIMD2(Float(drawableSize.width), Float(drawableSize.height)), dt),
              let drawable = currentDrawable, let commands = renderer.queue.makeCommandBuffer() else { return }
        do { try renderer.encode(scene, into: drawable.texture, commands: commands, scale: renderScale) } catch { commands.commit(); return }
        commands.present(drawable)
        commands.commit()
    }
}

public struct MetalViewport: NSViewRepresentable {
    private let renderer: Renderer
    private let configure: (HelioraMetalView) -> Void
    public init(renderer: Renderer, configure: @escaping (HelioraMetalView) -> Void) { self.renderer = renderer; self.configure = configure }
    public func makeNSView(context: Context) -> HelioraMetalView { let v = HelioraMetalView(renderer: renderer); configure(v); return v }
    public func updateNSView(_ view: HelioraMetalView, context: Context) { configure(view) }
}
