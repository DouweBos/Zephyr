// Ride/Engine/TrainerLink.swift
// Zephyr
//
// The ride engine's trainer link (ride_trainer_*): FTMS, FE-C road feel, power meters, cadence sensors, straps,
// power match and calibration, all as bytes. The app's Bluetooth (or the mock) carries them and does nothing else.

import Foundation
import RideEngineC
import ZephyrKit

@MainActor
final class TrainerLink {
    /// What the link reads now and who's connected, as ride_trainer_status answers.
    struct Status: Decodable, Equatable {
        var power: Double?
        var cadence: Double?
        var heartRate: Double?
        var speedKph: Double?
        var cadenceSource: TrainerMetrics.CadenceSource?
        var source: PowerSource?
        var devices: [RideDevice]
        var names: [String?]
        var hasControl: Bool
        var supportsRoadFeel: Bool
        var powerMatch: Int?
        var usesPowerMeter: Bool
        var matchPaused: Bool
        var calibration: PowerMeterCalibration?
    }

    struct Write {
        let kind: TrainerDevice.Kind
        let characteristic: String
        let withoutResponse: Bool
        let bytes: Data
    }

    /// One thing the trainer was told, for the mock's log and feel.
    enum Change: Equatable {
        case erg(asked: Int?, trainer: Int?), sim(grade: Double, crr: Double), draft(Double), roadFeel(String, Int)
        case matched(asked: Int, trainer: Int)
    }

    let handle: OpaquePointer

    init(usesPowerMeter: Bool) {
        handle = ride_trainer_create(usesPowerMeter ? 1 : 0)
    }

    deinit {
        ride_trainer_destroy(handle)
    }

    static func role(_ kind: TrainerDevice.Kind) -> UInt8 {
        switch kind {
        case .trainer: 0
        case .powerMeter: 1
        case .cadence: 2
        case .heartRate: 3
        }
    }

    static func kind(_ role: UInt8) -> TrainerDevice.Kind {
        [.trainer, .powerMeter, .cadence, .heartRate][Int(min(role, 3))]
    }

    private static func strings(_ p: UnsafePointer<CChar>?) -> [String] {
        guard let p, let data = String(cString: p).data(using: .utf8) else { return [] }
        return (try? JSONDecoder().decode([String].self, from: data)) ?? []
    }

    private static func json(_ value: Any) -> String {
        (try? JSONSerialization.data(withJSONObject: value)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
    }

    var scanServices: [String] { Self.strings(ride_trainer_scan_services(handle)) }

    static func kind(advertising services: [String]) -> TrainerDevice.Kind {
        kind(ride_trainer_role(json(services)))
    }

    func notifications(_ kind: TrainerDevice.Kind) -> [String] {
        Self.strings(ride_trainer_notifications(handle, Self.role(kind)))
    }

    func connected(_ kind: TrainerDevice.Kind, name: String, characteristics: [String]) {
        ride_trainer_connected(handle, Self.role(kind), name, Self.json(characteristics))
    }

    func disconnected(_ kind: TrainerDevice.Kind) {
        ride_trainer_disconnected(handle, Self.role(kind))
    }

    func notify(_ kind: TrainerDevice.Kind, characteristic: String, value: Data, now: TimeInterval) {
        value.withUnsafeBytes { raw in
            ride_trainer_notify(handle, Self.role(kind), characteristic, raw.bindMemory(to: UInt8.self).baseAddress, raw.count, now)
        }
    }

    /// A mock device's reading; the strap's bpm goes in `power`.
    func reading(_ kind: TrainerDevice.Kind, power: Double?, cadence: Double?, speedKph: Double? = nil, now: TimeInterval) {
        ride_trainer_reading(handle, Self.role(kind), power ?? .nan, cadence ?? .nan, speedKph ?? .nan, now)
    }

    func nextWrite() -> Write? {
        var out = RideTrainerWrite()
        guard ride_trainer_next_write(handle, &out) == 1 else { return nil }
        let bytes = withUnsafeBytes(of: out.bytes) { Data($0.prefix(Int(out.length))) }
        let characteristic = withUnsafeBytes(of: out.characteristic) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        return Write(kind: Self.kind(out.role), characteristic: characteristic, withoutResponse: out.without_response == 1, bytes: bytes)
    }

    func refresh(now: TimeInterval) {
        ride_trainer_refresh(handle, now)
    }

    /// Outside a ride: `["erg": 200]`, `["erg": NSNull()]`, `["usesPowerMeter": true]`, `["calibrate": true]`.
    func command(_ command: [String: Any], now: TimeInterval) {
        ride_trainer_command(handle, Self.json(command), now)
    }

    func status(now: TimeInterval) -> Status? {
        guard let p = ride_trainer_status(handle, now) else { return nil }
        return try? JSONDecoder().decode(Status.self, from: Data(String(cString: p).utf8))
    }

    func takeChanges() -> [Change] {
        guard let p = ride_trainer_take_changes(handle),
              let list = try? JSONSerialization.jsonObject(with: Data(String(cString: p).utf8)) as? [[String: Any]] else { return [] }
        return list.compactMap { change in
            if let erg = change["erg"] as? [String: Any] { return .erg(asked: erg["asked"] as? Int, trainer: erg["trainer"] as? Int) }
            if let sim = change["sim"] as? [String: Double] { return .sim(grade: sim["grade"] ?? 0, crr: sim["crr"] ?? 0) }
            if let draft = change["draft"] as? Double { return .draft(draft) }
            if let feel = change["roadFeel"] as? [String: Any] {
                return .roadFeel(feel["surface"] as? String ?? "", feel["intensity"] as? Int ?? 0)
            }
            if let m = change["matched"] as? [String: Int] { return .matched(asked: m["asked"] ?? 0, trainer: m["trainer"] ?? 0) }
            return nil
        }
    }
}

extension TrainerMetrics {
    /// The link's readings as the ride and the cards show them.
    init(_ status: TrainerLink.Status) {
        self.init(power: status.power, cadence: status.cadence, heartRate: status.heartRate, speedKph: status.speedKph,
                  powerSource: status.source, cadenceSource: status.cadenceSource, powerMatch: status.powerMatch, devices: status.devices)
    }
}
