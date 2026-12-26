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
        try scenes(model, window)
        model.shutDown()
        window.close()
        print("Self check passed")
    }

    /// The showcase and every preset, with a check that the crew's own flight comes back as it was left.
    private static func scenes(_ model: AppModel, _ window: NSWindow) throws {
        model.tab = .flight
        let before = model.simulation.saved
        func watch(_ name: String, _ seconds: Double) throws {
            let frames = model.framesDrawn, began = Date()
            RunLoop.main.run(until: Date().addingTimeInterval(seconds))
            if model.framesDrawn == frames, let view = find(window.contentView) { for _ in 0..<30 { autoreleasepool { view.draw() } } }
            let drawn = model.framesDrawn - frames
            print(String(format: "%@: %d frames, %.1f a second", name, drawn, Double(drawn) / Date().timeIntervalSince(began)))
            guard drawn > 0 else { throw RendererError.render("nothing was drawn in \(name)") }
        }
        model.science = .all
        model.startShowcase()
        try watch("Showcase", 2.5)
        guard model.isTouring, model.tourElapsed > 0 else { throw RendererError.render("the showcase did not move") }
        model.nextStop(); try watch("Showcase, next stop", 1.5)
        guard model.tourStop == 1 else { throw RendererError.render("the showcase did not go to the next stop") }
        model.toggleTourPause()
        let held = model.tourElapsed
        try watch("Showcase, paused", 0.5)
        guard model.tourElapsed == held else { throw RendererError.render("the showcase moved while paused") }
        for p in ExplorationPreset.allCases {
            model.explore(p)
            try watch(p.title, 1)
            guard model.deck == .preset(p), !model.stage.systems.rules.hasSystems else { throw RendererError.render("\(p.title) did not open") }
        }
        model.returnToFlight()
        guard model.deck == .flight, model.simulation.saved == before else { throw RendererError.render("the flight changed during the showcase") }
        model.science = .none
        print("Flight unchanged after the showcase and \(ExplorationPreset.allCases.count) presets")
    }

    private static func find(_ view: NSView?) -> HelioraMetalView? { (view as? HelioraMetalView).flatMap { $0.isInset ? nil : $0 } ?? view?.subviews.lazy.compactMap(find).first }
}
