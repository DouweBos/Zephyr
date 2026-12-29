// Assistant/AssistantController.swift
// Zephyr
//
// Everything Claude in one place, as Atrium's ClaudeController: the rider's own Claude accounts (never the Mac's
// login), the bundled CLI they run, and Zephyr's MCP server (started on first use) with its change log.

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
    /// What the assistant changed, for each change's Undo and for confirming destructive ones.
    @ObservationIgnored let changes = AssistantChangeLog()
    /// The session the tools read and act through; set by the session that owns this controller.
    @ObservationIgnored weak var app: AppSession?
    @ObservationIgnored private var server: MCPServer?
    @ObservationIgnored private(set) var tools: ZephyrTools?
    /// The mock never runs the CLI: turns replay a script, and adding an account adds a fixture one.
    let isMock: Bool
    /// Panel and model choices; the mock keeps them for the run only.
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private var tabsStorage: AssistantTabs?
    /// How long the mock's script waits between lines, so a turn reads as streaming; tests set it to zero.
    @ObservationIgnored var scriptPause: Duration = .milliseconds(250)

    /// Whether the panel is docked beside the screen, remembered between launches.
    var isPanelOpen: Bool { didSet { defaults?.set(isPanelOpen, forKey: Key.panelOpen) } }
    /// The panel's width, remembered between launches.
    var panelWidth: Double { didSet { defaults?.set(panelWidth, forKey: Key.panelWidth) } }
    /// The model chats run on, set with `/model`.
    var model: String { didSet { defaults?.set(model, forKey: Key.model) } }

    private enum Key {
        static let panelOpen = "assistant.panelOpen"
        static let panelWidth = "assistant.panelWidth"
        static let model = "assistant.model"
    }

    enum LoginOrigin { case settings, onboarding, panel }

    init(root: URL, isMock: Bool, defaults: UserDefaults? = .standard) {
        store = ClaudeAccountStore(root: root)
        self.isMock = isMock
        self.defaults = isMock ? nil : defaults
        isPanelOpen = self.defaults?.bool(forKey: Key.panelOpen) ?? false
        panelWidth = self.defaults?.object(forKey: Key.panelWidth) as? Double ?? 400
        model = self.defaults?.string(forKey: Key.model) ?? "sonnet"
        reloadAccounts()
        if !isMock { locateCLI() }
    }

    /// The rider's own Claude folder; a session with no rider gets an empty one of its own, so a Claude account is
    /// never shared between riders through a Mac-wide folder.
    static func root(for riderRoot: URL?) -> URL {
        riderRoot ?? FileManager.default.temporaryDirectory.appendingPathComponent("ZephyrNoRiderClaude-\(UUID().uuidString)",
                                                                                    isDirectory: true)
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

    /// The rider's chats, saved under their Claude folder (in memory for the mock).
    var tabs: AssistantTabs {
        if let tabsStorage { return tabsStorage }
        let folder = isMock ? nil : store.environment.root.appendingPathComponent("Chats")
        let made = AssistantTabs(claude: self, store: AssistantHistoryStore(folder: folder))
        tabsStorage = made
        return made
    }

    /// The phones using this rider's assistant over the companion's link.
    var remote: AssistantRemoteRelay {
        if let remoteStorage { return remoteStorage }
        let made = AssistantRemoteRelay(claude: self)
        remoteStorage = made
        return made
    }
    @ObservationIgnored private var remoteStorage: AssistantRemoteRelay?

    /// The mock's stand-in for the CLI, answering from a script through the real tools.
    func scripted() -> ScriptedClaude {
        ScriptedClaude(tools: try? makeTools(), suggestions: MockAssistantScript.followUps,
                       pause: scriptPause) { [weak self] prompt, turn in
            MockAssistantScript.lines(for: prompt, turn: turn, app: self?.app)
        }
    }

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

    // MARK: Tools

    var mcpConfigFile: URL { store.environment.root.appendingPathComponent("mcp/zephyr-mcp.json") }

    /// The tools over the rider's session, made once; the mock calls them in-process instead of over HTTP.
    func makeTools() throws -> ZephyrTools {
        if let tools { return tools }
        guard let app else { throw AssistantError.noAccount }
        let made = ZephyrTools(app: app, changes: changes)
        tools = made
        return made
    }

    /// A runner for the active account with Zephyr's tools; the MCP server starts first (once).
    func runner(systemPrompt: String?, model: String?) async throws -> (ClaudeRunner, ClaudeAccount) {
        let cli = try requireCLI()
        guard let account = activeAccount else { throw AssistantError.noAccount }
        try store.prepareDirectories(for: account)
        try await startServer()
        let configuration = ClaudeRunConfiguration(cliURL: cli.url, account: account, root: store.environment.root,
                                                   mcpConfigFile: mcpConfigFile, model: model, appendedSystemPrompt: systemPrompt)
        return (ClaudeRunner(configuration: configuration), account)
    }

    /// A tool-less one-shot runner for the active account, for follow-up suggestions.
    func oneShotRunner(model: String) throws -> ClaudeRunner {
        let cli = try requireCLI()
        guard let account = activeAccount else { throw AssistantError.noAccount }
        try store.prepareDirectories(for: account)
        return ClaudeRunner(configuration: ClaudeRunConfiguration(cliURL: cli.url, account: account, root: store.environment.root,
                                                                  model: model))
    }

    private func startServer() async throws {
        if server != nil { return }
        let dispatcher = MCPDispatcher(provider: try makeTools(),
                                       serverVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0",
                                       instructions: "Zephyr's training tools for the signed-in rider: plan, rides, fitness, FTP, zones, "
                                           + "workouts, routes.")
        let token = MCPServer.randomToken()
        let server = MCPServer(token: token) { request in await dispatcher.respond(to: request, token: token) }
        try await server.start()
        try server.writeConfig(to: mcpConfigFile)
        self.server = server
    }

    func stopServer() {
        server?.stop()
        server = nil
    }

    /// Stops everything running for this rider: chats, a sign-in in flight and the tool server.
    func shutDown() {
        tabsStorage?.conversations.forEach { $0.stop() }
        login?.cancel()
        stopServer()
    }

    /// Moves the account's needs-sign-in / limit-reached flags after a run.
    func record(_ outcome: ClaudeAuthOutcome, for account: ClaudeAccount) {
        if (try? store.record(outcome, for: account.id)) == true { reloadAccounts() }
    }
}
#endif
