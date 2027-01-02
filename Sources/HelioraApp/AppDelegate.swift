import AppKit
import HelioraCore
import HelioraUI
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private let model = AppModel()
    private var window: NSWindow!

    func applicationDidFinishLaunching(_ notification: Notification) {
        window = AppDelegate.makeWindow(model, size: CGSize(width: 1440, height: 900))
        window.delegate = self
        window.center()
        window.setFrameAutosaveName("Heliora")
        NSApp.mainMenu = MainMenu.make(self)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        model.start()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { model.shutDown() }

    static func makeWindow(_ model: AppModel, size: CGSize) -> NSWindow {
        let w = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        w.title = "Heliora"
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.isReleasedWhenClosed = false
        w.isOpaque = false
        w.backgroundColor = .clear
        w.collectionBehavior = [.fullScreenPrimary]
        w.contentMinSize = CGSize(width: 1180, height: 780)
        let host = NSHostingView(rootView: RootView(model: model))
        host.sizingOptions = []
        w.contentView = host
        w.setContentSize(size)
        return w
    }

    @objc func openTab(_ sender: NSMenuItem) { model.tab = AppTab.allCases[sender.tag]; window.makeKeyAndOrderFront(nil) }
    @objc func newFlight(_ sender: Any?) { model.newFlight(.allCases[(sender as? NSMenuItem)?.tag ?? 0]); model.tab = .flight }
    /// Items for full systems only show while those systems are on.
    func menuNeedsUpdate(_ menu: NSMenu) {
        // Explore menu: ticks beside the overlays in use, and the exit only while there is something to leave.
        for i in menu.items {
            if i.action == #selector(overlay(_:)) { i.state = AppDelegate.isOn(i.tag, model.science) ? .on : .off }
            if i.action == #selector(skyOverlay(_:)) { i.state = [model.sky.constellations, model.sky.equatorial, model.sky.ecliptic, model.sky.names][i.tag] ? .on : .off }
            if i.action == #selector(showcase(_:)) { i.title = model.isTouring ? "Stop Showcase" : "Start Showcase" }
            if i.action == #selector(freeFlight(_:)) { i.isHidden = model.deck == .flight }
        }
        let full = model.simulation.systems.rules.hasSystems
        for i in menu.items where i.action == #selector(launchDrone(_:)) || (i.action == #selector(newFlight(_:)) && i.tag > 0) { i.isHidden = !full }
    }
    @objc func showcase(_ sender: Any?) { model.toggleShowcase() }
    @objc func preset(_ sender: NSMenuItem) { model.explore(ExplorationPreset.allCases[sender.tag]) }
    @objc func freeFlight(_ sender: Any?) { model.returnToFlight() }
    @objc func overlay(_ sender: NSMenuItem) {
        switch sender.tag { case 0: model.science.orbit.toggle(); case 1: model.science.shadow.toggle(); case 2: model.science.points.toggle(); case 3: model.science.scale.toggle(); case 4: model.science = .all; default: model.science = .none }
    }
    @objc func skyOverlay(_ sender: NSMenuItem) {
        switch sender.tag { case 0: model.sky.constellations.toggle(); case 1: model.sky.equatorial.toggle(); case 2: model.sky.ecliptic.toggle(); default: model.sky.names.toggle() }
    }
    private static func isOn(_ tag: Int, _ s: ScienceOverlays) -> Bool { switch tag { case 0: s.orbit; case 1: s.shadow; case 2: s.points; case 3: s.scale; case 4: s == .all; default: s.isEmpty } }
    @objc func launchDrone(_ sender: Any?) { model.launchDrone() }
    @objc func record(_ sender: NSMenuItem) { model.toggleRecording(); sender.title = model.isRecording ? "Stop and Save Recording" : "Record Flight" }
    @objc func refuel(_ sender: Any?) { model.refuel() }
    @objc func pause(_ sender: Any?) { model.perform(.pause) }
    @objc func nextTarget(_ sender: Any?) { model.perform(.nextTarget) }
    @objc func mute(_ sender: Any?) { model.toggleSound() }
    @objc func machine(_ sender: Any?) { model.toggleMachine() }
    @objc func camera(_ sender: Any?) { model.perform(.cycleCamera) }
    @objc func openDeckFeature(_ sender: NSMenuItem) {
        guard DeckFeature.allCases.indices.contains(sender.tag) else { return }
        model.openDeckFeature(DeckFeature.allCases[sender.tag])
    }
}

