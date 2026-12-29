// Assistant/ClaudeLoginSession.swift
// Zephyr
//
// `claude auth login` for one of Zephyr's Claude accounts, as Argus and Atrium run it: the CLI opens the browser and
// usually completes over its loopback callback; when it asks for a pasted code instead, the sheet writes it to stdin.

#if os(macOS)
import Foundation
import Observation
import ZephyrKit

@MainActor
@Observable
final class ClaudeLoginSession {
    enum Phase: Equatable {
        case idle
        case waiting
        case verifying
        case succeeded(ClaudeAccount)
        case failed(String)
        case cancelled
    }

    private(set) var phase: Phase = .idle
    /// The CLI's output so far, line by line, for the sheet's log box.
    private(set) var lines: [String] = []
    private(set) var authURL: URL?
    private(set) var needsCode = false

    let account: ClaudeAccount
    @ObservationIgnored private let cli: ClaudeCLI
    @ObservationIgnored private let store: ClaudeAccountStore
    @ObservationIgnored private let isNewAccount: Bool
    @ObservationIgnored private let baseEnvironment: [String: String]
    @ObservationIgnored private var child: ClaudeChildProcess?
    @ObservationIgnored private var buffer = LineBuffer()

    /// `account` is a fresh one for "Add", or an existing one to sign in again.
    init(cli: ClaudeCLI, store: ClaudeAccountStore, account: ClaudeAccount, isNewAccount: Bool,
         baseEnvironment: [String: String] = ProcessInfo.processInfo.environment) {
        self.cli = cli
        self.store = store
        self.account = account
        self.isNewAccount = isNewAccount
        self.baseEnvironment = baseEnvironment
    }

    var isRunning: Bool { phase == .waiting || phase == .verifying }

    private var environment: [String: String] { store.environment.variables(for: account, base: baseEnvironment) }

    func start() {
        guard !isRunning else { return }
        lines = []
        authURL = nil
        needsCode = false
        buffer = LineBuffer()
        do {
            try store.prepareDirectories(for: account)
            let child = ClaudeChildProcess(url: cli.url, arguments: ["auth", "login", account.kind == .console ? "--console" : "--claudeai"],
                                           environment: environment, directory: store.scratchDirectory(for: account))
            try child.start()
            self.child = child
            phase = .waiting
            Task { await pump(child) }
        } catch {
            phase = .failed("Couldn't start the Claude CLI: \(error.localizedDescription)")
        }
    }

    func submit(code: String) {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let child, !trimmed.isEmpty else { return }
        lines.append("> code submitted")
        child.write(trimmed + "\n")
    }

    func cancel() {
        guard isRunning else { return }
        phase = .cancelled
        child?.terminate()
        child = nil
        discardIfNew()
    }

    private func pump(_ child: ClaudeChildProcess) async {
        // Both pipes feed one log; stderr is where some CLI versions print the URL.
        await withTaskGroup(of: Void.self) { group in
            group.addTask { @MainActor [weak self] in
                for await chunk in child.stdout { self?.receive(chunk) }
            }
            group.addTask { @MainActor [weak self] in
                for await chunk in child.stderr { self?.receive(chunk) }
            }
        }
        let status = await child.waitForExit()
        await finish(child: child, status: status)
    }

    private func receive(_ chunk: Data) {
        for line in buffer.append(chunk) { ingest(Self.stripANSI(line)) }
        // A prompt for the code has no newline yet, so the tail counts too.
        inspect(Self.stripANSI(buffer.partial))
    }

    private func ingest(_ line: String) {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty { lines.append(trimmed) }
        inspect(trimmed)
    }

    private func inspect(_ text: String) {
        if authURL == nil, let url = Self.firstURL(in: text) { authURL = url }
        if !needsCode, text.range(of: #"paste|authorization code|enter the code"#, options: [.regularExpression, .caseInsensitive]) != nil {
            needsCode = true
        }
    }

    private func finish(child: ClaudeChildProcess, status: Int32) async {
        guard self.child === child, phase == .waiting else { return }
        self.child = nil
        if let tail = buffer.flush() { ingest(Self.stripANSI(tail)) }
        guard status == 0 else {
            discardIfNew()
            let tail = lines.suffix(3).joined(separator: " ")
            phase = .failed(tail.isEmpty ? "Sign-in failed (exit code \(status))." : tail)
            return
        }
        phase = .verifying
        let loggedIn = await cli.isLoggedIn(environment: environment)
        let identity = store.identity(for: account)
        guard loggedIn || identity.email != nil else {
            discardIfNew()
            phase = .failed("The Claude CLI finished, but the account isn't signed in.")
            return
        }
        var signedIn = store.account(id: account.id) ?? account
        signedIn.email = identity.email ?? signedIn.email
        signedIn.organizationName = identity.organizationName ?? signedIn.organizationName
        signedIn.subscriptionType = identity.subscriptionType ?? signedIn.subscriptionType
        signedIn.needsReauth = false
        signedIn.rateLimited = false
        do {
            try store.upsert(signedIn)
            try store.dedupe(keeping: signedIn.id)
            if isNewAccount { try store.setActive(id: signedIn.id) }
            phase = .succeeded(signedIn)
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    /// An abandoned "Add" leaves no folder behind. Never logs out: it never authenticated.
    private func discardIfNew() {
        guard isNewAccount, store.account(id: account.id) == nil else { return }
        try? FileManager.default.removeItem(at: store.environment.credentialDirectory(for: account))
    }

    static func firstURL(in text: String) -> URL? {
        guard let range = text.range(of: #"https?://[^\s"'<>]+"#, options: .regularExpression) else { return nil }
        return URL(string: String(text[range]))
    }

    static func stripANSI(_ text: String) -> String {
        text.replacingOccurrences(of: #"\x{1B}\[[0-9;?]*[ -/]*[@-~]|\x{1B}\][^\x{07}]*\x{07}"#, with: "", options: .regularExpression)
    }
}
#endif
