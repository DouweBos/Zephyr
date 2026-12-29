// Domain/AccountStore.swift
// Zephyr
//
// Sign-in (Apple, Google, email code, username) through any AccountAuthenticating, and the sync it unlocks.

import Foundation
import Observation
import ZephyrKit

@MainActor
@Observable
final class AccountStore {
    enum Phase: Equatable { case loading, signedOut, signingIn, signedIn }

    private(set) var phase: Phase = .loading
    private(set) var profile: AccountProfile?
    private(set) var error: String?
    private(set) var awaitingEmailCode = false
    /// Where the awaited code went: the address typed to sign in, or a new username account's email.
    private(set) var codeSentTo: String?
    private(set) var awaitingResetCode = false
    private(set) var signingInWith: AccountSignInProvider?
    private(set) var lastSync: Date?
    private(set) var isSyncing = false
    /// A plan here and another in the account at this device's first sync: sync waits for the rider to keep one.
    private(set) var planChoice: PlanChoice?
    @ObservationIgnored private var planAnswered = false
    @ObservationIgnored let auth: any AccountAuthenticating
    @ObservationIgnored private let api: ZephyrAPI
    var pushAPI: ZephyrAPI { api }
    @ObservationIgnored private var engine: SyncEngine?
    @ObservationIgnored private var syncAgain = false
    /// The imported routes this rider shares between their Macs, synced after the training data.
    @ObservationIgnored weak var routes: (any RouteSyncStore)?
    /// Zephyr rides waiting to go up as FIT once their record has synced; kept, on disk too, until an upload succeeds.
    @ObservationIgnored private(set) var pendingFIT: [String: Data] = [:]
    /// Called when the rider signs in or out, so the app can switch between its personal and read-only shells.
    @ObservationIgnored var onSignedInChange: ((Bool) -> Void)?
    /// A sign-in or sync failure and where (`sign_in`, `sync`), for anonymous error reports.
    @ObservationIgnored var onError: ((any Error, String) -> Void)?
    /// Called when a sign-in leaves another account active (a rider added on this Mac), so the app can switch to them.
    @ObservationIgnored var onAccountChange: ((String) async -> Void)?
    /// The rider this store belongs to on a Mac shared by several; nil follows whichever account is active, unless
    /// it belongs to nobody (the Mac with no rider chosen), which stays signed out.
    @ObservationIgnored let riderID: String?
    @ObservationIgnored private let followsActiveAccount: Bool

    /// Where sync keeps its cursors; nil (the mock) keeps them in memory, so sessions never read each other's.
    @ObservationIgnored private let syncDefaults: UserDefaults?
    /// Where waiting FIT files live, so quitting before they're up loses nothing; nil keeps them in memory.
    @ObservationIgnored private let fitDirectory: URL?

    init(auth: any AccountAuthenticating, api: ZephyrAPI, syncDefaults: UserDefaults? = .standard, fitDirectory: URL? = nil,
         riderID: String? = nil, followsActiveAccount: Bool = true) {
        self.auth = auth
        self.riderID = riderID
        self.followsActiveAccount = followsActiveAccount
        self.api = api
        self.syncDefaults = syncDefaults
        self.fitDirectory = fitDirectory
        pendingFIT = Self.readPendingFIT(in: fitDirectory)
    }

