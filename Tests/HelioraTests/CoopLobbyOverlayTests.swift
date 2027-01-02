import AppKit
@testable import HelioraInput
import SwiftUI
import XCTest
@testable import HelioraUI
@testable import HelioraCore

@MainActor
final class CoopLobbyOverlayTests: XCTestCase {
    private struct Hosted {
        let window: NSWindow
        let recorder: FlightLayoutRecorder
    }

    private func host(_ model: AppModel, width: CGFloat = 1180, height: CGFloat = 780, dark: Bool = true) -> Hosted {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        model.settings.appearance = dark ? .dark : .light
        let recorder = FlightLayoutRecorder()
        let size = CGSize(width: width, height: height)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let view = NSHostingView(rootView: RootView(model: model).environment(\.flightLayoutRecorder, recorder).environment(\.colorScheme, dark ? .dark : .light))
        view.sizingOptions = []
        window.contentView = view
        window.setContentSize(size)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.setFrameOrigin(CGPoint(x: -8000, y: 0))
        window.orderFront(nil)
        settle(window)
        return Hosted(window: window, recorder: recorder)
    }

    private func settle(_ window: NSWindow) {
        for _ in 0..<5 { RunLoop.main.run(until: Date().addingTimeInterval(0.04)) }
        window.layoutIfNeeded()
        window.contentView?.layoutSubtreeIfNeeded()
    }

