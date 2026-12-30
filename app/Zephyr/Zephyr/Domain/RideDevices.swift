// Domain/RideDevices.swift
// Zephyr
//
// The ride's other devices as the ride engine speaks them (ride_fan_*, ride_headwind_*, ride_zwift_*): the smart fan's
// director, a KICKR Headwind's commands and reports, a Zwift Click or Play's buttons and buzz, and presses from held
// buttons. CoreBluetooth and GameController carry the bytes; the engine decides what they mean.

import Foundation
import RideEngineC
import ZephyrKit

/// Decides each fan write from the ride's speed or heart rate, without hunting.
@MainActor
final class FanDirector {
    private let handle: OpaquePointer

    init(settings: FanSettings = .standard) {
        handle = ride_fan_create(Self.json(settings))
    }

    deinit { ride_fan_destroy(handle) }

    func use(_ settings: FanSettings) { ride_fan_use(handle, Self.json(settings)) }

    /// The percent to write this ride second, or nil to leave the fan as it is.
    func update(speedKph: Double, heartRate: Double?, thresholdHeartRate: Double, paused: Bool, at time: TimeInterval) -> Int? {
        let percent = ride_fan_update(handle, speedKph, heartRate ?? .nan, thresholdHeartRate, paused ? 1 : 0, time)
        return percent < 0 ? nil : Int(percent)
    }

    /// The ride is over: the percent that turns the fan off, or nil when it never ran.
    func end() -> Int? {
        let percent = ride_fan_end(handle)
        return percent < 0 ? nil : Int(percent)
    }

    private static func json(_ settings: FanSettings) -> String {
        (try? JSONEncoder().encode(settings)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }
}

/// A KICKR Headwind's GATT and the bytes it takes and sends.
enum Headwind {
    static let service = "A026EE0C-0A7D-4AB3-97FA-F1500F9FEB8B"
    static let characteristic = "A026E038-0A7D-4AB3-97FA-F1500F9FEB8B"

    enum Mode: UInt8 {
        case off = 1, heartRate, speed, manual, sleep
    }

    struct State: Equatable {
        let percent: Int
        let mode: Mode?
    }

    static func isHeadwind(named name: String?) -> Bool { name.map { ride_headwind_is($0) == 1 } ?? false }

    static func mode(_ mode: Mode) -> Data { bytes { ride_headwind_mode(mode.rawValue, $0, $1) } }

    /// The writes that bring the fan to `percent` from `current`, one 4-byte command each.
    static func commands(for percent: Int, from current: Mode?) -> [Data] {
        let all = bytes { ride_headwind_commands(Int32(percent), current?.rawValue ?? 0, $0, $1) }
        return stride(from: 0, to: all.count, by: 4).map { all.subdata(in: $0..<min($0 + 4, all.count)) }
    }

    static func parseState(_ data: Data) -> State? {
        var percent: Int32 = 0, mode: UInt8 = 0
        let ok = data.withUnsafeBytes { ride_headwind_state($0.bindMemory(to: UInt8.self).baseAddress, data.count, &percent, &mode) }
        return ok == 0 ? State(percent: Int(percent), mode: Mode(rawValue: mode)) : nil
    }
}

/// A Zwift Click or Play's GATT, its handshake, buttons and buzz.
enum ZwiftController {
    static let service = "00000001-19CA-4651-86E5-FA29DCDD09D1"
    static let measurement = "00000002-19CA-4651-86E5-FA29DCDD09D1"
    static let controlPoint = "00000003-19CA-4651-86E5-FA29DCDD09D1"
    static let response = "00000004-19CA-4651-86E5-FA29DCDD09D1"

    enum Kind: Hashable {
        case click, playLeft, playRight

        var name: String {
            switch self {
            case .click: "Zwift Click"
            case .playLeft: "Zwift Play (left)"
            case .playRight: "Zwift Play (right)"
            }
        }
    }

    static var handshake: Data { bytes { ride_zwift_handshake($0, $1) } }

    static func kind(manufacturerData data: Data) -> Kind? {
        switch data.withUnsafeBytes({ ride_zwift_kind($0.bindMemory(to: UInt8.self).baseAddress, data.count) }) {
        case 0: .click
        case 1: .playLeft
        case 2: .playRight
        default: nil
        }
    }

    static func isHandshakeReply(_ data: Data) -> Bool {
        data.withUnsafeBytes { ride_zwift_is_handshake_reply($0.bindMemory(to: UInt8.self).baseAddress, data.count) } == 1
    }

    /// The shift buzz, on both sides.
    static func vibrate() -> Data { bytes { ride_zwift_vibrate(2, $0, $1) } }

    /// The buttons a notification says are held; nil when it isn't about buttons.
    static func held(_ data: Data) -> Set<ControllerButton>? {
        let mask = data.withUnsafeBytes { ride_zwift_buttons($0.bindMemory(to: UInt8.self).baseAddress, data.count) }
        return mask < 0 ? nil : ButtonPresses.buttons(UInt32(mask))
    }
}

/// Each button acts once, when it goes down.
struct ButtonPresses {
    private var held: UInt32 = 0

    mutating func update(held now: Set<ControllerButton>) -> [ControllerButton] {
        let mask = ControllerButton.allCases.enumerated().reduce(UInt32(0)) { now.contains($1.element) ? $0 | 1 << $1.offset : $0 }
        defer { held = mask }
        return ControllerButton.allCases.enumerated().filter { ride_buttons_pressed(held, mask) & 1 << $0.offset != 0 }.map(\.element)
    }

    static func buttons(_ mask: UInt32) -> Set<ControllerButton> {
        Set(ControllerButton.allCases.enumerated().filter { mask & 1 << $0.offset != 0 }.map(\.element))
    }
}

private func bytes(_ fill: (UnsafeMutablePointer<UInt8>, Int) -> Int) -> Data {
    var out = [UInt8](repeating: 0, count: 64)
    let n = out.withUnsafeMutableBufferPointer { fill($0.baseAddress!, $0.count) }
    return Data(out.prefix(n))
}
