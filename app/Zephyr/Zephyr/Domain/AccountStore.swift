// Domain/AccountStore.swift
// Zephyr
//
// Sign-in (Apple, Google, email code) through any AccountAuthenticating, and the sync it unlocks.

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
    private(set) var signingInWith: AccountSignInProvider?
    private(set) var lastSync: Date?
    private(set) var isSyncing = false
    @ObservationIgnored let auth: any AccountAuthenticating
    @ObservationIgnored private let api: ZephyrAPI
    @ObservationIgnored private var engine: SyncEngine?
    @ObservationIgnored private var syncAgain = false
    /// Called when the rider signs in or out, so the app can switch between its personal and read-only shells.
    @ObservationIgnored var onSignedInChange: ((Bool) -> Void)?

    init(auth: any AccountAuthenticating, api: ZephyrAPI) {
        self.auth = auth
        self.api = api
    }

    var isSignedIn: Bool { phase == .signedIn }

    /// Reads the session without configuring; the mock needs no key, so it starts in its signed-in state at once.
    func readSession() { refreshState() }

    /// Configures Clerk from the xcconfig or the Worker's /v1/config, then reads the session.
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
            case .email: break
            }
        }
    }

    func sendEmailCode(_ email: String) async {
        await run(.email, keepSignedOut: true) {
            try await self.auth.sendEmailCode(email)
            self.awaitingEmailCode = true
        }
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

    func signOut() async {
        try? await auth.signOut()
        engine?.reset()
        refreshState()
    }

    /// A sync asked for while one runs becomes one more pass, so a change made mid-sync isn't left behind.
    func sync(_ store: SyncStore) async {
        guard isSignedIn else { return }
        guard !isSyncing else { return syncAgain = true }
        isSyncing = true
        defer { isSyncing = false }
        if engine == nil { engine = SyncEngine(api: api) }
        repeat {
            syncAgain = false
            do {
                _ = try await engine?.sync(store)
                lastSync = .now
                error = nil
            } catch {
                self.error = error.localizedDescription
                return
            }
        } while syncAgain
    }

    private func run(_ provider: AccountSignInProvider, keepSignedOut: Bool = false, _ work: @escaping () async throws -> Void) async {
        error = nil
        signingInWith = provider
        phase = .signingIn
        defer { signingInWith = nil }
        do {
            try await work()
        } catch is CancellationError {
            // Closing the sign-in page isn't an error.
        } catch {
            self.error = error.localizedDescription
        }
        refreshState()
    }

    private func refreshState() {
        let was = isSignedIn
        phase = auth.isSignedIn ? .signedIn : .signedOut
        profile = auth.profile
        if was != isSignedIn { onSignedInChange?(isSignedIn) }
    }
}
