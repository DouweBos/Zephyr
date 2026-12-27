// Domain/Trainer.swift
// Zephyr
//
// Smart trainers and heart-rate straps over Bluetooth: FTMS for ERG control, plus heart rate and power meters, and
// road feel on trainers that shake the bike for the surface (Tacx NEO over FE-C).

import CoreBluetooth
import Foundation
import Observation
import ZephyrKit

struct TrainerDevice: Identifiable, Hashable {
    enum Kind: Hashable { case trainer, heartRate, powerMeter }
    let id: UUID
    let name: String
    let kind: Kind
}

struct TrainerMetrics: Equatable {
    var power: Double?
    var cadence: Double?
    var heartRate: Double?
    var speedKph: Double?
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
    func startScan()
    func stopScan()
    func connect(_ device: TrainerDevice)
    func disconnect()
    /// ERG target in watts; nil releases the trainer (free ride).
    func setTargetPower(_ watts: Int?)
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

/// CoreBluetooth central for FTMS trainers, heart-rate straps and power meters.
@MainActor
@Observable
final class BluetoothTrainer: NSObject, TrainerControlling {
    private(set) var state: TrainerState = .idle
    private(set) var devices: [TrainerDevice] = []
    private(set) var metrics = TrainerMetrics()
    private(set) var connectedHeartRate: String?
    @ObservationIgnored private var central: CBCentralManager?
    @ObservationIgnored private var peripherals: [UUID: CBPeripheral] = [:]
    @ObservationIgnored private var trainer: CBPeripheral?
    @ObservationIgnored private var controlPoint: CBCharacteristic?
    @ObservationIgnored private var hasControl = false
    @ObservationIgnored private var pendingTarget: Int?
    @ObservationIgnored private var pendingGrade: (grade: Double, crr: Double)?
    @ObservationIgnored private var roadFeelWrite: CBCharacteristic?
    @ObservationIgnored private var roadFeel = RoadFeel.off
    private static let roadFeelProtocol = TacxNeoRoadFeel()
    var supportsRoadFeel: Bool { roadFeelWrite != nil }
    @ObservationIgnored private var draft = 0.0
    @ObservationIgnored private var wantsScan = false

    private static let services = [FTMS.service, FTMS.heartRateService, FTMS.cyclingPowerService].map { CBUUID(string: $0) }
    /// Looked for once connected: the NEO advertises FTMS and offers FE-C beside it.
    private static let connectedServices = services + [CBUUID(string: roadFeelProtocol.service)]

    func startScan() {
        wantsScan = true
        if central == nil { central = CBCentralManager(delegate: self, queue: nil) }
        guard central?.state == .poweredOn else { return }
        state = .scanning
        central?.scanForPeripherals(withServices: Self.services)
    }

    func stopScan() {
        wantsScan = false
        central?.stopScan()
        if state == .scanning { state = .idle }
    }

    func connect(_ device: TrainerDevice) {
        guard let peripheral = peripherals[device.id] else { return }
        if device.kind == .trainer || device.kind == .powerMeter {
            trainer = peripheral
            state = .connecting(device.name)
        }
        peripheral.delegate = self
        central?.connect(peripheral)
    }

    func disconnect() {
        peripherals.values.forEach { central?.cancelPeripheralConnection($0) }
        trainer = nil
        controlPoint = nil
        roadFeelWrite = nil
        hasControl = false
        connectedHeartRate = nil
        state = .idle
    }

    func setTargetPower(_ watts: Int?) {
        pendingTarget = watts
        pendingGrade = nil
        guard let trainer, let controlPoint, hasControl else { return }
        let command: FTMS.Command = watts.map { .targetPower($0) } ?? .reset
        trainer.writeValue(command.data, for: controlPoint, type: .withResponse)
    }

    fileprivate func handle(_ characteristic: CBCharacteristic, from peripheral: CBPeripheral) {
        guard let data = characteristic.value else { return }
        switch characteristic.uuid.uuidString {
        case FTMS.indoorBikeData:
            if let bike = FTMS.parseBikeData(data) { apply(bike) }
        case FTMS.heartRateMeasurement:
            metrics.heartRate = FTMS.parseHeartRate(data)
        case FTMS.cyclingPowerMeasurement:
            if peripheral != trainer || controlPoint == nil { metrics.power = FTMS.parseCyclingPower(data) }
        case FTMS.controlPoint:
            if let response = FTMS.parseResponse(data), response.opCode == 0x00, response.success { tookControl(characteristic) }
        default:
            break
        }
    }

