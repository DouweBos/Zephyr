// Ride/Remote/RideRemoteHost.swift
// Zephyr
//
// The Mac's side of the iPhone companion: while Zephyr is open, awake and signed in it advertises itself on the local
// network, says hello, sends each connected phone the ride's road and workout once and its numbers twice a second (or
// idle), runs the commands they send back and carries the assistant for the rider's own phone.

import Foundation
import Network
import Observation
import ZephyrKit

@MainActor
@Observable
final class RideRemoteHost {
    private(set) var phones = 0
    @ObservationIgnored private var listener: NWListener?
    @ObservationIgnored private var links: [ObjectIdentifier: Link] = [:]
    @ObservationIgnored private var ticker: Task<Void, Never>?
    /// What to send, and what to do with a command; set by the app session.
    @ObservationIgnored var status: () -> RideRemoteMessage = { .idle }
    @ObservationIgnored var perform: (RideRemoteCommand) -> Void = { _ in }
    @ObservationIgnored var setup: () -> RideRemoteSetup? = { nil }
    /// The riding rider's account: a phone signed in to another only watches.
    @ObservationIgnored var riderID: () -> String? = { nil }
    /// The Mac's assistant for a phone signed in as its rider, told each tick and when a phone goes.
    @ObservationIgnored var assistant: (AssistantRemoteRequest, ObjectIdentifier) -> Void = { _, _ in }
    @ObservationIgnored var onTick: () -> Void = {}
    /// The rider's phone's Live Activity token and when it was last pushed, for while its link is down.
    @ObservationIgnored var activityToken: String?
    @ObservationIgnored var companionPush = CompanionPushSchedule()
    @ObservationIgnored var phoneLeft: (ObjectIdentifier) -> Void = { _ in }

    private struct Link {
        let connection: NWConnection
        var deframer = RideRemoteCodec.Deframer()
        /// The setup this phone has, so it's sent again only when it changes.
        var setupKey: String?
        /// The account the phone said hello from.
        var accountID: String?
        /// When it connected: the first in drives the ride, later ones watch.
        let order: Int
    }
    @ObservationIgnored private var connections = 0

    var isRunning: Bool { listener != nil }

    func start() {
        guard listener == nil, let listener = try? NWListener(using: .tcp) else { return }
        // No name: Bonjour advertises the Mac's own.
        listener.service = NWListener.Service(type: RideRemoteCodec.serviceType)
        listener.newConnectionHandler = { [weak self] connection in
            MainActor.assumeIsolated { self?.accept(connection) }
        }
        // A failed listener (the network changed) is replaced, so phones can find the Mac again.
        listener.stateUpdateHandler = { [weak self] state in
            guard case .failed = state else { return }
            MainActor.assumeIsolated {
                self?.stop()
                self?.start()
            }
        }
        listener.start(queue: .main)
        self.listener = listener
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                self?.broadcast()
            }
        }
    }

    func stop() {
        ticker?.cancel()
        ticker = nil
        listener?.cancel()
        listener = nil
        // Saying the ride closed lets a phone close its companion now rather than wait out a dropped link.
        let idle = try? RideRemoteCodec.frame(.idle)
        for link in links.values {
            let connection = link.connection
            connection.stateUpdateHandler = nil
            connection.send(content: idle, completion: .contentProcessed { _ in connection.cancel() })
        }
        links.keys.forEach(phoneLeft)
        links = [:]
        phones = 0
    }

    private func accept(_ connection: NWConnection) {
        let id = ObjectIdentifier(connection)
        connections += 1
        links[id] = Link(connection: connection, order: connections)
        phones = links.count
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled: MainActor.assumeIsolated { self?.drop(id) }
            default: break
            }
        }
        connection.start(queue: .main)
        receive(on: connection)
        send(.hello(RideRemoteHello()), to: connection)
        send(status(), to: id)
    }

    private func receive(on connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { [weak self] data, _, isComplete, error in
            MainActor.assumeIsolated {
                guard let self else { return }
                let id = ObjectIdentifier(connection)
                if let data, !data.isEmpty, var link = self.links[id] {
                    let messages = try? link.deframer.push(data)
                    self.links[id] = link
                    guard let messages else { return self.drop(id) }
                    for message in messages { self.handle(message, from: id) }
                    if !messages.isEmpty { self.broadcast() }
                }
                if isComplete || error != nil { self.drop(id) } else { self.receive(on: connection) }
            }
        }
    }

    private func handle(_ message: RideRemoteMessage, from id: ObjectIdentifier) {
        switch message {
        case .hello(let hello):
            links[id]?.accountID = hello.accountID
            // Only the rider's own phone's lock screen is kept current through the Worker.
            if let token = hello.activityToken, AssistantRemoteAccess.allows(phone: hello.accountID, rider: riderID()) {
                activityToken = token
                companionPush.reset()
            }
        case .command(let command):
            guard controller == id else { return }
            perform(command)
        case .assistantRequest(let request):
            guard AssistantRemoteAccess.allows(phone: links[id]?.accountID, rider: riderID()) else {
                return sendAssistant(.state(.otherRider), to: id)
            }
            assistant(request, id)
        default: break
        }
    }

    private func drop(_ id: ObjectIdentifier) {
        links[id]?.connection.cancel()
        links[id] = nil
        phones = links.count
        phoneLeft(id)
    }

    func sendAssistant(_ event: AssistantRemoteEvent, to id: ObjectIdentifier) {
        guard let link = links[id] else { return }
        send(.assistantEvent(event), to: link.connection)
    }

    /// The phone driving the ride; every other one is sent its status view-only.
    private var controller: ObjectIdentifier? {
        RideRemoteAccess.controller(among: links.map { (id: $0.key, order: $0.value.order, account: $0.value.accountID) },
                                    rider: riderID())
    }

    private func broadcast() {
        let message = status()
        for id in links.keys { send(message, to: id) }
        onTick()
    }

    private func send(_ message: RideRemoteMessage, to id: ObjectIdentifier) {
        guard var link = links[id] else { return }
        var message = message
        if case .status(var status) = message {
            status.viewOnly = controller != id
            message = .status(status)
        }
        for out in Self.outgoing(message, phoneHas: &link.setupKey, setup: setup) { send(out, to: link.connection) }
        links[id] = link
    }

    /// What a phone is sent for `message`: a status goes after the setup it belongs to whenever the phone's is out of
    /// date, so the road and workout cross once rather than twice a second.
    static func outgoing(_ message: RideRemoteMessage, phoneHas key: inout String?,
                         setup: () -> RideRemoteSetup?) -> [RideRemoteMessage] {
        if case .status(let status) = message, status.setupKey != key, let setup = setup() {
            key = status.setupKey
            return [.setup(setup), message]
        }
        if message == .idle { key = nil }
        return [message]
    }

    private func send(_ message: RideRemoteMessage, to connection: NWConnection) {
        guard let data = try? RideRemoteCodec.frame(message) else { return }
        connection.send(content: data, completion: .idempotent)
    }
}
