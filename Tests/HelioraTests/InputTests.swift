import simd
import XCTest
@testable import HelioraInput
@testable import HelioraCore

final class InputTests: XCTestCase {
    private let map = KeyMap()
    private func code(_ c: HeldControl) -> UInt16 { map.held.first { $0.value == c }!.key }

    func testDeadzone() {
        XCTAssertEqual(InputMapper.shape(0.1, deadzone: 0.12), 0); XCTAssertEqual(InputMapper.shape(1, deadzone: 0.12), 1, accuracy: 1e-9); XCTAssertEqual(InputMapper.shape(-1, deadzone: 0.3), -1, accuracy: 1e-9)
        XCTAssertGreaterThan(InputMapper.shape(0.2, deadzone: 0.12), 0); XCTAssertLessThan(InputMapper.shape(0.2, deadzone: 0.12), 0.2)
        for x in [-0.8, -0.3, 0.5] { XCTAssertEqual(InputMapper.shape(x, deadzone: 0.1), -InputMapper.shape(-x, deadzone: 0.1), accuracy: 1e-12) }
    }
    func testKeysAreUniqueAndComplete() {
        XCTAssertEqual(Set(map.held.values), Set(HeldControl.allCases).subtracting([.throttleUp, .throttleDown])); XCTAssertTrue(Set(map.held.keys).isDisjoint(with: map.pressed.keys))
        // W A S D Q E, Space, Tab
        for k: UInt16 in [13, 0, 1, 2, 12, 14] { XCTAssertNotNil(map.held[k]) }
        XCTAssertEqual(map.pressed[49], .toggleSAS); XCTAssertEqual(map.pressed[48], .nextTarget)
    }
    func testKeyboardTurnsAndThrottles() {
        let s = ControlSettings()
        for k: UInt16 in [13, 0, 1, 2, 12, 14] { XCTAssertGreaterThan(InputMapper.keyboard([k], shift: false, control: false, map: map, settings: s).flight.rotation.length, 0) }
        XCTAssertEqual(InputMapper.keyboard([13, 1], shift: false, control: false, map: map, settings: s).flight.rotation.length, 0, accuracy: 1e-12)
        XCTAssertGreaterThan(InputMapper.keyboard([], shift: true, control: false, map: map, settings: s).throttleRate, 0)
        XCTAssertLessThan(InputMapper.keyboard([], shift: false, control: true, map: map, settings: s).throttleRate, 0)
    }
    func testControllerMapping() {
        var s = ControlSettings()
        let up = InputMapper.controller(StickState(leftY: 1), settings: s)
        XCTAssertGreaterThan(up.flight.rotation.length, 0); XCTAssertEqual(up.flight.translation.length, 0)
        s.invertPitch = true
        XCTAssertLessThan((InputMapper.controller(StickState(leftY: 1), settings: s).flight.rotation + up.flight.rotation).length, 1e-9)
        XCTAssertGreaterThan(InputMapper.controller(StickState(rightTrigger: 1), settings: s).throttleRate, 0); XCTAssertLessThan(InputMapper.controller(StickState(leftTrigger: 1), settings: s).throttleRate, 0)
        XCTAssertGreaterThan(InputMapper.controller(StickState(rightX: 1, translate: true), settings: s).flight.translation.length, 0)
        XCTAssertEqual(InputMapper.controller(StickState(leftX: 0.05, rightY: 0.05), settings: s).flight, FlightInput())
    }
    func testMergeStaysInRange() {
        let a = ControlFrame(flight: FlightInput(rotation: [1, 0, 0]), throttleRate: 1), m = InputMapper.merge(a, a)
        XCTAssertLessThanOrEqual(m.flight.rotation.x, 1)
    }
    func testHubStartsIdle() { let h = InputHub(); XCTAssertEqual(h.frame().flight, FlightInput()); h.release() }
}