    private func apply(_ bike: FTMS.BikeData) {
        metrics.power = bike.power ?? metrics.power
        metrics.cadence = bike.cadence ?? metrics.cadence
        metrics.speedKph = bike.speedKph ?? metrics.speedKph
        if let heartRate = bike.heartRate, heartRate > 0, connectedHeartRate == nil { metrics.heartRate = heartRate }
    }

    /// Control granted: start the session, then send whatever target arrived while waiting.
    private func tookControl(_ controlPoint: CBCharacteristic) {
        hasControl = true
        trainer?.writeValue(FTMS.Command.start.data, for: controlPoint, type: .withResponse)
        if let pendingGrade { setSimulation(grade: pendingGrade.grade, crr: pendingGrade.crr) } else { setTargetPower(pendingTarget) }
    }

    func setSimulation(grade: Double, crr: Double) {
        pendingGrade = (grade, crr)
        pendingTarget = nil
        guard let trainer, let controlPoint, hasControl else { return }
        // Crr of the surface and Cw as RidePhysics uses them (Cw = ½ρCdA), so the trainer and the world agree on the road.
        let physics = RidePhysics(riderKg: 75)
        let command = FTMS.Command.simulation(windSpeed: 0, grade: grade, crr: crr,
                                              windResistance: 0.5 * physics.airDensity * physics.cda * (1 - draft))
        trainer.writeValue(command.data, for: controlPoint, type: .withResponse)
    }

    func setRoadFeel(_ feel: RoadFeel) {
        guard feel != roadFeel, let trainer, let roadFeelWrite else { return }
        roadFeel = feel
        let type: CBCharacteristicWriteType = roadFeelWrite.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
        trainer.writeValue(Self.roadFeelProtocol.command(feel), for: roadFeelWrite, type: type)
    }

    func setDraft(_ share: Double) {
        draft = min(max(share, 0), 1)
        if let pendingGrade { setSimulation(grade: pendingGrade.grade, crr: pendingGrade.crr) }
    }

    fileprivate func discovered(_ characteristic: CBCharacteristic, on peripheral: CBPeripheral) {
        if characteristic.uuid.uuidString == Self.roadFeelProtocol.writeCharacteristic, peripheral == trainer {
            roadFeelWrite = characteristic
            roadFeel = .off
            return
        }
        switch characteristic.uuid.uuidString {
        case FTMS.controlPoint:
            controlPoint = characteristic
            peripheral.setNotifyValue(true, for: characteristic)
            peripheral.writeValue(FTMS.Command.requestControl.data, for: characteristic, type: .withResponse)
            state = .connected(peripheral.name ?? "Trainer")
        case FTMS.indoorBikeData, FTMS.heartRateMeasurement, FTMS.cyclingPowerMeasurement:
            peripheral.setNotifyValue(true, for: characteristic)
            if characteristic.uuid.uuidString == FTMS.heartRateMeasurement { connectedHeartRate = peripheral.name ?? "Heart rate" }
            if characteristic.uuid.uuidString == FTMS.cyclingPowerMeasurement, peripheral == trainer, controlPoint == nil {
                state = .connected(peripheral.name ?? "Power meter")
            }
        default:
            break
        }
    }
}

extension BluetoothTrainer: CBCentralManagerDelegate, CBPeripheralDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let on = central.state == .poweredOn
        Task { @MainActor in
            self.state = on ? (self.wantsScan ? .scanning : .idle) : .bluetoothOff
            if on, self.wantsScan { central.scanForPeripherals(withServices: Self.services) }
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber
    ) {
        let uuids = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []).map(\.uuidString)
        let kind: TrainerDevice.Kind = uuids.contains(FTMS.service) ? .trainer
            : uuids.contains(FTMS.cyclingPowerService) ? .powerMeter : .heartRate
        let name = peripheral.name ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? "Unnamed"
        Task { @MainActor in
            self.peripherals[peripheral.identifier] = peripheral
            guard !self.devices.contains(where: { $0.id == peripheral.identifier }) else { return }
            self.devices.append(TrainerDevice(id: peripheral.identifier, name: name, kind: kind))
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        Task { @MainActor in peripheral.discoverServices(Self.connectedServices) }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in
            if peripheral == self.trainer {
                self.controlPoint = nil
                self.roadFeelWrite = nil
                self.hasControl = false
                self.state = .idle
            } else {
                self.connectedHeartRate = nil
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        Task { @MainActor in
            peripheral.services?.forEach { peripheral.discoverCharacteristics(nil, for: $0) }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        Task { @MainActor in
            service.characteristics?.forEach { self.discovered($0, on: peripheral) }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        Task { @MainActor in self.handle(characteristic, from: peripheral) }
    }
}
