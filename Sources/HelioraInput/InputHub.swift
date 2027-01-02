import AppKit
import Foundation
import GameController
import HelioraCore

/// Collects keyboard and game-controller state for the flight loop.
public final class InputHub {
    public var settings = ControlSettings()
    public var map = KeyMap()
    /// Called once for each press, with the device it came from.
    public var onAction: ((ControlAction, CommandSource) -> Void)?
    /// The device behind the latest stick or key movement.
    public private(set) var source = CommandSource.keyboard
    /// Asked before a key is taken, so text fields and other pages keep their typing.
    public var acceptsKeys: () -> Bool = { true }
    /// True while a tour or a preset is on.
    public var isInScene: () -> Bool = { false }
    public var onControllerChange: ((String?) -> Void)?
    /// Gets a key press before flight controls, including while a text field has focus.
    public var interceptKeyDown: ((NSEvent) -> Bool)?

    private var keys: Set<UInt16> = [], shift = false, control = false
    private var monitor: Any?, observers: [NSObjectProtocol] = []
    public private(set) var controllerName: String?

    public init() {}
    deinit { stop() }

    public func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak self] event in
            guard let self else { return event }
            return self.handle(event) ? nil : event
        }
        let center = NotificationCenter.default
        for name in [Notification.Name.GCControllerDidConnect, .GCControllerDidDisconnect] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.refreshController() })
        }
        observers.append(center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.release() })
        GCController.startWirelessControllerDiscovery {}
        refreshController()
    }

    public func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        release()
    }

    /// Lets go of every key, for example when the app loses focus.
    public func release() { keys.removeAll(); shift = false; control = false }

    func handle(_ event: NSEvent) -> Bool {
        if event.type == .flagsChanged {
            shift = event.modifierFlags.contains(.shift); control = event.modifierFlags.contains(.control)
            return false
        }
        let code = event.keyCode
        if event.type == .keyUp { return keys.remove(code) != nil }
        if event.type == .keyDown, interceptKeyDown?(event) == true { return true }
        guard settings.keyboardEnabled, acceptsKeys(), !event.modifierFlags.contains(.command), !event.modifierFlags.contains(.option) else { return false }
        if map.held[code] != nil { keys.insert(code); return true }
        guard let action = map.pressed[code], !action.isForScenes || isInScene() else { return false }
        if !event.isARepeat { onAction?(action == .nextTarget && event.modifierFlags.contains(.shift) ? .previousTarget : action, .keyboard) }
        return true
    }

    private func refreshController() {
        let pad = GCController.controllers().first { $0.extendedGamepad != nil }
        controllerName = pad.map { $0.vendorName ?? "Game controller" }
        onControllerChange?(controllerName)
        guard let g = pad?.extendedGamepad else { return }
        // Holding the left stick button gives the D-pad and the right stick button a second meaning.
        func bind(_ button: GCControllerButtonInput?, _ action: ControlAction, held: ControlAction? = nil) {
            button?.pressedChangedHandler = { [weak self, weak g] _, _, down in
                guard down, let self, self.settings.controllerEnabled else { return }
                self.onAction?(g?.leftThumbstickButton?.isPressed == true ? held ?? action : action, .controller)
            }
        }
        bind(g.leftShoulder, .warpDown); bind(g.rightShoulder, .warpUp)
        bind(g.dpad.right, .nextTarget, held: .nextContact); bind(g.dpad.left, .previousTarget, held: .toggleRadar); bind(g.dpad.up, .prograde, held: .toggleRadiators); bind(g.dpad.down, .retrograde, held: .fire)
        bind(g.buttonA, .toggleSAS, held: .outside); bind(g.buttonB, .cutThrottle, held: .pageStarboard); bind(g.buttonX, .executeNode, held: .pagePort); bind(g.buttonY, .cycleCamera, held: .pageMiddle)
        bind(g.buttonMenu, .pause); bind(g.rightThumbstickButton, .faceTarget, held: .faceContact); bind(g.buttonOptions, .takeAdvice)
    }

    public func frame() -> ControlFrame {
        let k = InputMapper.keyboard(keys, shift: shift, control: control, map: map, settings: settings)
        guard let g = GCController.controllers().first(where: { $0.extendedGamepad != nil })?.extendedGamepad else { source = .keyboard; return k }
        let s = StickState(leftX: Double(g.leftThumbstick.xAxis.value), leftY: Double(g.leftThumbstick.yAxis.value), rightX: Double(g.rightThumbstick.xAxis.value), rightY: Double(g.rightThumbstick.yAxis.value),
                           leftTrigger: Double(g.leftTrigger.value), rightTrigger: Double(g.rightTrigger.value), translate: g.leftThumbstickButton?.isPressed ?? false)
        let c = InputMapper.controller(s, settings: settings)
        if !c.flight.isIdle || c.throttleRate != 0 { source = .controller } else if !k.flight.isIdle || k.throttleRate != 0 { source = .keyboard }
        return InputMapper.merge(k, c)
    }
}
