// Remote/EdgeRemote.swift
// Zephyr
//
// The Mac as a Bluetooth peripheral the Garmin Edge connects to, speaking Freewheel's framed text protocol.

#if os(macOS)
import CoreBluetooth
import Foundation
import Observation
import ZephyrKit

@MainActor
@Observable
final class EdgeRemote: NSObject {
    enum State: Equatable { case off, bluetoothOff, unauthorized, advertising, connected }

    private(set) var state: State = .off
    private(set) var lastMessage: Date?
    var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey)
            if isEnabled { start() } else { stop() }
        }
    }
    @ObservationIgnored private(set) var hub: RemoteHub!
    @ObservationIgnored private var manager: CBPeripheralManager?
    @ObservationIgnored private var rx: CBMutableCharacteristic?
    @ObservationIgnored private var reader = RemoteFrameReader()
    @ObservationIgnored private var outbox: [Data] = []
    @ObservationIgnored private var ticker: Task<Void, Never>?

    private static let enabledKey = "ZephyrEdgeRemoteEnabled"

    /// `app` is whichever rider's session rides now, so the Edge follows a switch.
    init(app: @escaping () -> AppSession?) {
        isEnabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        super.init()
        hub = RemoteHub(pages: [
            WorkoutPage(app: app), ZwiftPage(), MusicPage(), AppleTVPage(), SwapPage(app: app)
        ]) { [weak self] message in self?.send(message) }
        if isEnabled && !LaunchOptions.isSandboxed { start() }
    }

    var pages: [any RemotePage] { hub.pages }

    private func start() {
        guard manager == nil else { return }
        manager = CBPeripheralManager(delegate: self, queue: nil)
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                await self?.hub.tick()
            }
        }
    }

    private func stop() {
        ticker?.cancel()
        manager?.stopAdvertising()
        manager?.removeAllServices()
        manager = nil
        rx = nil
        outbox.removeAll()
        hub.disconnected()
        state = .off
    }

    private func publish() {
        guard let manager else { return }
        let rx = CBMutableCharacteristic(type: CBUUID(string: RemoteProtocol.rxUUID), properties: [.read, .notify],
                                         value: nil, permissions: [.readable])
        let tx = CBMutableCharacteristic(type: CBUUID(string: RemoteProtocol.txUUID), properties: [.write, .writeWithoutResponse],
                                         value: nil, permissions: [.writeable])
        let service = CBMutableService(type: CBUUID(string: RemoteProtocol.serviceUUID), primary: true)
        service.characteristics = [rx, tx]
        self.rx = rx
        manager.removeAllServices()
        manager.add(service)
    }

    private func send(_ message: String) {
        outbox += RemoteProtocol.frames(for: message)
        pump()
    }

    /// CoreBluetooth refuses notifications when its queue is full; the rest go out when it says it's ready.
    private func pump() {
        guard let manager, let rx else { return }
        while let frame = outbox.first {
            guard manager.updateValue(frame, for: rx, onSubscribedCentrals: nil) else { return }
            outbox.removeFirst()
        }
    }

    private func received(_ frame: Data) {
        guard let message = reader.receive(frame) else { return }
        lastMessage = .now
        if message == "H" { state = .connected }
        Task { await hub.receive(message) }
    }
}

extension EdgeRemote: CBPeripheralManagerDelegate {
    nonisolated func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        let value = peripheral.state
        Task { @MainActor in
            switch value {
            case .poweredOn: self.publish()
            case .unauthorized: self.state = .unauthorized
            default: self.state = .bluetoothOff
            }
        }
    }

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        guard error == nil else { return }
        peripheral.startAdvertising([
            CBAdvertisementDataLocalNameKey: "Zephyr",
            CBAdvertisementDataServiceUUIDsKey: [CBUUID(string: RemoteProtocol.serviceUUID)]
        ])
        Task { @MainActor in self.state = .advertising }
    }

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral,
                                       didUnsubscribeFrom characteristic: CBCharacteristic) {
        Task { @MainActor in
            self.hub.disconnected()
            self.outbox.removeAll()
            if self.state == .connected { self.state = .advertising }
        }
    }

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        let frames = requests.compactMap(\.value)
        for request in requests { peripheral.respond(to: request, withResult: .success) }
        Task { @MainActor in frames.forEach(self.received) }
    }

    nonisolated func peripheralManagerIsReady(toUpdateSubscribers peripheral: CBPeripheralManager) {
        Task { @MainActor in self.pump() }
    }
}
#endif
