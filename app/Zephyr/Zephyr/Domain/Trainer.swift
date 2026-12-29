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
    var power: Double?
    var cadence: Double?
    var heartRate: Double?
    var speedKph: Double?
    /// Who supplies `power` and `cadence` this moment.
    var powerSource: PowerSource?
    var cadenceSource: RideSensors.Sensor?
    /// Watts power match adds to the ERG target (negative takes off), while it applies.
    var powerMatch: Int?
    /// The trainer and the sensors supplying a reading now, by name, for the ride's FIT file.
    var devices: [RideDevice] = []
}

extension TrainerMetrics {
    /// The readings the sensors give at `time`, named for the devices in each role.
    init(_ sensors: RideSensors, at time: TimeInterval, trainer: String?, powerMeter: String?, heartRate: Double?, speedKph: Double?,
         cadenceSensor: String? = nil, strap: String? = nil) {
        let power = sensors.power(at: time), cadence = sensors.cadence(at: time)
        self.init(power: power?.watts, cadence: cadence?.rpm, heartRate: heartRate, speedKph: speedKph,
                  cadenceSource: cadence?.source)
        powerSource = power.map {
            PowerSource(kind: $0.source, name: ($0.source == .powerMeter ? powerMeter : trainer) ?? "Trainer")
        }
        if sensors.matches(at: time), let offset = sensors.match.offset { powerMatch = Int(offset.rounded()) }
        devices = [trainer.map { RideDevice(kind: .trainer, name: $0) }, powerSource.map(RideDevice.init),
                   cadence?.source == .cadenceSensor ? cadenceSensor.map { RideDevice(kind: .cadence, name: $0) } : nil,
                   heartRate != nil ? strap.map { RideDevice(kind: .heartRate, name: $0) } : nil].compactMap { $0 }
    }
}

/// A device finished connecting, or the rider disconnected everything (forgetting what was remembered).
enum TrainerDeviceChange: Equatable {
    case connected(TrainerDevice), forgotten
}

extension RideRecorder {
    /// A second of the ride as the sensors read it, credited to its power source and the devices supplying it.
    mutating func record(_ metrics: TrainerMetrics) {
        record(power: metrics.power, heartRate: metrics.heartRate, cadence: metrics.cadence, source: metrics.powerSource,
               devices: metrics.devices)
    }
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
    var calibration: CyclingPower.Calibration? { get }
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
    /// ERG target in watts; nil releases the trainer (free ride).
    func setTargetPower(_ watts: Int?)
    /// Through an interval of 30 s or less power match sends the plain target and learns nothing.
    func pausePowerMatch(_ paused: Bool)
    /// Free ride on a road: the trainer resists like this grade (a fraction, already scaled by trainer difficulty) on a
    /// surface rolling with this Crr.
    func setSimulation(grade: Double, crr: Double)
    /// Whether the connected trainer can shake the bike for the surface.
    var supportsRoadFeel: Bool { get }
    /// The surface's vibration; trainers without road feel ignore it.
    func setRoadFeel(_ feel: RoadFeel)
    /// The share of air drag another rider's slipstream takes off, so a simulated road gets easier on a wheel.
    func setDraft(_ share: Double)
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
