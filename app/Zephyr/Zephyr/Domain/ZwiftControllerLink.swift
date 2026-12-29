// Domain/ZwiftControllerLink.swift
// Zephyr
//
// Zwift Click and Zwift Play over Bluetooth, best effort and for interoperability only: the plain "RideOn" handshake the
// community documented, then button notifications read by ZephyrKit's `ZwiftController`, and a Play's buzz on a gear
// change. No Zwift code or assets.

import CoreBluetooth
import Foundation
import Observation
import ZephyrKit

@MainActor
@Observable
final class ZwiftControllerLink: NSObject {
    enum State: Equatable { case idle, searching, bluetoothOff }

    private(set) var state: State = .idle
    /// Controllers that answered the handshake, by name.
    private(set) var connected: [String] = []
    @ObservationIgnored var pressed: (ControllerButton) -> Void = { _ in }
    @ObservationIgnored private var central: CBCentralManager?
    @ObservationIgnored private var peripherals: [UUID: CBPeripheral] = [:]
    @ObservationIgnored private var kinds: [UUID: ZwiftController.Kind] = [:]
    @ObservationIgnored private var presses: [UUID: ButtonPresses] = [:]
    @ObservationIgnored private var wantsSearch = false
    /// Each Play side's control point, once it answered the handshake: where its buzz is written.
    @ObservationIgnored private var controlPoints: [UUID: CBCharacteristic] = [:]
    @ObservationIgnored private var pendingControlPoints: [UUID: CBCharacteristic] = [:]
    /// Every gear-change buzz asked for, up or down, for tests; written only with a Play connected.
    @ObservationIgnored private(set) var buzzes: [Bool] = []

    private static let service = CBUUID(string: ZwiftController.service)

    func search() {
        wantsSearch = true
        if central == nil { central = CBCentralManager(delegate: self, queue: nil) }
        guard central?.state == .poweredOn else { return }
        state = .searching
        central?.scanForPeripherals(withServices: [Self.service])
    }

    func stopSearching() {
        wantsSearch = false
        central?.stopScan()
        if state == .searching { state = .idle }
    }

    func disconnect() {
        peripherals.values.forEach { central?.cancelPeripheralConnection($0) }
        peripherals = [:]
        controlPoints = [:]
        connected = []
    }

    /// A gear changed: the Play side that shifts that way buzzes (right harder, left easier), or the other if it's alone.
    func buzz(up: Bool) {
        buzzes = Array((buzzes + [up]).suffix(20))
        let plays = controlPoints.keys.filter { kinds[$0] == .playLeft || kinds[$0] == .playRight }
        let side: ZwiftController.Kind = up ? .playRight : .playLeft
        guard let id = plays.first(where: { kinds[$0] == side }) ?? plays.first,
              let peripheral = peripherals[id], let characteristic = controlPoints[id] else { return }
        let type: CBCharacteristicWriteType = characteristic.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
        peripheral.writeValue(ZwiftController.vibrate(), for: characteristic, type: type)
    }

    fileprivate func found(_ peripheral: CBPeripheral, kind: ZwiftController.Kind) {
        guard peripherals[peripheral.identifier] == nil else { return }
        peripherals[peripheral.identifier] = peripheral
        kinds[peripheral.identifier] = kind
        peripheral.delegate = self
        central?.connect(peripheral)
    }

    fileprivate func discovered(_ characteristic: CBCharacteristic, on peripheral: CBPeripheral) {
        switch characteristic.uuid.uuidString {
        case ZwiftController.measurement, ZwiftController.response:
            peripheral.setNotifyValue(true, for: characteristic)
        case ZwiftController.controlPoint:
            pendingControlPoints[peripheral.identifier] = characteristic
            let type: CBCharacteristicWriteType = characteristic.properties.contains(.write) ? .withResponse : .withoutResponse
            peripheral.writeValue(ZwiftController.handshake, for: characteristic, type: type)
        default:
            break
        }
    }

    fileprivate func received(_ data: Data, on characteristic: CBCharacteristic, from peripheral: CBPeripheral) {
        let id = peripheral.identifier
        if characteristic.uuid.uuidString == ZwiftController.response, ZwiftController.isHandshakeReply(data) {
            let name = kinds[id]?.name ?? peripheral.name ?? "Zwift controller"
            if !connected.contains(name) { connected.append(name) }
            controlPoints[id] = pendingControlPoints[id]
            return
        }
        guard case .buttons(let held) = ZwiftController.parse(data) else { return }
        var state = presses[id, default: ButtonPresses()]
        let down = state.update(held: held)
        presses[id] = state
        down.forEach(pressed)
    }

    fileprivate func lost(_ peripheral: CBPeripheral) {
        let id = peripheral.identifier
        if let name = kinds[id]?.name { connected.removeAll { $0 == name } }
        peripherals[id] = nil
        presses[id] = nil
        controlPoints[id] = nil
        pendingControlPoints[id] = nil
    }
}

extension ZwiftControllerLink: CBCentralManagerDelegate, CBPeripheralDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let on = central.state == .poweredOn
        Task { @MainActor in
            if !on {
                self.state = .bluetoothOff
            } else if self.wantsSearch {
                self.search()
            } else {
                self.state = .idle
            }
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber
    ) {
        let data = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data
        // The service alone is enough; the manufacturer data says which controller it is.
        let kind = data.flatMap(ZwiftController.kind(manufacturerData:)) ?? .click
        Task { @MainActor in self.found(peripheral, kind: kind) }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        Task { @MainActor in peripheral.discoverServices([Self.service]) }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in self.lost(peripheral) }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        Task { @MainActor in peripheral.services?.forEach { peripheral.discoverCharacteristics(nil, for: $0) } }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        Task { @MainActor in service.characteristics?.forEach { self.discovered($0, on: peripheral) } }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let data = characteristic.value else { return }
        Task { @MainActor in self.received(data, on: characteristic, from: peripheral) }
    }
}