    static var livePendingFITDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Zephyr/PendingFIT", isDirectory: true)
    }

    private static func readPendingFIT(in directory: URL?) -> [String: Data] {
        guard let directory, let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return [:] }
        var files: [String: Data] = [:]
        for name in names where name.hasSuffix(".fit") {
            files[String(name.dropLast(4))] = try? Data(contentsOf: directory.appendingPathComponent(name))
        }
        return files
    }

    private func fitURL(_ id: String) -> URL? { fitDirectory?.appendingPathComponent("\(id).fit") }

    var isSignedIn: Bool { phase == .signedIn }

    /// Reads the session without configuring; the mock needs no key, so it starts in its signed-in state at once.
    func readSession() { refreshState() }

    /// Configures Clerk from the xcconfig or the Worker's /api/config, then reads the session.
    func load() async {
        do {
            let key: String
            if let configured = AppConfig.clerkPublishableKey {
                key = configured
            } else {
                key = try await api.config().clerkPublishableKey
            }
            try await auth.configure(publishableKey: key)
        } catch {
            // Offline or unconfigured: browsing works without an account.
            self.error = nil
        }
        refreshState()
    }

    func signIn(with provider: AccountSignInProvider, appleIDToken: String? = nil) async {
        await run(provider) {
            switch provider {
            case .apple: try await self.auth.signInWithApple(idToken: appleIDToken)
            case .google: try await self.auth.signInWithGoogle()
            case .email, .username: break
            }
        }
    }

    func sendEmailCode(_ email: String) async {
        await run(.email, keepSignedOut: true) {
            try await self.auth.sendEmailCode(email)
            self.codeSentTo = email
            self.awaitingEmailCode = true
        }
    }

    func signIn(username: String, password: String) async {
        await run(.username) { try await self.auth.signIn(username: username, password: password) }
    }

    /// With an email the new account waits for its code, shown as the usual code entry.
    func signUp(username: String, password: String, email: String) async {
        let email = email.trimmingCharacters(in: .whitespaces)
        await run(.username) {
            let step = try await self.auth.signUp(username: username, password: password, email: email.isEmpty ? nil : email)
            if step == .verifyEmail {
                self.codeSentTo = email
                self.awaitingEmailCode = true
            }
        }
    }

    func sendPasswordResetCode(username: String) async {
        await run(.username) {
            try await self.auth.sendPasswordResetCode(username: username)
            self.awaitingResetCode = true
        }
    }

    func resetPassword(code: String, newPassword: String) async {
        await run(.username) {
            try await self.auth.resetPassword(code: code, newPassword: newPassword)
            self.awaitingResetCode = false
        }
    }

    func clearError() { error = nil }

    func cancelPasswordReset() {
        awaitingResetCode = false
        error = nil
    }

    func verifyEmailCode(_ code: String) async {
        await run(.email) {
            try await self.auth.verifyEmailCode(code)
            self.awaitingEmailCode = false
        }
    }

    func cancelEmailCode() {
        awaitingEmailCode = false
        error = nil
    }

    /// Signs this rider out of this device; the other riders stay signed in.
    func signOut() async {
        try? await auth.signOut(accountID: riderID)
        engine?.reset()
        refreshState()
    }

    /// A sync asked for while one runs becomes one more pass, so a change made mid-sync isn't left behind.
    func sync(_ store: SyncStore) async {
        guard isSignedIn else { return }
        guard !isSyncing else { return syncAgain = true }
        isSyncing = true
        defer { isSyncing = false }
        if engine == nil { engine = SyncEngine(api: api, defaults: syncDefaults) }
        guard planChoice == nil, await planAgreed(store) else { return }
        repeat {
            syncAgain = false
            do {
                _ = try await engine?.sync(store)
                lastSync = .now
                error = nil
            } catch {
                self.error = error.localizedDescription
                onError?(error, "sync")
                return
            }
            await uploadPendingFIT()
            // Routes are big and optional: one that fails goes again with the next sync, holding nothing else up.
            if let routes { _ = try? await RouteSync.sync(routes, api: api) }
        } while syncAgain
    }

    /// Before the first sync, looks for a different plan in the account; finding one, asks rather than merging.
    private func planAgreed(_ store: SyncStore) async -> Bool {
        guard !planAnswered, let engine, !engine.hasSynced, let local = store.planOnThisDevice else { return true }
        do {
            planChoice = PlanChoice.needed(local: local, remote: try await engine.remoteRecords())
        } catch {
            self.error = error.localizedDescription
            onError?(error, "sync")
            return false
        }
        return planChoice == nil
    }

    /// The rider's answer to the plan question; the sync it held back runs.
    func choosePlan(keepThisDevice: Bool, store: SyncStore) async {
        guard planChoice != nil else { return }
        store.keepPlan(fromThisDevice: keepThisDevice)
        planAnswered = true
        planChoice = nil
        await sync(store)
    }

    /// A ride recorded in Zephyr goes up as FIT with the next sync: the Worker files it beside the ride's record.
    func queueFIT(for activity: Activity) {
        guard activity.source == .zephyr, activity.streams?.power?.isEmpty == false else { return }
        let data = FITEncoder.encode(activity)
        pendingFIT[activity.id] = data
        if let fitDirectory, let url = fitURL(activity.id) {
            try? FileManager.default.createDirectory(at: fitDirectory, withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
    }

    private func uploadPendingFIT() async {
        for (id, data) in pendingFIT.sorted(by: { $0.key < $1.key }) {
            do {
                try await api.uploadFIT(data, activityID: id)
                pendingFIT[id] = nil
                if let url = fitURL(id) { try? FileManager.default.removeItem(at: url) }
            } catch {
                // Kept for the next sync: the record is already up, the file can follow.
                return
            }
        }
    }

    private func run(_ provider: AccountSignInProvider, keepSignedOut: Bool = false, _ work: @escaping () async throws -> Void) async {
        error = nil
        signingInWith = provider
        phase = .signingIn
        defer { signingInWith = nil }
        let before = auth.accountID
        do {
            try await work()
        } catch is CancellationError {
            // Closing the sign-in page isn't an error.
        } catch {
            self.error = error.localizedDescription
            onError?(error, "sign_in")
        }
        refreshState()
        if let after = auth.accountID, after != before { await onAccountChange?(after) }
    }

    private func refreshState() {
        let was = isSignedIn
        if let riderID {
            let account = auth.accounts.first { $0.id == riderID }
            phase = account != nil ? .signedIn : .signedOut
            profile = account?.profile
        } else if followsActiveAccount {
            phase = auth.isSignedIn ? .signedIn : .signedOut
            profile = auth.profile
        } else {
            phase = .signedOut
            profile = nil
        }
        if was != isSignedIn { onSignedInChange?(isSignedIn) }
    }
}
