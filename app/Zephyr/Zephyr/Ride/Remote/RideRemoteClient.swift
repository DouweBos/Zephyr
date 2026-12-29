// Ride/Remote/RideRemoteClient.swift
// Zephyr
//
// The iPhone's side of the companion: finds a Mac running Zephyr Ride on the local network, keeps the road it sends
// once and the latest numbers, and sends back what the rider taps. A dropped link or a trip to the background holds the
// ride for a few seconds while it reconnects, so the companion doesn't close under the rider.

import Foundation
import Network
import Observation
import ZephyrKit

@MainActor
@Observable
final class RideRemoteClient {
    /// The Mac's ride, while one is open; nil when there's no Mac or it has no ride.
    private(set) var status: RideRemoteStatus? {
        didSet { if status != oldValue { statusChanged(status) } }
    }
    private(set) var macName: String?
    /// The ride's road rebuilt here, with its workout and partners; nil until the Mac sends it.
    private(set) var course: RideRemoteCourse?
    /// The protocol the Mac said hello with; nil from a Mac that hasn't said.
    private(set) var macVersion: Int?
    /// Whether the Mac's messages are arriving; false while a held ride waits for the link to come back.
    private(set) var isLive = false
    /// The Mac's assistant, reached over this link.
    let assistant = PhoneAssistant()
    /// Told when the Mac opens a ride (its id) or closes it (nil), and of every new status.
    @ObservationIgnored var rideChanged: (String?) -> Void = { _ in }
    @ObservationIgnored var statusChanged: (RideRemoteStatus?) -> Void = { _ in }
    /// The phone's account, said in hello so a Mac riding someone else's ride lets this phone only watch.
    @ObservationIgnored var accountID: () -> String? = { nil }
    /// The companion's Live Activity push token, said in hello (again once iOS issues it) so the Mac can push it.
    @ObservationIgnored var activityToken: String? {
        didSet { if activityToken != oldValue, let connection { sayHello(on: connection) } }
    }
    /// How long a ride is held after the link drops before the companion lets it go.
    @ObservationIgnored var grace: Duration = .seconds(6)
    /// Waits out the grace and the retry; tests pass their own so the hold ends when they say, not on a busy clock.
    @ObservationIgnored var wait: @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) }
    @ObservationIgnored private var browser: NWBrowser?
    @ObservationIgnored private var endpoints: [NWEndpoint] = []
    @ObservationIgnored private var attempt = 0
    @ObservationIgnored private var connection: NWConnection?
    @ObservationIgnored private var deframer = RideRemoteCodec.Deframer()
    @ObservationIgnored private(set) var holding: Task<Void, Never>?
    @ObservationIgnored private var retrying: Task<Void, Never>?

    init() {
        assistant.send = { [weak self] request in self?.sendAssistant(request) }
    }

    var isConnected: Bool { connection != nil }
    /// The Mac's rider is someone other than this phone's account: the companion shows the ride but can't drive it.
    var isWatchOnly: Bool { !RideRemoteAccess.allowsControl(phone: accountID(), rider: status?.riderID) || status?.viewOnly == true }
    var isIncompatible: Bool { macVersion.map { $0 != RideRemoteCodec.version } ?? false }
    /// A ride shown from before the link dropped, waiting for it to come back.
    var isReconnecting: Bool { status != nil && !isLive }

    func start() {
        guard browser == nil else { return }
        let browser = NWBrowser(for: .bonjour(type: RideRemoteCodec.serviceType, domain: nil), using: .tcp)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let endpoints = results.map(\.endpoint)
            MainActor.assumeIsolated { self?.found(endpoints) }
        }
        browser.start(queue: .main)
        self.browser = browser
        if status != nil { hold() }
    }

    /// Off to the background: the link goes, the ride stays on screen until the phone is back and has caught up.
    func suspend() {
        browser?.cancel()
        browser = nil
        endpoints = []
        holding?.cancel()
        retrying?.cancel()
        closeConnection()
    }

    func stop() {
        suspend()
        release()
    }

    func send(_ command: RideRemoteCommand) {
        guard let connection, let data = try? RideRemoteCodec.frame(.command(command)) else { return }
        connection.send(content: data, completion: .idempotent)
    }

    private func sendAssistant(_ request: AssistantRemoteRequest) {
        guard let connection, let data = try? RideRemoteCodec.frame(.assistantRequest(request)) else { return }
        connection.send(content: data, completion: .idempotent)
    }

    /// Fed by the connection, and by previews and tests.
    func receive(_ message: RideRemoteMessage) {
        let rideBefore = status?.rideID
        isLive = true
        holding?.cancel()
        switch message {
        case .status(let status): self.status = status
        case .idle:
            status = nil
            course = nil
        case .hello(let hello):
            macVersion = hello.version
            assistant.macFound(named: macName)
        case .setup(let setup): course = setup.course()
        case .assistantEvent(let event): assistant.receive(event)
        case .command, .assistantRequest: break
        }
        if status?.rideID != rideBefore { rideChanged(status?.rideID) }
    }

    /// The link went without the Mac saying its ride closed: hold the ride a moment and look for the Mac again.
    func linkLost() {
        closeConnection()
        if status != nil { hold() }
        retrying?.cancel()
        retrying = Task { [weak self, wait] in
            await wait(.seconds(1))
            guard let self, !Task.isCancelled, self.browser != nil else { return }
            self.attempt += 1
            self.connectIfNeeded()
        }
    }

    private func hold() {
        holding?.cancel()
        holding = Task { [weak self, grace, wait] in
            await wait(grace)
            guard let self, !Task.isCancelled, !self.isLive else { return }
            self.release()
        }
    }

    /// Lets the held ride go: the companion and its banner close.
    func release() {
        let hadRide = status?.rideID != nil
        status = nil
        course = nil
        macVersion = nil
        isLive = false
        if hadRide { rideChanged(nil) }
    }

    private func found(_ endpoints: [NWEndpoint]) {
        self.endpoints = endpoints
        attempt = 0
        if endpoints.isEmpty, connection != nil { return linkLost() }
        connectIfNeeded()
    }

    private func connectIfNeeded() {
        guard connection == nil, !endpoints.isEmpty else { return }
        // A Mac shows up once per interface; a failed one moves on to the next.
        let endpoint = endpoints[attempt % endpoints.count]
        if case .service(let name, _, _, _) = endpoint { macName = name }
        let connection = NWConnection(to: endpoint, using: .tcp)
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            switch state {
            case .failed, .cancelled:
                MainActor.assumeIsolated {
                    guard let self, let connection, self.connection === connection else { return }
                    self.linkLost()
                }
            default: break
            }
        }
        connection.start(queue: .main)
        self.connection = connection
        deframer = RideRemoteCodec.Deframer()
        sayHello(on: connection)
        read(connection)
    }

    private func sayHello(on connection: NWConnection) {
        guard let hello = try? RideRemoteCodec.frame(.hello(RideRemoteHello(accountID: accountID(), activityToken: activityToken))) else { return }
        connection.send(content: hello, completion: .idempotent)
    }

    private func read(_ connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            MainActor.assumeIsolated {
                guard let self, self.connection === connection else { return }
                if let data, !data.isEmpty {
                    guard let messages = try? self.deframer.push(data) else { return self.linkLost() }
                    messages.forEach(self.receive)
                }
                if isComplete || error != nil { self.linkLost() } else { self.read(connection) }
            }
        }
    }

    private func closeConnection() {
        let connection = self.connection
        self.connection = nil
        connection?.cancel()
        isLive = false
        assistant.macLost()
    }
}
