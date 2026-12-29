// Domain/BluetoothFan.swift
// Zephyr
//
// CoreBluetooth central for a KICKR Headwind. It advertises no services, so the scan is unfiltered and matches its
// name; commands and its state report are ZephyrKit's `Headwind`. The fan is the Mac's, remembered for the next launch.

import CoreBluetooth
import Foundation
import Observation
import ZephyrKit

@MainActor
@Observable
final class BluetoothFan: NSObject, FanControlling {
    private(set) var state: TrainerState = .idle
    private(set) var devices: [FanDevice] = []
    private(set) var percent: Int?
    @ObservationIgnored private var central: CBCentralManager?
    @ObservationIgnored private var peripherals: [UUID: CBPeripheral] = [:]
    @ObservationIgnored private var fan: CBPeripheral?
    @ObservationIgnored private var control: CBCharacteristic?
    /// The mode the fan last reported or acknowledged; a speed is only taken in manual.
    @ObservationIgnored private var mode: Headwind.Mode?
    /// The percent asked for, sent once the fan is in manual mode.
    @ObservationIgnored private var wanted: Int?
    @ObservationIgnored private var wantsScan = false
    @ObservationIgnored private var wantsRemembered = false
    @ObservationIgnored private let defaults: UserDefaults
    static let rememberedKey = "ZephyrFanID"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func startScan() {
        wantsScan = true
        if central == nil { central = CBCentralManager(delegate: self, queue: nil) }
        guard central?.state == .poweredOn else { return }
        if !isConnected { state = .scanning }
        central?.scanForPeripherals(withServices: nil)
    }

    func stopScan() {
        wantsScan = false
        central?.stopScan()
        if state == .scanning { state = .idle }
    }

    func reconnectRemembered() {
        guard defaults.string(forKey: Self.rememberedKey) != nil, fan == nil else { return }
        wantsRemembered = true
        if central == nil { central = CBCentralManager(delegate: self, queue: nil) } else { connectRemembered() }
    }

    private func connectRemembered() {
        guard wantsRemembered, central?.state == .poweredOn,
              let id = defaults.string(forKey: Self.rememberedKey).flatMap(UUID.init(uuidString:)),
              let peripheral = central?.retrievePeripherals(withIdentifiers: [id]).first else { return }
        wantsRemembered = false
        peripherals[id] = peripheral
        connect(FanDevice(id: id, name: peripheral.name ?? "Headwind"))
    }

    func connect(_ device: FanDevice) {
        guard let peripheral = peripherals[device.id] else { return }
        if let fan, fan != peripheral { central?.cancelPeripheralConnection(fan) }
        fan = peripheral
        state = .connecting(device.name)
        peripheral.delegate = self
        central?.connect(peripheral)
    }

    func disconnect() {
        if let fan {
            write(Headwind.commands(for: 0, from: mode))
            central?.cancelPeripheralConnection(fan)
        }
        defaults.removeObject(forKey: Self.rememberedKey)
        fan = nil
        control = nil
        mode = nil
        percent = nil
        state = .idle
    }

    func setPercent(_ percent: Int) {
        wanted = percent
        guard control != nil else { return }
        if percent > 0, mode != .manual {
            write([Headwind.mode(.manual)])
            // The acknowledgement normally sends the speed; this covers a fan that never sends one.
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(500))
                self?.sendWanted(force: false)
            }
        } else {
            sendWanted()
        }
    }

    private func sendWanted(force: Bool = true) {
        guard let wanted, control != nil, force || percent != wanted else { return }
        write(Headwind.commands(for: wanted, from: wanted == 0 ? mode : .manual))
        if wanted == 0 { mode = .off }
        percent = wanted
    }

    private func write(_ commands: [Data]) {
        guard let fan, let control else { return }
        let type: CBCharacteristicWriteType = control.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
        commands.forEach { fan.writeValue($0, for: control, type: type) }
    }

    fileprivate func found(_ peripheral: CBPeripheral, name: String) {
        peripherals[peripheral.identifier] = peripheral
        guard !devices.contains(where: { $0.id == peripheral.identifier }) else { return }
        devices.append(FanDevice(id: peripheral.identifier, name: name))
    }

    fileprivate func discovered(_ characteristic: CBCharacteristic, on peripheral: CBPeripheral) {
        guard peripheral == fan, characteristic.uuid == CBUUID(string: Headwind.characteristic) else { return }
        control = characteristic
        peripheral.setNotifyValue(true, for: characteristic)
        state = .connected(peripheral.name ?? "Headwind")
        defaults.set(peripheral.identifier.uuidString, forKey: Self.rememberedKey)
        if let wanted { setPercent(wanted) }
    }

    /// The fan's state report and its acknowledgements: `FE 04 01 <mode>` is a mode taken.
    fileprivate func received(_ data: Data) {
        let bytes = [UInt8](data)
        if bytes.count >= 4, bytes[0] == 0xFE, bytes[1] == 0x04, bytes[2] == 0x01 {
            mode = Headwind.Mode(rawValue: bytes[3])
            if mode == .manual { sendWanted() }
        } else if let report = Headwind.parseState(data) {
            mode = report.mode
            if percent == nil { percent = report.percent }
        }
    }

    fileprivate func lost(_ peripheral: CBPeripheral) {
        guard peripheral == fan else { return }
        control = nil
        mode = nil
        state = .connecting(peripheral.name ?? "Headwind")
        // Comes back by itself when the fan does, as a fan switched off at the wall and on again.
        central?.connect(peripheral)
    }
}

extension BluetoothFan: CBCentralManagerDelegate, CBPeripheralDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let on = central.state == .poweredOn
        Task { @MainActor in
            guard on else { return self.state = .bluetoothOff }
            if case .bluetoothOff = self.state { self.state = .idle }
            if self.wantsScan { self.startScan() }
            self.connectRemembered()
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber
    ) {
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name
        guard Headwind.isHeadwind(named: name), let name else { return }
        Task { @MainActor in self.found(peripheral, name: name) }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        Task { @MainActor in peripheral.discoverServices([CBUUID(string: Headwind.service)]) }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in self.lost(peripheral) }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        Task { @MainActor in
            peripheral.services?.forEach { peripheral.discoverCharacteristics([CBUUID(string: Headwind.characteristic)], for: $0) }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        Task { @MainActor in service.characteristics?.forEach { self.discovered($0, on: peripheral) } }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        let value = characteristic.value
        Task { @MainActor in value.map(self.received) }
    }
}
