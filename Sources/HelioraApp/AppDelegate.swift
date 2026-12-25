import AppKit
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
        let full = model.simulation.systems.rules.hasSystems
        for i in menu.items where i.action == #selector(launchDrone(_:)) || (i.action == #selector(newFlight(_:)) && i.tag > 0) { i.isHidden = !full }
    }
    @objc func launchDrone(_ sender: Any?) { model.launchDrone() }
    @objc func record(_ sender: NSMenuItem) { model.toggleRecording(); sender.title = model.isRecording ? "Stop and Save Recording" : "Record Flight" }
    @objc func refuel(_ sender: Any?) { model.refuel() }
    @objc func pause(_ sender: Any?) { model.perform(.pause) }
    @objc func nextTarget(_ sender: Any?) { model.perform(.nextTarget) }
    @objc func camera(_ sender: Any?) { model.perform(.cycleCamera) }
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
            item("Pause or Resume", #selector(AppDelegate.pause(_:)), "p", target: d), item("Next Target", #selector(AppDelegate.nextTarget(_:)), "t", target: d), item("Next Camera", #selector(AppDelegate.camera(_:)), "k", target: d)
        ])
        flight.delegate = d
        d.menuNeedsUpdate(flight)
        _ = menu("View", AppTab.allCases.enumerated().map { item($1.title, #selector(AppDelegate.openTab(_:)), "\($0 + 1)", target: d, tag: $0) }
            + [.separator(), item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control])])
        NSApp.windowsMenu = menu("Window", [item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"), item("Zoom", #selector(NSWindow.performZoom(_:))), item("Close", #selector(NSWindow.performClose(_:)), "w")])
        return bar
    }
}
