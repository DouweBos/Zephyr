// Ride/Remote/RideRemoteClient.swift
// Zephyr
//
// The iPhone's side of the companion: finds a Mac running Zephyr Ride on the local network, keeps the road it sends
// once and the latest numbers, and sends back what the rider taps.

import Foundation
import Network
import Observation
import ZephyrKit

@MainActor
@Observable
final class RideRemoteClient {
    /// The Mac's ride, while one is open; nil when there's no Mac or it has no ride.
    private(set) var status: RideRemoteStatus?
    private(set) var macName: String?
    /// The ride's road rebuilt here, with its workout and partners; nil until the Mac sends it.
    private(set) var course: RideRemoteCourse?
    /// The protocol the Mac said hello with; nil from a Mac that hasn't said.
    private(set) var macVersion: Int?
    /// Told when the Mac opens a ride (its id) or closes it (nil).
    @ObservationIgnored var rideChanged: (String?) -> Void = { _ in }
    @ObservationIgnored private var browser: NWBrowser?
    @ObservationIgnored private var connection: NWConnection?
    @ObservationIgnored private var deframer = RideRemoteCodec.Deframer()

    var isConnected: Bool { connection != nil }
    var isIncompatible: Bool { macVersion.map { $0 != RideRemoteCodec.version } ?? false }

    func start() {
        guard browser == nil else { return }
        let browser = NWBrowser(for: .bonjour(type: RideRemoteCodec.serviceType, domain: nil), using: .tcp)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let endpoint = results.first?.endpoint
            MainActor.assumeIsolated { self?.found(endpoint) }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    func stop() {
        browser?.cancel()
        browser = nil
        disconnect()
    }

    func send(_ command: RideRemoteCommand) {
        guard let connection, let data = try? RideRemoteCodec.frame(.command(command)) else { return }
        connection.send(content: data, completion: .idempotent)
    }

    /// Fed by the connection, and by previews and tests.
    func receive(_ message: RideRemoteMessage) {
        let rideBefore = status?.rideID
        switch message {
        case .status(let status): self.status = status
        case .idle:
            status = nil
            course = nil
        case .hello(let hello): macVersion = hello.version
        case .setup(let setup): course = setup.course()
        case .command: break
        }
        if status?.rideID != rideBefore { rideChanged(status?.rideID) }
    }

    private func found(_ endpoint: NWEndpoint?) {
        guard let endpoint else { return disconnect() }
        guard connection == nil else { return }
        if case .service(let name, _, _, _) = endpoint { macName = name }
        let connection = NWConnection(to: endpoint, using: .tcp)
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled: MainActor.assumeIsolated { self?.disconnect() }
            default: break
            }
        }
        connection.start(queue: .main)
        self.connection = connection
        deframer = RideRemoteCodec.Deframer()
        if let hello = try? RideRemoteCodec.frame(.hello(RideRemoteHello())) { connection.send(content: hello, completion: .idempotent) }
        read(connection)
    }

    private func read(_ connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            MainActor.assumeIsolated {
                guard let self, self.connection === connection else { return }
                if let data, !data.isEmpty {
                    guard let messages = try? self.deframer.push(data) else { return self.disconnect() }
                    messages.forEach(self.receive)
                }
                if isComplete || error != nil { self.disconnect() } else { self.read(connection) }
            }
        }
    }

    private func disconnect() {
        connection?.cancel()
        connection = nil
        let hadRide = status?.rideID != nil
        status = nil
        course = nil
        macVersion = nil
        if hadRide { rideChanged(nil) }
    }
}
