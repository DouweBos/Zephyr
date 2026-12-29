import Foundation

/// The environment the bundled `claude` CLI runs with for one of Zephyr's Claude accounts, in Argus's and Atrium's
/// layout: credentials are namespaced by CLAUDE_SECURESTORAGE_CONFIG_DIR, identity (.claude.json) by CLAUDE_CONFIG_DIR.
nonisolated public struct ClaudeEnvironment: Sendable {
  static let credentialKey = "CLAUDE_SECURESTORAGE_CONFIG_DIR"
  static let configKey = "CLAUDE_CONFIG_DIR"
  /// Inherited values that would point the CLI at the Mac's own login, or at another backend, instead of Zephyr's account.
  public static let strippedKeys = [
    credentialKey, configKey, "CLAUDE_CODE_PLUGIN_CACHE_DIR", "ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN",
    "CLAUDE_CODE_OAUTH_TOKEN", "ANTHROPIC_BASE_URL", "CLAUDE_CODE_USE_BEDROCK", "CLAUDE_CODE_USE_VERTEX",
  ]

  /// The rider's Claude folder, e.g. ~/Library/Application Support/Zephyr/Claude.
  public let root: URL

  public init(root: URL) {
    self.root = root
  }

  /// The keychain namespace hashes this absolute path, so moving `root` signs every account out.
  public func credentialDirectory(for account: ClaudeAccount) -> URL {
    root.appendingPathComponent("claude-accounts", isDirectory: true)
      .appendingPathComponent(account.id.uuidString.lowercased(), isDirectory: true)
  }

  public func configDirectory(for account: ClaudeAccount) -> URL {
    credentialDirectory(for: account).appendingPathComponent("config", isDirectory: true)
  }

  /// `base` without any Claude login, for commands that need no account (`claude --version`).
  public static func sanitized(_ base: [String: String]) -> [String: String] {
    base.filter { !strippedKeys.contains($0.key) }
  }

  public func variables(for account: ClaudeAccount, base: [String: String]) -> [String: String] {
    var env = Self.sanitized(base)
    env[Self.credentialKey] = credentialDirectory(for: account).path
    env[Self.configKey] = configDirectory(for: account).path
    return env
  }
}