enum MainMenu {
    static func make(_ d: AppDelegate) -> NSMenu {
        let bar = NSMenu()
        func menu(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
            let holder = NSMenuItem(), m = NSMenu(title: title)
            items.forEach(m.addItem)
            holder.submenu = m
            bar.addItem(holder)
            return m
        }
        func item(_ title: String, _ action: Selector, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command, target: AnyObject? = nil, tag: Int = 0) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
            i.keyEquivalentModifierMask = modifiers; i.target = target; i.tag = tag
            return i
        }
        let settings = AppTab.allCases.firstIndex(of: .settings)!
        _ = menu("Heliora", [
            item("About Heliora", #selector(NSApplication.orderFrontStandardAboutPanel(_:))), .separator(),
            item("Settings…", #selector(AppDelegate.openTab(_:)), ",", target: d, tag: settings), .separator(),
            item("Hide Heliora", #selector(NSApplication.hide(_:)), "h"), item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]), item("Show All", #selector(NSApplication.unhideAllApplications(_:))), .separator(),
            item("Quit Heliora", #selector(NSApplication.terminate(_:)), "q")
        ])
        let flight = menu("Flight", [
            item("New Flight", #selector(AppDelegate.newFlight(_:)), "n", target: d, tag: 0), item("New Flight, Full Systems", #selector(AppDelegate.newFlight(_:)), "n", [.command, .shift], target: d, tag: 1), item("New Hardcore Sim Flight", #selector(AppDelegate.newFlight(_:)), "n", [.command, .option], target: d, tag: 2), .separator(),
            item("Launch Target Drone", #selector(AppDelegate.launchDrone(_:)), "d", target: d), item("Record Flight", #selector(AppDelegate.record(_:)), target: d), .separator(),
            item("Refuel", #selector(AppDelegate.refuel(_:)), "r", target: d), .separator(),
            item("Pause or Resume", #selector(AppDelegate.pause(_:)), "p", target: d), item("Next Target", #selector(AppDelegate.nextTarget(_:)), "t", target: d), item("Next Camera", #selector(AppDelegate.camera(_:)), "k", target: d), .separator(), item(DeckFeature.crossNetworkLobby.menuTitle, #selector(AppDelegate.openDeckFeature(_:)), DeckFeature.crossNetworkLobby.shortcutKey, [.command, .option], target: d, tag: 2)
        ])
        flight.delegate = d
        d.menuNeedsUpdate(flight)
        let explore = menu("Explore", [item(DeckFeature.expeditions.menuTitle, #selector(AppDelegate.openDeckFeature(_:)), DeckFeature.expeditions.shortcutKey, [.command, .option], target: d, tag: 0), item("Start Showcase", #selector(AppDelegate.showcase(_:)), "s", [.command, .shift], target: d), item("Return to Free Flight", #selector(AppDelegate.freeFlight(_:)), target: d), .separator()]
            + ExplorationPreset.allCases.enumerated().map { item($1.title, #selector(AppDelegate.preset(_:)), $0 < 10 ? "\(($0 + 1) % 10)" : "", [.command, .option], target: d, tag: $0) } + [.separator()]
            + ["Orbital Elements", "Eclipses and Shadows", "Lagrange Points", "Distance and Scale", "All Science", "Minimal"].enumerated().map { item($1, #selector(AppDelegate.overlay(_:)), target: d, tag: $0) } + [.separator()]
            + ["Constellations", "Equatorial Grid", "Ecliptic Grid", "Star and Deep-Sky Names"].enumerated().map { item($1, #selector(AppDelegate.skyOverlay(_:)), target: d, tag: $0) })
        explore.delegate = d
        _ = menu("View", AppTab.allCases.enumerated().map { item($1.title, #selector(AppDelegate.openTab(_:)), "\($0 + 1)", target: d, tag: $0) }
            + [.separator(), item("Metal and MLX Readings", #selector(AppDelegate.machine(_:)), "g", [.command, .shift], target: d), item("Sound On or Off", #selector(AppDelegate.mute(_:)), "m", [.command, .shift], target: d), item(DeckFeature.photoMode.menuTitle, #selector(AppDelegate.openDeckFeature(_:)), DeckFeature.photoMode.shortcutKey, [.command, .option], target: d, tag: 1), .separator(), item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control])])
        NSApp.windowsMenu = menu("Window", [item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"), item("Zoom", #selector(NSWindow.performZoom(_:))), item("Close", #selector(NSWindow.performClose(_:)), "w")])
        return bar
    }
}
