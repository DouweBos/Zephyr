// Assistant/ClaudeCLI.swift
// Zephyr
//
// Finds the `claude` binary Zephyr runs and wraps its one-shot subcommands (version, auth status, logout).

#if os(macOS)
import Foundation
import ZephyrKit

struct ClaudeCLI: Sendable, Hashable {
    enum Source: String, Sendable, Hashable {
        case bundled
        /// Debug only: `-ZephyrClaudeCLI <path>`, for builds made without `scripts/fetch-claude.sh`.
        case development
    }

    let url: URL
    let source: Source

    /// The bundled `Contents/Helpers/claude`; Debug builds may name another with `-ZephyrClaudeCLI`.
    static func locate(bundle: Bundle = .main, development: String? = LaunchOptions.claudeCLI,
                       fileManager: FileManager = .default) throws -> ClaudeCLI {
        let bundled = bundle.bundleURL.appendingPathComponent("Contents/Helpers/claude")
        if fileManager.isExecutableFile(atPath: bundled.path) { return ClaudeCLI(url: bundled, source: .bundled) }
        #if DEBUG
        if let development, fileManager.isExecutableFile(atPath: development) {
            return ClaudeCLI(url: URL(fileURLWithPath: development), source: .development)
        }
        #endif
        throw AssistantError.cliMissing
    }

    /// `2.1.341`, from `claude --version`.
    func version() async throws -> String {
        // A throwaway config dir, so not even this touches ~/.claude.
        var environment = ClaudeEnvironment.sanitized(ProcessInfo.processInfo.environment)
        environment["CLAUDE_CONFIG_DIR"] = FileManager.default.temporaryDirectory.appendingPathComponent("zephyr-claude-version").path
        let output = try await ClaudeProcess.run(url, arguments: ["--version"], environment: environment, timeout: .seconds(15))
        return output.stdout.split(separator: " ").first.map(String.init) ?? output.stdout
    }

    /// `claude auth status --json`; false when the CLI errors or has no credentials.
    func isLoggedIn(environment: [String: String]) async -> Bool {
        guard let output = try? await ClaudeProcess.run(url, arguments: ["auth", "status", "--json"], environment: environment,
                                                        timeout: .seconds(15)),
              let json = try? JSONValue.parse(output.stdout) else { return false }
        return json["loggedIn"]?.boolValue == true
    }

    /// Revokes the account's token. Failures are ignored: the account is going away either way.
    func logout(environment: [String: String]) async {
        _ = try? await ClaudeProcess.run(url, arguments: ["auth", "logout"], environment: environment, timeout: .seconds(15))
    }
}

enum AssistantError: LocalizedError, Equatable {
    case cliMissing
    case noAccount

    var errorDescription: String? {
        switch self {
        case .cliMissing: "This build of Zephyr has no Claude CLI. Release builds bundle it; for a local build run scripts/fetch-claude.sh."
        case .noAccount: "Add a Claude account in Settings › Claude. Zephyr never uses the Claude login already on this Mac."
        }
    }
}
#endif