    private func escape() throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                      windowNumber: 0, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53))
    }

    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    private func assertInside(_ rect: CGRect, _ outer: CGRect, _ message: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertGreaterThan(rect.width, 0, message, file: file, line: line)
        XCTAssertGreaterThan(rect.height, 0, message, file: file, line: line)
        XCTAssertTrue(outer.insetBy(dx: -1, dy: -1).contains(rect), "\(message): \(rect) is outside \(outer)", file: file, line: line)
    }

    func testLobbyOpensAsCenteredOverlayFromMenuShortcutAndFlightDeckButtonAndClosesWithEscape() throws {
        let menu = try source("Sources/HelioraApp/AppDelegate.swift")
        let deck = try source("Sources/HelioraUI/FlightDeckView.swift")
        let entries: [(String, AppTab, String, String)] = [
            ("menu", .settings, menu, "item(DeckFeature.crossNetworkLobby.menuTitle, #selector(AppDelegate.openDeckFeature(_:))"),
            ("shortcut", .orrery, menu, "DeckFeature.crossNetworkLobby.shortcutKey, [.command, .option]"),
            ("Flight Deck button", .flight, deck, "Button { model.openDeckFeature(feature) }")
        ]
        XCTAssertTrue(menu.contains("model.openDeckFeature(DeckFeature.allCases[sender.tag])"))
        XCTAssertEqual(DeckFeature.crossNetworkLobby.shortcutLabel, "⌥⌘L")
        XCTAssertEqual(deck.components(separatedBy: "CrossNetworkCoopLobbyPanel(model: model)").count - 1, 1)
        let overlay = try XCTUnwrap(deck.range(of: ".overlay {\n            if model.showsCrossNetLobbyPanel {\n                CrossNetworkCoopLobbyPanel(model: model)"))
        let hud = try XCTUnwrap(deck.range(of: "struct FlightHUD: View"))
        XCTAssertLessThan(overlay.lowerBound, hud.lowerBound)

        for (name, tab, text, wiring) in entries {
            XCTAssertTrue(text.contains(wiring), name)
            let model = AppModel(still: true)
            model.tab = tab
            let h = host(model, width: 1280, height: 800)
            defer { h.window.close() }
            XCTAssertNil(h.recorder.frames["lobby"], name)

            model.openDeckFeature(.crossNetworkLobby)
            settle(h.window)
            XCTAssertEqual(model.tab, .flight, name)
            XCTAssertTrue(model.showsCrossNetLobbyPanel, name)
            let lobbyFrames = try XCTUnwrap(h.recorder.frames["lobby"], name)
            XCTAssertEqual(lobbyFrames.count, 1, name)
            let lobby = try XCTUnwrap(lobbyFrames.first, name)
            let bounds = try XCTUnwrap(h.recorder.frames["deck"]?.first, name)
            XCTAssertEqual(lobby.width, 784, accuracy: 1, name)
            XCTAssertEqual(lobby.midX, bounds.midX, accuracy: 1, name)
            XCTAssertEqual(lobby.midY, bounds.midY, accuracy: 1, name)

            let session = model.simulation.coopDeck.sessionID
            model.input.acceptsKeys = { false } // As when the address field is being edited.
            XCTAssertTrue(model.input.handle(try escape()), name)
            settle(h.window)
            XCTAssertFalse(model.showsCrossNetLobbyPanel, name)
            XCTAssertNil(h.recorder.frames["lobby"], name)
            XCTAssertEqual(model.tab, .flight, name)
            XCTAssertEqual(model.deck, .flight, name)
            XCTAssertEqual(model.simulation.coopDeck.sessionID, session, name)

            model.openDeckFeature(.crossNetworkLobby)
            settle(h.window)
            XCTAssertNotNil(h.recorder.frames["lobby"], name)
            model.closeCrossNetworkLobby()
            settle(h.window)
            XCTAssertFalse(model.showsCrossNetLobbyPanel, name)
            XCTAssertNil(h.recorder.frames["lobby"], name)
        }
    }

    func testEscapeLeavesNormalFlightControlsAloneWhenLobbyIsClosed() throws {
        let model = AppModel(still: true)
        model.input.acceptsKeys = { true }
        model.input.isInScene = { true }
        var actions: [String] = []
        model.input.onAction = { action, _ in actions.append(action.rawValue) }
        XCTAssertTrue(model.input.handle(try escape()))
        XCTAssertEqual(actions, ["leaveScene"])
        model.openDeckFeature(.crossNetworkLobby)
        XCTAssertTrue(model.input.handle(try escape()))
        XCTAssertEqual(actions, ["leaveScene"])
        XCTAssertFalse(model.showsCrossNetLobbyPanel)
        model.openDeckFeature(.crossNetworkLobby)
        let modified = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command], timestamp: 0, windowNumber: 0, context: nil,
                                                    characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53))
        XCTAssertFalse(model.closeCrossNetworkLobby(for: modified))
        XCTAssertTrue(model.showsCrossNetLobbyPanel)
        model.tab = .settings
        XCTAssertFalse(model.closeCrossNetworkLobby(for: try escape()))
        XCTAssertTrue(model.showsCrossNetLobbyPanel)
    }

    func testFlightDeckPanelsFitAllWindowSizesInLightAndDarkWithLobbyOpenAndClosed() throws {
        for (width, height) in [(1180.0, 780.0), (1280.0, 800.0), (1440.0, 900.0)] {
            for dark in [true, false] {
                let label = "\(Int(width))x\(Int(height)) \(dark ? "dark" : "light")"
                let model = AppModel(still: true)
                model.tab = .flight
                model.stage115LobbyPreview()
                model.showsCrossNetLobbyPanel = false
                let h = host(model, width: width, height: height, dark: dark)
                defer { h.window.close() }
                var closedColumns: [String: [CGRect]] = [:]

                for open in [false, true] {
                    model.showsCrossNetLobbyPanel = open
                    settle(h.window)
                    let context = label + (open ? " open" : " closed")
                    let f = h.recorder.frames
                    let deck = try XCTUnwrap(f["deck"]?.first, context)
                    let left = try XCTUnwrap(f["left"]?.first, context)
                    let center = try XCTUnwrap(f["center"]?.first, context)
                    let right = try XCTUnwrap(f["right"]?.first, context)
                    let cameras = try XCTUnwrap(f["cameras"]?.first, context)
                    let windowBounds = CGRect(origin: .zero, size: h.window.contentView!.bounds.size)
                    assertInside(deck, windowBounds, context + " deck")
                    for (name, rect) in [("left", left), ("center", center), ("right", right)] {
                        assertInside(rect, deck, context + " " + name)
                    }
                    XCTAssertEqual(left.width, 240, accuracy: 1, context)
                    XCTAssertEqual(right.width, 274, accuracy: 1, context)
                    XCTAssertLessThanOrEqual(left.maxX, center.minX + 1, context)
                    XCTAssertLessThanOrEqual(center.maxX, right.minX + 1, context)
                    assertInside(cameras, center, context + " cameras")
                    let panels = f["panel"] ?? []
                    XCTAssertGreaterThanOrEqual(panels.count, 5, context)
                    for panel in panels { assertInside(panel, deck, context + " panel") }

                    if open {
                        XCTAssertEqual(f["lobby"]?.count, 1, context)
                        let lobby = try XCTUnwrap(f["lobby"]?.first, context)
                        assertInside(lobby, deck, context + " lobby")
                        XCTAssertEqual(lobby.width, 784, accuracy: 1, context)
                        XCTAssertEqual(lobby.midX, deck.midX, accuracy: 1, context)
                        XCTAssertEqual(lobby.midY, deck.midY, accuracy: 1, context)
                        for (name, rect) in [("left", left), ("center", center), ("right", right)] {
                            XCTAssertEqual(rect, closedColumns[name]?.first ?? .null, context + " moved " + name)
                        }
                    } else {
                        XCTAssertNil(f["lobby"], context)
                        closedColumns = ["left": [left], "center": [center], "right": [right]]
                    }
                }
            }
        }
    }
}
