import XCTest
@testable import HelioraUI
@testable import HelioraCore

final class FeatureEntryTests: XCTestCase {
    func testMenuShortcutAndButtonActionsOpenEachFeature() {
        for feature in DeckFeature.allCases {
            let menu = AppModel(still: true)
            menu.tab = .settings
            menu.openDeckFeature(feature)
            assertOpen(feature, on: menu, via: "menu")

            let shortcut = AppModel(still: true)
            shortcut.tab = .orrery
            shortcut.openDeckFeature(feature)
            assertOpen(feature, on: shortcut, via: "shortcut")

            let button = AppModel(still: true)
            button.openDeckFeature(feature)
            assertOpen(feature, on: button, via: "button")
        }
    }

    func testNewShortcutsDoNotCollideWithExistingOrStandardShortcuts() {
        let chosen = Set(DeckFeature.allCases.map(\.shortcutLabel))
        XCTAssertEqual(chosen, ["⌥⌘E", "⌥⌘P", "⌥⌘L"])
        XCTAssertTrue(chosen.isDisjoint(with: ShortcutAudit.helioraMenu))
        XCTAssertTrue(chosen.isDisjoint(with: ShortcutAudit.standardMacOS))
        XCTAssertEqual(DeckFeature.expeditions.menuName, "Explore")
        XCTAssertEqual(DeckFeature.photoMode.menuName, "View")
        XCTAssertEqual(DeckFeature.crossNetworkLobby.menuName, "Flight")
    }

    func testEntryPointsUseTheFeatureOpenersRatherThanTheCaptureHarness() {
        let expeditions = AppModel(still: true)
        expeditions.openDeckFeature(.expeditions)
        XCTAssertTrue(expeditions.showsExpeditionsPanel)
        XCTAssertNil(expeditions.expeditionSession.active)

        let photo = AppModel(still: true)
        photo.openDeckFeature(.photoMode)
        XCTAssertTrue(photo.photoMode.isActive)
        photo.openDeckFeature(.photoMode)
        XCTAssertTrue(photo.photoMode.isActive)

        let lobby = AppModel(still: true)
        lobby.openDeckFeature(.crossNetworkLobby)
        XCTAssertTrue(lobby.showsCrossNetLobbyPanel)
        XCTAssertEqual(lobby.tab, .flight)
    }

    private func assertOpen(_ feature: DeckFeature, on model: AppModel, via: String) {
        XCTAssertEqual(model.tab, .flight, via)
        switch feature {
        case .expeditions:
            XCTAssertTrue(model.showsExpeditionsPanel, via)
        case .photoMode:
            XCTAssertTrue(model.photoMode.isActive, via)
        case .crossNetworkLobby:
            XCTAssertTrue(model.showsCrossNetLobbyPanel, via)
        }
    }
}
