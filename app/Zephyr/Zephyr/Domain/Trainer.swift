// Domain/Trainer.swift
// Zephyr
//
// What the ride asks of the trainer and its sensors: a smart trainer (FTMS) for ERG and SIM, and beside it a power meter,
// a cadence sensor and a heart-rate strap, each in its own role (BluetoothTrainer, MockTrainer).

import Foundation
import Observation
import ZephyrKit

struct TrainerDevice: Identifiable, Hashable, Codable {
    enum Kind: Hashable, Codable { case trainer, powerMeter, cadence, heartRate }
    let id: UUID
    let name: String
    let kind: Kind
}

struct TrainerMetrics: Equatable {
    enum CadenceSource: String, Decodable { case trainer, powerMeter, cadenceSensor }
    var power: Double?
    var cadence: Double?
    var heartRate: Double?
    var speedKph: Double?
    /// Who supplies `power` and `cadence` this moment.
    var powerSource: PowerSource?
    var cadenceSource: CadenceSource?
    /// Watts power match adds to the ERG target (negative takes off), while it applies.
    var powerMatch: Int?
    /// The trainer and the sensors supplying a reading now, by name, for the ride's FIT file.
    var devices: [RideDevice] = []
}

/// The power meter's zero-offset calibration, as the engine's link reports it.
enum PowerMeterCalibration: Equatable, Decodable {
    enum Failure: Equatable { case notSupported, refused, timedOut }
    case running, done(offset: Int?), failed(Failure)

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let word = try? c.decode(String.self) {
            self = switch word {
            case "running": .running
            case "notSupported": .failed(.notSupported)
            case "refused": .failed(.refused)
            default: .failed(.timedOut)
            }
        } else {
            self = .done(offset: try c.decode([String: Int?].self)["done"] ?? nil)
        }
    }
}

/// A device finished connecting, or the rider disconnected everything (forgetting what was remembered).
enum TrainerDeviceChange: Equatable {
    case connected(TrainerDevice), forgotten
}

enum TrainerState: Equatable {
    case bluetoothOff, idle, scanning, connecting(String), connected(String)
}

@MainActor
protocol TrainerControlling: AnyObject {
    var state: TrainerState { get }
    var devices: [TrainerDevice] { get }
    var metrics: TrainerMetrics { get }
    var connectedHeartRate: String? { get }
    /// A power meter and a cadence sensor paired beside the trainer.
    var connectedPowerMeter: String? { get }
    var connectedCadence: String? { get }
    /// A paired power meter supplies ride power, and power match moves ERG targets so it reads them.
    var usesPowerMeter: Bool { get }
    func setUsesPowerMeter(_ on: Bool)
    /// The power meter's last zero-offset calibration, from Calibrate on the card.
    var calibration: PowerMeterCalibration? { get }
    func calibratePowerMeter()
    /// The riding rider's settings: their power-meter choice is read from and kept there.
    func usePreferences(_ defaults: UserDefaults)
    func startScan()
    func stopScan()
    func connect(_ device: TrainerDevice)
    func disconnect()
    /// Lets go of one device, as a rider's own sensors go when another rider takes the Mac.
    func disconnect(_ device: TrainerDevice)
    /// The trainer and sensors connected now, so a resumed ride can find them again.
    var connectedDevices: [TrainerDevice] { get }
    /// Connects these devices again as soon as they're in range: a ride resumed, or a rider's own sensors at launch.
    func reconnect(_ devices: [TrainerDevice])
    /// Connects the trainer this Mac used last, once it's in range; Disconnect forgets it.
    func reconnectRemembered()
    /// Tells the riding rider's session, which keeps their own sensors for next time.
    var onDeviceChange: ((TrainerDeviceChange) -> Void)? { get set }
    /// Whether the connected trainer can shake the bike for the surface.
    var supportsRoadFeel: Bool { get }
    /// The engine's link to the trainer and sensors: the ride hands it to the engine, which says what to write.
    var link: TrainerLink { get }
    /// The clock the link's readings are stamped with: the Mac's uptime, or a mock's own ride clock.
    var linkNow: TimeInterval { get }
    /// The engine has run the ride on: make the writes it queued (a mock reads what it was told).
    func linkAdvanced()
}

enum TrainerError: LocalizedError {
    case bluetoothOff, controlRefused
    var errorDescription: String? {
        switch self {
        case .bluetoothOff: "Turn on Bluetooth to connect your trainer."
        case .controlRefused: "The trainer didn't accept ERG control. Close other apps using it."
        }
    }
}
