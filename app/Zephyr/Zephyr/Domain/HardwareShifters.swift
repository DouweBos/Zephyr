// Domain/HardwareShifters.swift
// Zephyr
//
// Shift, mark laps and skip intervals from hardware: game controllers and Bluetooth remotes through Apple's GameController
// framework, remotes that type keys (GCKeyboard, and on the Mac the media keys a volume button sends), and a Zwift Click
// or Play through its own adapter. Buttons and keys go through the rider's bindings (ZephyrKit's `ShifterBindings`) to a
// ride command; shifting only takes while virtual gears set the trainer in SIM.

#if os(macOS)
import AppKit
#endif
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
    @ObservationIgnored private var mediaKeys: Any?
    /// Set key: the next key typed binds to this action instead of doing anything.
    private(set) var capturingKey: ShifterAction?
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
            },
            center.addObserver(forName: .GCKeyboardDidConnect, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.watchKeyboard() }
            }
        ]
        GCController.startWirelessControllerDiscovery()
        refreshControllers()
        watchKeyboard()
        watchMediaKeys()
    }

    /// Typed keys from every keyboard, a remote's included (GCKeyboard coalesces them); unbound keys do nothing.
    private func watchKeyboard() {
        GCKeyboard.coalesced?.keyboardInput?.keyChangedHandler = { [weak self] _, _, code, pressed in
            guard pressed else { return }
            MainActor.assumeIsolated { self?.pressKey(.key(code.rawValue)) }
        }
    }

    /// A camera remote's volume-up arrives as a media key, which GCKeyboard doesn't report; the system still changes
    /// the volume.
    private func watchMediaKeys() {
        #if os(macOS)
        mediaKeys = NSEvent.addLocalMonitorForEvents(matching: .systemDefined) { [weak self] event in
            if let key = Self.mediaKey(subtype: Int(event.subtype.rawValue), data1: event.data1) {
                MainActor.assumeIsolated { self?.pressKey(key) }
            }
            return event
        }
        #endif
    }

    /// NX system-defined events (subtype 8): the key type in data1's high 16 bits, 0x0A in the next byte while down.
    nonisolated static func mediaKey(subtype: Int, data1: Int) -> ShifterKey? {
        guard subtype == 8, (data1 & 0xFF00) >> 8 == 0x0A else { return nil }
        switch (data1 & 0xFFFF_0000) >> 16 {
        case 0: return .media(.volumeUp)
        case 1: return .media(.volumeDown)
        case 16: return .media(.playPause)
        case 17, 19: return .media(.next)
        case 18, 20: return .media(.previous)
        default: return nil
        }
    }

    /// The next key typed binds to `action`; nil stops waiting.
    func captureKey(for action: ShifterAction?) {
        capturingKey = action
    }

    func bind(_ action: ShifterAction, toKey key: ShifterKey?) {
        bindings.bind(action, toKey: key)
        save()
    }

    /// A key typed on any keyboard or remote: bound while Set key waits, otherwise its action, if it has one.
    func pressKey(_ key: ShifterKey) {
        if let action = capturingKey {
            capturingKey = nil
            return bind(action, toKey: key)
        }
        guard let action = bindings.action(for: key) else { return }
        perform(action)
    }

    func bind(_ action: ShifterAction, to button: ControllerButton?) {
        bindings.bind(action, to: button)
        save()
    }

    private func save() {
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
