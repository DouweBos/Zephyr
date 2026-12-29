// Assistant/AssistantController.swift
// Zephyr
//
// Everything Claude in one place, as Atrium's ClaudeController: the rider's own Claude accounts (never the Mac's
// login) and the bundled CLI they run.

#if os(macOS)
import Foundation
import Observation
import ZephyrKit

@MainActor
@Observable
final class AssistantController {
    private(set) var accounts: [ClaudeAccount] = []
    private(set) var activeAccount: ClaudeAccount?
    private(set) var cli: ClaudeCLI?
    private(set) var cliError: String?
    private(set) var cliVersion: String?
    /// The running "Add Claude Account" or re-login, shown in a sheet in the window it started from.
    private(set) var login: ClaudeLoginSession?
    private(set) var loginOrigin: LoginOrigin = .settings

    let store: ClaudeAccountStore
    /// The mock never runs the CLI: adding an account adds a fixture one.
    let isMock: Bool

    enum LoginOrigin { case settings, onboarding, panel }

    init(root: URL, isMock: Bool) {
        store = ClaudeAccountStore(root: root)
        self.isMock = isMock
        reloadAccounts()
        if !isMock { locateCLI() }
    }

    /// Where Claude's folder goes for a session without a rider of its own; each rider's is in their own folder.
    static var liveRoot: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Zephyr/Claude", isDirectory: true)
    }

    /// A fresh folder per run, with one fixture account unless `-ZephyrClaudeAccount NO`.
    static func mock(signedIn: Bool = LaunchOptions.claudeAccount) -> AssistantController {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ZephyrMockClaude-\(UUID().uuidString)", isDirectory: true)
        if signedIn { try? ClaudeAccountStore(root: root).upsert(Self.fixtureAccount) }
        return AssistantController(root: root, isMock: true)
    }

    static let fixtureAccount = ClaudeAccount(id: UUID(uuidString: "6F0C1B9E-2D3A-4C5B-8E7F-0A1B2C3D4E5F")!, email: "rider@example.com",
                                              subscriptionType: "max")

    var hasAccount: Bool { activeAccount != nil }

    // MARK: CLI

    func locateCLI() {
        do {
            let located = try ClaudeCLI.locate()
            if located != cli { cliVersion = nil }
            cli = located
            cliError = nil
        } catch {
            cli = nil
            cliError = error.localizedDescription
        }
    }

    /// `claude --version`, run only when Settings shows it.
    func loadVersion() async {
        guard !isMock, cliVersion == nil, let cli else { return }
        cliVersion = try? await cli.version()
    }

    func requireCLI() throws -> ClaudeCLI {
        if cli == nil { locateCLI() }
        guard let cli else { throw AssistantError.cliMissing }
        return cli
    }

    var canAddAccount: Bool { isMock || cli != nil }

    // MARK: Accounts

    func reloadAccounts() {
        accounts = store.refreshIdentities()
        activeAccount = store.activeAccount()
    }

    func beginAddAccount(console: Bool = false, from origin: LoginOrigin) {
        guard !isMock else { return addFixtureAccount() }
        startLogin(ClaudeAccount(kind: console ? .console : .claudeai), isNew: true, origin: origin)
    }

    func reauthenticate(_ account: ClaudeAccount, from origin: LoginOrigin) {
        guard !isMock else { return }
        startLogin(account, isNew: false, origin: origin)
    }

    private func startLogin(_ account: ClaudeAccount, isNew: Bool, origin: LoginOrigin) {
        login?.cancel()
        do {
            let session = ClaudeLoginSession(cli: try requireCLI(), store: store, account: account, isNewAccount: isNew)
            loginOrigin = origin
            login = session
            session.start()
        } catch {
            cliError = error.localizedDescription
        }
    }

    private func addFixtureAccount() {
        try? store.upsert(ClaudeAccount(email: "rider\(accounts.count + 1)@example.com", subscriptionType: "pro"))
        reloadAccounts()
    }

    /// Closes the login sheet, cancelling a login still in flight.
    func dismissLogin() {
        login?.cancel()
        login = nil
        reloadAccounts()
    }

    func setActive(_ account: ClaudeAccount) {
        try? store.setActive(id: account.id)
        reloadAccounts()
    }

    func rename(_ account: ClaudeAccount, to label: String) {
        try? store.rename(id: account.id, to: label)
        reloadAccounts()
    }

    /// Logs out with that account's own environment, then deletes its folder.
    func remove(_ account: ClaudeAccount) async {
        if !isMock, let cli {
            await cli.logout(environment: store.environment.variables(for: account, base: ProcessInfo.processInfo.environment))
        }
        try? store.remove(id: account.id)
        reloadAccounts()
    }

    /// Moves the account's needs-sign-in / limit-reached flags after a run.
    func record(_ outcome: ClaudeAuthOutcome, for account: ClaudeAccount) {
        if (try? store.record(outcome, for: account.id)) == true { reloadAccounts() }
    }
}
#endif
