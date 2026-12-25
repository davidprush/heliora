import AppKit
import HelioraCore
import HelioraMetal
import HelioraUI

/// Opens the live window for a few seconds a page and reports what it drew. No sound, no saved files, CPU solver only.
enum SelfCheck {
    static func run() throws {
        HelioraMetalView.drawsWhenHidden = true
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        let model = AppModel(quiet: true), window = AppDelegate.makeWindow(model, size: CGSize(width: 1280, height: 800))
        if let problem = model.problem { throw RendererError.render(problem) }
        window.orderFrontRegardless()
        model.start()
        model.simulation.issue(.warp(100))
        for tab in AppTab.allCases {
            model.tab = tab
            let frames = model.framesDrawn, clock = model.simulation.time, began = Date()
            RunLoop.main.run(until: Date().addingTimeInterval(2.5))
            // A sleeping display sends no refresh signal, so frames are then asked for directly.
            if model.framesDrawn == frames, let view = find(window.contentView) { for _ in 0..<60 { autoreleasepool { view.draw() } } }
            let seconds = Date().timeIntervalSince(began), drawn = model.framesDrawn - frames
            print(String(format: "%@: %d frames, %.1f a second, simulated %.0f s", tab.title, drawn, Double(drawn) / seconds, model.simulation.time - clock))
            if [.flight, .orrery, .planner].contains(tab), drawn == 0 { throw RendererError.render("nothing was drawn on \(tab.title)") }
            guard model.simulation.time > clock else { throw RendererError.render("time stood still on \(tab.title)") }
        }
        model.shutDown()
        window.close()
        print("Self check passed")
    }

    private static func find(_ view: NSView?) -> HelioraMetalView? { (view as? HelioraMetalView).flatMap { $0.isInset ? nil : $0 } ?? view?.subviews.lazy.compactMap(find).first }
}
