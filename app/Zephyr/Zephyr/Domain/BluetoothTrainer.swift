// Domain/BluetoothTrainer.swift
// Zephyr
//
// CoreBluetooth central for a smart trainer and, each in its own role, a power meter, a cadence sensor and a heart-rate
// strap. It only carries bytes: what to subscribe to, what each reading means and what to write (FTMS, FE-C road feel,
// Cycling Power, power match, calibration) are the ride engine's `TrainerLink`.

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
    private(set) var usesPowerMeter: Bool
    private(set) var calibration: PowerMeterCalibration?
    private(set) var supportsRoadFeel = false
    @ObservationIgnored let link: TrainerLink
    /// The riding rider's settings, where whether their power meter supplies power is kept.
    @ObservationIgnored private var preferences: UserDefaults = .standard
    @ObservationIgnored private var central: CBCentralManager?
    @ObservationIgnored private var peripherals: [UUID: CBPeripheral] = [:]
    /// The connected peripherals' roles, and each one's characteristics by UUID string once all its services are in.
    @ObservationIgnored private var roles: [UUID: TrainerDevice.Kind] = [:]
    @ObservationIgnored private var characteristics: [UUID: [String: CBCharacteristic]] = [:]
    @ObservationIgnored private var servicesLeft: [UUID: Int] = [:]
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var wantsScan = false
    /// What a resumed ride or a launch asked to get back, connected the moment each is in range.
    @ObservationIgnored private var wanted: [TrainerDevice] = []
    private(set) var connectedDevices: [TrainerDevice] = []
    @ObservationIgnored var onDeviceChange: ((TrainerDeviceChange) -> Void)?
    /// The Mac's settings, where its trainer is remembered for the next launch.
    @ObservationIgnored private let defaults: UserDefaults
    static let rememberedKey = "ZephyrTrainer"
    @ObservationIgnored private lazy var services = link.scanServices.map { CBUUID(string: $0) }

    init(usesPowerMeter: Bool = true, defaults: UserDefaults = .standard) {
        self.usesPowerMeter = usesPowerMeter
        link = TrainerLink(usesPowerMeter: usesPowerMeter)
        self.defaults = defaults
    }

    var linkNow: TimeInterval { ProcessInfo.processInfo.systemUptime }

    func setUsesPowerMeter(_ on: Bool) {
        usesPowerMeter = on
        preferences.set(on, forKey: ZephyrPreferences.Key.usesPowerMeter)
        link.command(["usesPowerMeter": on], now: linkNow)
        linkAdvanced()
    }

    func calibratePowerMeter() {
        link.command(["calibrate": true], now: linkNow)
        linkAdvanced()
    }

    func usePreferences(_ defaults: UserDefaults) {
        preferences = defaults
        usesPowerMeter = ZephyrPreferences.usesPowerMeter(in: defaults)
        link.command(["usesPowerMeter": usesPowerMeter], now: linkNow)
        linkAdvanced()
    }

    func startScan() {
        wantsScan = true
        if central == nil { central = CBCentralManager(delegate: self, queue: nil) }
        guard central?.state == .poweredOn else { return }
        state = .scanning
        central?.scanForPeripherals(withServices: services)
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
        if let old = connectedDevices.first(where: { $0.kind == device.kind && device.kind != .heartRate }), old.id != device.id {
            disconnect(old)
        }
        connectedDevices.removeAll { $0.kind == device.kind && device.kind != .heartRate }
        connectedDevices.append(device)
        roles[device.id] = device.kind
        if device.kind == .trainer || (device.kind == .powerMeter && !hasTrainer) { state = .connecting(device.name) }
        peripheral.delegate = self
        central?.connect(peripheral)
        startTicking()
    }

    private var hasTrainer: Bool { roles.values.contains(.trainer) }

    func disconnect() {
        defaults.removeObject(forKey: Self.rememberedKey)
        onDeviceChange?(.forgotten)
        peripherals.values.forEach { central?.cancelPeripheralConnection($0) }
        for kind in Set(roles.values) { link.disconnected(kind) }
        connectedDevices = []
        wanted = []
        roles = [:]
        characteristics = [:]
        connectedHeartRate = nil
        connectedPowerMeter = nil
        connectedCadence = nil
        ticker?.cancel()
        ticker = nil
        publish()
        state = .idle
    }

    func disconnect(_ device: TrainerDevice) {
        wanted.removeAll { $0.id == device.id }
        guard let peripheral = peripherals[device.id] else { return }
        central?.cancelPeripheralConnection(peripheral)
    }

    /// Makes the link's queued writes, each on its role's peripheral, then shows what the link reads now.
    func linkAdvanced() {
        while let write = link.nextWrite() {
            guard let id = roles.first(where: { $0.value == write.kind })?.key, let peripheral = peripherals[id],
                  let characteristic = characteristics[id]?[write.characteristic.uppercased()] else { continue }
            let type: CBCharacteristicWriteType = write.withoutResponse && characteristic.properties.contains(.writeWithoutResponse)
                ? .withoutResponse : .withResponse
            peripheral.writeValue(write.bytes, for: characteristic, type: type)
        }
        publish()
    }

    private func publish() {
        guard let status = link.status(now: linkNow) else { return }
        let fresh = TrainerMetrics(status)
        if fresh != metrics { metrics = fresh }
        if status.calibration != calibration { calibration = status.calibration }
        if status.supportsRoadFeel != supportsRoadFeel { supportsRoadFeel = status.supportsRoadFeel }
    }

    /// Once a second, so a sensor that goes quiet falls back to the next and power match resends, with nothing arriving.
    private func startTicking() {
        guard ticker == nil else { return }
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self else { return }
                self.link.refresh(now: self.linkNow)
                self.linkAdvanced()
            }
        }
    }

    fileprivate func handle(_ characteristic: CBCharacteristic, from peripheral: CBPeripheral) {
        guard let data = characteristic.value, let kind = roles[peripheral.identifier] else { return }
        link.notify(kind, characteristic: characteristic.uuid.uuidString, value: data, now: linkNow)
        linkAdvanced()
    }

    fileprivate func discoveredServices(on peripheral: CBPeripheral) {
        let services = peripheral.services ?? []
        servicesLeft[peripheral.identifier] = services.count
        characteristics[peripheral.identifier] = [:]
        services.forEach { peripheral.discoverCharacteristics(nil, for: $0) }
    }

    /// Every service's characteristics are in: the link hears of the device (an FTMS trainer is asked for control at
    /// once) and the characteristics it reads are subscribed to.
    fileprivate func discovered(_ service: CBService, on peripheral: CBPeripheral) {
        let id = peripheral.identifier
        for c in service.characteristics ?? [] { characteristics[id, default: [:]][c.uuid.uuidString.uppercased()] = c }
        servicesLeft[id, default: 1] -= 1
        guard servicesLeft[id] == 0, let kind = roles[id] else { return }
        let found = characteristics[id] ?? [:]
        let name = peripheral.name ?? connectedDevices.first { $0.id == id }?.name ?? "Trainer"
        link.connected(kind, name: name, characteristics: Array(found.keys))
        for uuid in link.notifications(kind) {
            if let c = found.first(where: { CBUUID(string: $0.key) == CBUUID(string: uuid) })?.value { peripheral.setNotifyValue(true, for: c) }
        }
        switch kind {
        case .trainer:
            state = .connected(name)
            if found.keys.contains(where: { CBUUID(string: $0) == CBUUID(string: "2A37") }) { connectedHeartRate = name }
        case .powerMeter:
            connectedPowerMeter = name
            if !hasTrainer { state = .connected(name) }
        case .cadence: connectedCadence = name
        case .heartRate: connectedHeartRate = name
        }
        if let device = connectedDevices.first(where: { $0.id == id }) {
            if device.kind == .trainer, let data = try? JSONEncoder().encode(device) { defaults.set(data, forKey: Self.rememberedKey) }
            onDeviceChange?(.connected(device))
        }
        linkAdvanced()
    }

    fileprivate func lost(_ peripheral: CBPeripheral) {
        let id = peripheral.identifier
        connectedDevices.removeAll { $0.id == id }
        characteristics[id] = nil
        guard let kind = roles.removeValue(forKey: id) else { return }
        link.disconnected(kind)
        switch kind {
        case .trainer:
            state = connectedPowerMeter.map { .connected($0) } ?? .idle
            if !roles.values.contains(.heartRate) { connectedHeartRate = nil }
        case .powerMeter:
            connectedPowerMeter = nil
            if !hasTrainer { state = .idle }
        case .cadence: connectedCadence = nil
        case .heartRate: connectedHeartRate = nil
        }
        publish()
    }
}

