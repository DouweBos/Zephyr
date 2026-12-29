// Domain/BluetoothTrainer.swift
// Zephyr
//
// CoreBluetooth central for a smart trainer (FTMS) and, each in its own role, a power meter (Cycling Power), a cadence
// sensor (CSC) and a heart-rate strap; road feel on trainers that shake the bike (Tacx NEO over FE-C). Which sensor
// supplies power and cadence, and power match, are ZephyrKit's `RideSensors`.

import CoreBluetooth
import Foundation
import Observation
import ZephyrKit

@MainActor
@Observable
final class BluetoothTrainer: NSObject, TrainerControlling {
    private(set) var state: TrainerState = .idle
    private(set) var devices: [TrainerDevice] = []
    private(set) var metrics = TrainerMetrics()
    private(set) var connectedHeartRate: String?
    private(set) var connectedPowerMeter: String?
    private(set) var connectedCadence: String?
    var usesPowerMeter: Bool { sensors.usesPowerMeter }
    private(set) var calibration: CyclingPower.Calibration?
    @ObservationIgnored private var powerControlPoint: CBCharacteristic?
    @ObservationIgnored private var sensors: RideSensors
    /// The riding rider's settings, where whether their power meter supplies power is kept.
    @ObservationIgnored private var preferences: UserDefaults = .standard
    @ObservationIgnored private var central: CBCentralManager?
    @ObservationIgnored private var peripherals: [UUID: CBPeripheral] = [:]
    @ObservationIgnored private var trainer: CBPeripheral?
    @ObservationIgnored private var powerMeter: CBPeripheral?
    @ObservationIgnored private var cadenceSensor: CBPeripheral?
    @ObservationIgnored private var controlPoint: CBCharacteristic?
    @ObservationIgnored private var hasControl = false
    @ObservationIgnored private var pendingTarget: Int?
    @ObservationIgnored private var pendingGrade: (grade: Double, crr: Double)?
    @ObservationIgnored private var roadFeelWrite: CBCharacteristic?
    @ObservationIgnored private var roadFeel = RoadFeel.off
    @ObservationIgnored private var heartRate: Double?
    @ObservationIgnored private var speedKph: Double?
    @ObservationIgnored private var ticker: Task<Void, Never>?
    private static let roadFeelProtocol = TacxNeoRoadFeel()
    var supportsRoadFeel: Bool { roadFeelWrite != nil }
    @ObservationIgnored private var draft = 0.0
    @ObservationIgnored private var wantsScan = false
    /// What a resumed ride or a launch asked to get back, connected the moment each is in range.
    @ObservationIgnored private var wanted: [TrainerDevice] = []
    private(set) var connectedDevices: [TrainerDevice] = []
    @ObservationIgnored var onDeviceChange: ((TrainerDeviceChange) -> Void)?
    /// The Mac's settings, where its trainer is remembered for the next launch.
    @ObservationIgnored private let defaults: UserDefaults
    static let rememberedKey = "ZephyrTrainer"

    private static let services = [FTMS.service, FTMS.heartRateService, CyclingPower.service, CyclingSpeedCadence.service]
        .map { CBUUID(string: $0) }
    /// Looked for once connected: the NEO advertises FTMS and offers FE-C beside it.
    private static let connectedServices = services + [CBUUID(string: roadFeelProtocol.service)]

    init(usesPowerMeter: Bool = true, defaults: UserDefaults = .standard) {
        sensors = RideSensors(usesPowerMeter: usesPowerMeter)
        self.defaults = defaults
    }

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    func setUsesPowerMeter(_ on: Bool) {
        sensors.usesPowerMeter = on
        preferences.set(on, forKey: ZephyrPreferences.Key.usesPowerMeter)
        refresh()
    }

