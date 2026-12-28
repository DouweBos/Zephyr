// Domain/HardwareShifters.swift
// Zephyr
//
// Shift, mark laps and skip intervals from hardware: game controllers and Bluetooth remotes through Apple's GameController
// framework, and a Zwift Click or Play through its own adapter. Buttons go through the rider's bindings (ZephyrKit's
// `ShifterBindings`) to a ride command; shifting only takes while virtual gears set the trainer in SIM.

import Foundation
import GameController
import Observation
import ZephyrKit

@MainActor
@Observable
final class HardwareShifters {
    /// Game controllers and remotes connected now, by name.
    private(set) var controllers: [String] = []
    private(set) var bindings: ShifterBindings
    let zwift: ZwiftControllerLink
    /// Where an action goes: the Mac's ride, or the iPhone's companion.
    @ObservationIgnored var perform: (ShifterAction) -> Void = { _ in }
    @ObservationIgnored private var presses: [ObjectIdentifier: ButtonPresses] = [:]
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private let defaults: UserDefaults?

    init(defaults: UserDefaults? = .standard, zwift: ZwiftControllerLink? = nil) {
        self.defaults = defaults
        let zwift = zwift ?? ZwiftControllerLink()
        self.zwift = zwift
        bindings = defaults?.data(forKey: ZephyrPreferences.Key.shifterBindings)
            .flatMap { try? JSONDecoder().decode(ShifterBindings.self, from: $0) } ?? .standard
        zwift.pressed = { [weak self] button in self?.press(button) }
    }

    /// Watches for controllers coming and going; each one's buttons are read as they change.
    func start() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshControllers() }
            },
            center.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshControllers() }
            }
        ]
        GCController.startWirelessControllerDiscovery()
        refreshControllers()
    }

    func bind(_ action: ShifterAction, to button: ControllerButton?) {
        bindings.bind(action, to: button)
        defaults?.set(try? JSONEncoder().encode(bindings), forKey: ZephyrPreferences.Key.shifterBindings)
    }

    func resetBindings() {
        bindings = .standard
        defaults?.removeObject(forKey: ZephyrPreferences.Key.shifterBindings)
    }

    /// A button went down on any shifter: its bound action, if it has one.
    func press(_ button: ControllerButton) {
        guard let action = bindings.action(for: button) else { return }
        perform(action)
    }

    private func refreshControllers() {
        let all = GCController.controllers()
        controllers = all.map { $0.vendorName ?? "Controller" }
        for controller in all { watch(controller) }
    }

    private func watch(_ controller: GCController) {
        let id = ObjectIdentifier(controller)
        if let pad = controller.extendedGamepad {
            pad.valueChangedHandler = { [weak self] pad, _ in
                let held = Self.held(pad)
                MainActor.assumeIsolated { self?.held(held, on: id) }
            }
        } else if let pad = controller.microGamepad {
            pad.valueChangedHandler = { [weak self] pad, _ in
                var held = Set<ControllerButton>()
                if pad.dpad.up.isPressed { held.insert(.dpadUp) }
                if pad.dpad.down.isPressed { held.insert(.dpadDown) }
                if pad.buttonA.isPressed { held.insert(.a) }
                if pad.buttonX.isPressed { held.insert(.x) }
                if pad.buttonMenu.isPressed { held.insert(.menu) }
                MainActor.assumeIsolated { self?.held(held, on: id) }
            }
        }
    }

    private func held(_ buttons: Set<ControllerButton>, on id: ObjectIdentifier) {
        var state = presses[id, default: ButtonPresses()]
        let down = state.update(held: buttons)
        presses[id] = state
        down.forEach(press)
    }

    nonisolated private static func held(_ pad: GCExtendedGamepad) -> Set<ControllerButton> {
        let buttons: [(GCControllerButtonInput, ControllerButton)] = [
            (pad.rightShoulder, .rightShoulder), (pad.leftShoulder, .leftShoulder), (pad.rightTrigger, .rightTrigger),
            (pad.leftTrigger, .leftTrigger), (pad.buttonA, .a), (pad.buttonB, .b), (pad.buttonX, .x), (pad.buttonY, .y),
            (pad.dpad.up, .dpadUp), (pad.dpad.down, .dpadDown), (pad.dpad.left, .dpadLeft), (pad.dpad.right, .dpadRight),
            (pad.buttonMenu, .menu)
        ]
        return Set(buttons.filter { $0.0.isPressed }.map(\.1))
    }
}