extension BluetoothTrainer: CBCentralManagerDelegate, CBPeripheralDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let on = central.state == .poweredOn
        Task { @MainActor in
            self.state = on ? (self.wantsScan ? .scanning : .idle) : .bluetoothOff
            if on, self.wantsScan { central.scanForPeripherals(withServices: self.services) }
            if on { self.connectWanted() }
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber
    ) {
        let uuids = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []).map(\.uuidString)
        let name = peripheral.name ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? "Unnamed"
        Task { @MainActor in
            let kind = TrainerLink.kind(advertising: uuids)
            self.peripherals[peripheral.identifier] = peripheral
            if let device = self.wanted.first(where: { $0.id == peripheral.identifier }) { self.connect(device) }
            guard !self.devices.contains(where: { $0.id == peripheral.identifier }) else { return }
            self.devices.append(TrainerDevice(id: peripheral.identifier, name: name, kind: kind))
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        // Every service: the NEO advertises FTMS and offers its FE-C road feel beside it.
        Task { @MainActor in peripheral.discoverServices(nil) }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in self.lost(peripheral) }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        Task { @MainActor in self.discoveredServices(on: peripheral) }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        Task { @MainActor in self.discovered(service, on: peripheral) }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        Task { @MainActor in self.handle(characteristic, from: peripheral) }
    }
}