    func calibratePowerMeter() {
        guard let powerMeter else { return }
        guard let powerControlPoint else { return calibration = .failed(.notSupported) }
        calibration = .running
        powerMeter.writeValue(CyclingPower.startOffsetCompensation, for: powerControlPoint, type: .withResponse)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(CyclingPower.calibrationTimeoutS))
            if self?.calibration == .running { self?.calibration = .failed(.timedOut) }
        }
    }

    func usePreferences(_ defaults: UserDefaults) {
        preferences = defaults
        sensors.usesPowerMeter = ZephyrPreferences.usesPowerMeter(in: defaults)
        refresh()
    }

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

    func reconnect(_ devices: [TrainerDevice]) {
        let missing = devices.filter { device in
            !connectedDevices.contains { $0.id == device.id } && !wanted.contains { $0.id == device.id }
        }
        wanted += missing
        guard !wanted.isEmpty else { return }
        if central == nil { central = CBCentralManager(delegate: self, queue: nil) } else { connectWanted() }
    }

    func reconnectRemembered() {
        guard let device = defaults.data(forKey: Self.rememberedKey).flatMap({ try? JSONDecoder().decode(TrainerDevice.self, from: $0) })
        else { return }
        reconnect([device])
    }

    /// Devices the system knows connect as soon as they're in range; any it doesn't are searched for.
    private func connectWanted() {
        guard central?.state == .poweredOn, !wanted.isEmpty else { return }
        for peripheral in central?.retrievePeripherals(withIdentifiers: wanted.map(\.id)) ?? [] {
            peripherals[peripheral.identifier] = peripheral
        }
        for device in wanted where peripherals[device.id] != nil { connect(device) }
        if !wanted.isEmpty { startScan() }
    }

    func connect(_ device: TrainerDevice) {
        guard let peripheral = peripherals[device.id] else { return }
        wanted.removeAll { $0.id == device.id }
        connectedDevices.removeAll { $0.kind == device.kind && device.kind != .heartRate }
        connectedDevices.append(device)
        switch device.kind {
        case .trainer:
            trainer = peripheral
            state = .connecting(device.name)
        case .powerMeter:
            powerMeter = peripheral
            if trainer == nil { state = .connecting(device.name) }
        case .cadence:
            cadenceSensor = peripheral
        case .heartRate:
            break
        }
        peripheral.delegate = self
        central?.connect(peripheral)
        startTicking()
    }

    func disconnect() {
        defaults.removeObject(forKey: Self.rememberedKey)
        onDeviceChange?(.forgotten)
        peripherals.values.forEach { central?.cancelPeripheralConnection($0) }
        connectedDevices = []
        wanted = []
        trainer = nil
        powerMeter = nil
        cadenceSensor = nil
        controlPoint = nil
        roadFeelWrite = nil
        hasControl = false
        connectedHeartRate = nil
        connectedPowerMeter = nil
        connectedCadence = nil
        powerControlPoint = nil
        calibration = nil
        sensors = RideSensors(usesPowerMeter: sensors.usesPowerMeter)
        ticker?.cancel()
        metrics = TrainerMetrics()
        state = .idle
    }

    func disconnect(_ device: TrainerDevice) {
        wanted.removeAll { $0.id == device.id }
        guard let peripheral = peripherals[device.id] else { return }
        central?.cancelPeripheralConnection(peripheral)
    }

    func setTargetPower(_ watts: Int?) {
        pendingTarget = watts
        pendingGrade = nil
        let corrected = sensors.setTarget(watts, at: now)
        writeTarget(corrected)
    }

    func pausePowerMatch(_ paused: Bool) {
        guard paused != sensors.matchPaused else { return }
        sensors.pauseMatch(paused)
        refresh()
    }

    private func writeTarget(_ watts: Int?) {
        guard let trainer, let controlPoint, hasControl else { return }
        let command: FTMS.Command = watts.map { .targetPower($0) } ?? .reset
        trainer.writeValue(command.data, for: controlPoint, type: .withResponse)
    }

    fileprivate func handle(_ characteristic: CBCharacteristic, from peripheral: CBPeripheral) {
        guard let data = characteristic.value else { return }
        switch characteristic.uuid.uuidString {
        case FTMS.indoorBikeData:
            guard let bike = FTMS.parseBikeData(data) else { return }
            sensors.trainer(power: bike.power, cadence: bike.cadence, at: now)
            speedKph = bike.speedKph ?? speedKph
            if let rate = bike.heartRate, rate > 0, connectedHeartRate == nil { heartRate = rate }
        case FTMS.heartRateMeasurement:
            heartRate = FTMS.parseHeartRate(data)
        case CyclingPower.measurement, CyclingSpeedCadence.measurement, CyclingPower.controlPoint:
            ingestSensor(characteristic.uuid.uuidString, data, from: peripheral)
        case FTMS.controlPoint:
            if let response = FTMS.parseResponse(data), response.opCode == 0x00, response.success { tookControl(characteristic) }
        default:
            return
        }
        refresh()
    }

    /// A power meter's or cadence sensor's measurement; Cycling Power from a trainer without FTMS is its own reading.
    private func ingestSensor(_ uuid: String, _ data: Data, from peripheral: CBPeripheral) {
        if uuid == CyclingPower.controlPoint {
            if peripheral == powerMeter, let answer = CyclingPower.parseCalibration(data) { calibration = answer }
            return
        }
        if uuid == CyclingSpeedCadence.measurement {
            if peripheral == cadenceSensor, let measurement = CyclingSpeedCadence.parse(data) { sensors.cadenceSensor(measurement, at: now) }
            return
        }
        guard let measurement = CyclingPower.parse(data) else { return }
        if peripheral == powerMeter {
            sensors.powerMeter(measurement, at: now)
        } else if peripheral == trainer, controlPoint == nil {
            sensors.trainer(power: measurement.power, cadence: nil, at: now)
        }
    }

    /// Publishes what the sensors read now, and resends an ERG target power match (or a dropout) has moved.
    private func refresh() {
        let time = now
        let fresh = TrainerMetrics(sensors, at: time, trainer: trainer?.name, powerMeter: connectedPowerMeter,
                                   heartRate: heartRate, speedKph: speedKph, cadenceSensor: connectedCadence, strap: connectedHeartRate)
        if fresh != metrics { metrics = fresh }
        if let watts = sensors.resend(at: time) { writeTarget(watts) }
    }

    /// Once a second, so a sensor that goes quiet falls back to the next even with nothing else arriving.
    private func startTicking() {
        guard ticker == nil || ticker?.isCancelled == true else { return }
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                self?.refresh()
            }
        }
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
        _ = sensors.setTarget(nil, at: now)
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

    /// Connected and reading: the trainer is remembered for this Mac, and the riding rider's session hears of it.
    private func connected(_ peripheral: CBPeripheral) {
        guard let device = connectedDevices.first(where: { $0.id == peripheral.identifier }) else { return }
        if device.kind == .trainer, let data = try? JSONEncoder().encode(device) { defaults.set(data, forKey: Self.rememberedKey) }
        onDeviceChange?(.connected(device))
    }

    fileprivate func discovered(_ characteristic: CBCharacteristic, on peripheral: CBPeripheral) {
        if characteristic.uuid.uuidString == Self.roadFeelProtocol.writeCharacteristic, peripheral == trainer {
            roadFeelWrite = characteristic
            roadFeel = .off
            return
        }
        switch characteristic.uuid.uuidString {
        case FTMS.controlPoint where peripheral == trainer:
            controlPoint = characteristic
            peripheral.setNotifyValue(true, for: characteristic)
            peripheral.writeValue(FTMS.Command.requestControl.data, for: characteristic, type: .withResponse)
            state = .connected(peripheral.name ?? "Trainer")
            connected(peripheral)
        case FTMS.indoorBikeData where peripheral == trainer:
            peripheral.setNotifyValue(true, for: characteristic)
        case FTMS.heartRateMeasurement:
            peripheral.setNotifyValue(true, for: characteristic)
            connectedHeartRate = peripheral.name ?? "Heart rate"
            if peripheral != trainer { connected(peripheral) }
        default:
            discoveredSensor(characteristic, on: peripheral)
        }
    }

    /// A power meter's measurement and control point, a cadence sensor's measurement, or a trainer's own power.
    private func discoveredSensor(_ characteristic: CBCharacteristic, on peripheral: CBPeripheral) {
        switch characteristic.uuid.uuidString {
        case CyclingPower.measurement where peripheral == powerMeter || peripheral == trainer:
            peripheral.setNotifyValue(true, for: characteristic)
            guard peripheral == powerMeter else { return }
            connectedPowerMeter = peripheral.name ?? "Power meter"
            if trainer == nil { state = .connected(connectedPowerMeter ?? "Power meter") }
            connected(peripheral)
        case CyclingPower.controlPoint where peripheral == powerMeter:
            // Its answers come as indications, which must be on before anything is written.
            powerControlPoint = characteristic
            peripheral.setNotifyValue(true, for: characteristic)
        case CyclingSpeedCadence.measurement where peripheral == cadenceSensor:
            peripheral.setNotifyValue(true, for: characteristic)
            connectedCadence = peripheral.name ?? "Cadence"
            connected(peripheral)
        default:
            break
        }
    }

    fileprivate func lost(_ peripheral: CBPeripheral) {
        connectedDevices.removeAll { $0.id == peripheral.identifier }
        if peripheral == trainer {
            controlPoint = nil
            roadFeelWrite = nil
            hasControl = false
            sensors.forget(.trainer)
            state = connectedPowerMeter.map { .connected($0) } ?? .idle
        } else if peripheral == powerMeter {
            connectedPowerMeter = nil
            powerControlPoint = nil
            calibration = nil
            sensors.forget(.powerMeter)
            if trainer == nil { state = .idle }
        } else if peripheral == cadenceSensor {
            connectedCadence = nil
            sensors.forget(.cadenceSensor)
        } else {
            connectedHeartRate = nil
            heartRate = nil
        }
        refresh()
    }

    /// The role a device advertises: FTMS makes a trainer (most also offer Cycling Power), then power, then cadence.
    nonisolated static func kind(advertising uuids: [String]) -> TrainerDevice.Kind {
        if uuids.contains(FTMS.service) { return .trainer }
        if uuids.contains(CyclingPower.service) { return .powerMeter }
        if uuids.contains(CyclingSpeedCadence.service) { return .cadence }
        return .heartRate
    }
}

extension BluetoothTrainer: CBCentralManagerDelegate, CBPeripheralDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let on = central.state == .poweredOn
        Task { @MainActor in
            self.state = on ? (self.wantsScan ? .scanning : .idle) : .bluetoothOff
            if on, self.wantsScan { central.scanForPeripherals(withServices: Self.services) }
            if on { self.connectWanted() }
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber
    ) {
        let uuids = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []).map(\.uuidString)
        let kind = Self.kind(advertising: uuids)
        let name = peripheral.name ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? "Unnamed"
        Task { @MainActor in
            self.peripherals[peripheral.identifier] = peripheral
            if let device = self.wanted.first(where: { $0.id == peripheral.identifier }) { self.connect(device) }
            guard !self.devices.contains(where: { $0.id == peripheral.identifier }) else { return }
            self.devices.append(TrainerDevice(id: peripheral.identifier, name: name, kind: kind))
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        Task { @MainActor in peripheral.discoverServices(Self.connectedServices) }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in self.lost(peripheral) }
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
