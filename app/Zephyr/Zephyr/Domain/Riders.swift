// Domain/Riders.swift
// Zephyr
//
// Several riders on one Mac: who is signed in here, who rides now, and that rider's session. Switching builds the
// next rider's session over their own storage, so every store changes with the rider; the trainer stays.

import Foundation
import Observation
import ZephyrKit

@MainActor
@Observable
final class Riders {
    private(set) var session: AppSession
    private(set) var roster: RiderRoster
    /// "Who's riding?" covers the window at launch while more than one rider is signed in.
    var showsPicker: Bool
    /// The riders with a session on this Mac now, read from sign-in after each change.
    private(set) var signedInIDs: Set<String> = []
    @ObservationIgnored let device: SharedDevice
    /// The iPhone is one person's: signing in there replaces the rider rather than adding one.
    @ObservationIgnored let allowsSeveral: Bool
    @ObservationIgnored private let makeSession: (Rider?) -> AppSession
    @ObservationIgnored private let storage: (Rider) -> RiderStorage
    /// Where the roster is kept; nil (the mock) keeps it for the run.
    @ObservationIgnored private let rosterDefaults: UserDefaults?
    @ObservationIgnored private var launched = false

    static let rosterKey = "ZephyrRiders"

    init(device: SharedDevice, requested: String? = nil, allowsSeveral: Bool, rosterDefaults: UserDefaults?,
         storage: @escaping (Rider) -> RiderStorage, makeSession: @escaping (Rider?) -> AppSession) {
        self.device = device
        self.allowsSeveral = allowsSeveral
        self.rosterDefaults = rosterDefaults
        self.storage = storage
        self.makeSession = makeSession
        var roster = rosterDefaults?.data(forKey: Self.rosterKey)
            .flatMap { try? JSONDecoder().decode(RiderRoster.self, from: $0) } ?? RiderRoster()
        // The mock (and a Mac whose roster went) starts from the accounts signed in now.
        roster.reconcile(with: device.auth.accounts)
        let named = requested.flatMap { name in
            roster.riders.first { $0.id == name || $0.profile.firstName?.lowercased() == name || $0.profile.email == name }
        }
        let first = roster.launchRider(requested: named?.id)
        showsPicker = allowsSeveral && roster.asksAtLaunch(requested: named?.id)
        roster.activate(first?.id)
        self.roster = roster
        session = makeSession(first)
        wire(session)
        save()
        refreshSignedIn()
    }

    static func live() -> Riders {
        let device = SharedDevice.live()
        return Riders(device: device, allowsSeveral: allowsSeveralOnThisDevice, rosterDefaults: .standard,
                      storage: RiderStorage.live) { AppSession.live(rider: $0, device: device) }
    }

    /// `-ZephyrRiders <n>` fixture riders signed in, `-ZephyrRider <name>` to start as one of them.
    static func mock(device: SharedDevice? = nil, requested: String? = LaunchOptions.rider) -> Riders {
        let device = device ?? .mock(checkpointFolder: LaunchOptions.checkpointFolder)
        // Each run starts the fixture riders' settings afresh.
        for account in MockAccountAuth.fixtures {
            RiderStorage.mock(Rider(id: account.id, profile: account.profile)).remove()
        }
        return Riders(device: device, requested: requested, allowsSeveral: true, rosterDefaults: nil,
                      storage: { RiderStorage.mock($0) }, makeSession: { AppSession.mock(rider: $0, device: device) })
    }

    static var allowsSeveralOnThisDevice: Bool {
        #if os(macOS)
        true
        #else
        false
        #endif
    }

    var riders: [Rider] { roster.riders }
    var active: Rider? { session.rider }
    var isRiding: Bool { session.ride != nil || session.zephyrRide != nil }

    /// Signed in now; a rider whose session went (or gave way, with Clerk in single-session mode) signs in again.
    func isSignedIn(_ rider: Rider) -> Bool { signedInIDs.contains(rider.id) }

    private func refreshSignedIn() { signedInIDs = Set(device.auth.accounts.map(\.id)) }

    /// Before "Who's riding?" can say who needs to sign in again, sign-in has to have loaded.
    func prepare() async {
        await session.account.load()
        roster.reconcile(with: device.auth.accounts)
        refreshSignedIn()
    }

    // MARK: - Lifecycle

    /// Runs the session's start; the first one also runs the launch flags and adopts an account signed in before
    /// riders were kept (or on another build) as this Mac's first rider.
    func startSession() async {
        let current = session
        let launch = !launched
        launched = true
        await current.start(launch: launch)
        guard current === session else { return }
        roster.reconcile(with: device.auth.accounts)
        refreshSignedIn()
        save()
        if session.rider == nil, let id = device.auth.accountID, let rider = roster.rider(id) { await switchTo(rider) }
    }

    // MARK: - Switching

    /// From the picker: whoever was picked rides, the picker goes; `startWithoutAsking` opens as them from then on.
    func choose(_ rider: Rider, startWithoutAsking: Bool = false) async {
        showsPicker = false
        roster.startWithoutAsking(as: startWithoutAsking ? rider.id : nil)
        save()
        if rider.id != session.rider?.id { await switchTo(rider) }
    }

    /// Never mid-ride: the ride, its checkpoint and its sensors belong to the rider on the bike.
    @discardableResult
    func switchTo(_ rider: Rider) async -> Bool {
        guard rider.id != session.rider?.id else { return true }
        guard !isRiding else {
            session.show("Finish your ride before switching riders.")
            return false
        }
        if isSignedIn(rider) { try? await device.auth.switchAccount(to: rider.id) }
        roster.activate(rider.id)
        save()
        replaceSession(with: rider)
        return true
    }

    /// Opens sign-in to add another rider; once they're in, Zephyr switches to them.
    func addRider() {
        guard !isRiding else { return session.show("Finish your ride before adding a rider.") }
        // From the picker nobody has been chosen yet, so no rider's screens show behind the sign-in.
        if showsPicker {
            roster.activate(nil)
            save()
            replaceSession(with: nil)
        }
        showsPicker = false
        session.addingRider = true
        session.showsSignIn = true
    }

    var startsWithoutAsking: Rider? { roster.startsAs }

    /// From the switcher: Who's riding? asks at launch again.
    func askAtLaunch() {
        roster.startWithoutAsking(as: nil)
        save()
    }

    func showPicker() {
        guard !isRiding else { return session.show("Finish your ride before switching riders.") }
        showsPicker = true
    }

    /// Signs the rider out of this Mac and removes everything of theirs from it; the next rider (or the picker) follows.
    func signOut(_ rider: Rider) async {
        let wasActive = rider.id == session.rider?.id
        guard !(wasActive && isRiding) else { return session.show("Finish your ride before signing out.") }
        try? await device.auth.signOut(accountID: rider.id)
        storage(rider).remove()
        device.mockRiders[rider.id] = nil
        roster.remove(rider.id)
        guard wasActive else { return save() }
        let next = roster.lastRider
        if let next, isSignedIn(next) { try? await device.auth.switchAccount(to: next.id) }
        roster.activate(next?.id)
        save()
        showsPicker = allowsSeveral && roster.riders.count > 1
        replaceSession(with: next, keepSensors: false)
    }

    /// A sign-in left another account active: a rider added (or, on iPhone, the one rider replaced).
    private func accountSignedIn(_ id: String) async {
        guard let account = device.auth.accounts.first(where: { $0.id == id }) else { return }
        if !allowsSeveral, let previous = session.rider, previous.id != id {
            storage(previous).remove()
            roster.remove(previous.id)
        }
        roster.add(account)
        save()
        if let rider = roster.rider(id) { await switchTo(rider) }
    }

    /// `keepSensors` is false when the outgoing rider signed out: nothing of theirs is written again.
    private func replaceSession(with rider: Rider?, keepSensors: Bool = true) {
        refreshSignedIn()
        let previous = session
        previous.rideRemoteClient.stop()
        previous.stopHostingRideRemote()
        #if os(macOS)
        previous.stopAssistant()
        #endif
        session = makeSession(rider)
        wire(session)
        session.takeOverSensors(from: previous, keep: keepSensors && previous.rider != nil)
        // The next session's start comes from the view; reading the session now shows the right shell at once.
        if launched { session.account.readSession() }
    }

    private func wire(_ session: AppSession) {
        session.sharesMacWithRiders = roster.riders.count > 1
        session.onSignOut = { [weak self, weak session] in
            guard let self, let session else { return }
            if let rider = session.rider { await self.signOut(rider) } else { await session.account.signOut() }
        }
        session.account.onAccountChange = { [weak self] id in await self?.accountSignedIn(id) }
    }

    private func save() {
        guard let rosterDefaults, let data = try? JSONEncoder().encode(roster) else { return }
        rosterDefaults.set(data, forKey: Self.rosterKey)
    }
}
