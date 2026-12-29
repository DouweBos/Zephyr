import Foundation

/// The accounts file: which Claude logins Zephyr has for this rider and which one runs the assistant.
nonisolated public struct ClaudeAccountsFile: Codable, Hashable, Sendable {
  public var version: Int
  public var activeID: UUID?
  public var accounts: [ClaudeAccount]

  public init(version: Int = ClaudeAccountStore.schemaVersion, activeID: UUID? = nil, accounts: [ClaudeAccount] = []) {
    self.version = version
    self.activeID = activeID
    self.accounts = accounts
  }
}

/// Who the CLI says is signed in, from the account's own `.claude.json`.
nonisolated public struct ClaudeIdentity: Hashable, Sendable {
  public var email: String?
  public var organizationName: String?
  public var subscriptionType: String?

  public init(email: String? = nil, organizationName: String? = nil, subscriptionType: String? = nil) {
    self.email = email
    self.organizationName = organizationName
    self.subscriptionType = subscriptionType
  }
}

/// Zephyr's Claude accounts at `<root>/claude-accounts.json`, with a folder per account, as Argus and Atrium keep them.
/// There is no default account: with none, the assistant has nothing to run as and never falls back to ~/.claude.
nonisolated public struct ClaudeAccountStore: Sendable {
  public static let schemaVersion = 1

  public let environment: ClaudeEnvironment

  public init(root: URL) {
    environment = ClaudeEnvironment(root: root)
  }

  public var fileURL: URL { environment.root.appendingPathComponent("claude-accounts.json") }

  public func load() -> ClaudeAccountsFile {
    guard let data = try? Data(contentsOf: fileURL), let file = try? Self.decoder.decode(ClaudeAccountsFile.self, from: data),
      file.version == Self.schemaVersion
    else { return ClaudeAccountsFile() }
    return file
  }

  public func accounts() -> [ClaudeAccount] { load().accounts }

  /// The active account, or the first one if the stored id went missing; nil only when there are none.
  public func activeAccount() -> ClaudeAccount? {
    let file = load()
    return file.accounts.first { $0.id == file.activeID } ?? file.accounts.first
  }

  public func account(id: UUID) -> ClaudeAccount? { load().accounts.first { $0.id == id } }

  public func save(_ file: ClaudeAccountsFile) throws {
    try FileManager.default.createDirectory(at: environment.root, withIntermediateDirectories: true)
    try Self.encoder.encode(file).write(to: fileURL, options: .atomic)
  }

  /// Inserts or replaces by id. The first account becomes active.
  @discardableResult
  public func upsert(_ account: ClaudeAccount) throws -> ClaudeAccount {
    var file = load()
    if let index = file.accounts.firstIndex(where: { $0.id == account.id }) {
      file.accounts[index] = account
    } else {
      file.accounts.append(account)
    }
    if file.activeID == nil || !file.accounts.contains(where: { $0.id == file.activeID }) { file.activeID = account.id }
    try save(file)
    return account
  }

  public func setActive(id: UUID) throws {
    var file = load()
    guard file.accounts.contains(where: { $0.id == id }) else { return }
    file.activeID = id
    try save(file)
  }

  public func rename(id: UUID, to label: String) throws {
    guard var account = account(id: id) else { return }
    account.label = label.trimmingCharacters(in: .whitespacesAndNewlines)
    try upsert(account)
  }

  /// Forgets the account and deletes its folder. Logging out first is the caller's job: it needs the CLI.
  public func remove(id: UUID) throws {
    var file = load()
    file.accounts.removeAll { $0.id == id }
    if file.activeID == id { file.activeID = file.accounts.first?.id }
    try save(file)
    try? FileManager.default.removeItem(at: environment.credentialDirectory(for: ClaudeAccount(id: id)))
  }

  /// Records what a run found. `ok` clears stale flags; `unknown` changes nothing. True when a flag moved.
  @discardableResult
  public func record(_ outcome: ClaudeAuthOutcome, for id: UUID) throws -> Bool {
    guard outcome != .unknown, var account = account(id: id) else { return false }
    let reauth = outcome == .reauth
    let limited = outcome == .rateLimited
    guard account.needsReauth != reauth || account.rateLimited != limited else { return false }
    account.needsReauth = reauth
    account.rateLimited = limited
    try upsert(account)
    return true
  }

  /// Creates the account's credential and config folders and seeds `.claude.json` so the CLI skips its onboarding.
  public func prepareDirectories(for account: ClaudeAccount) throws {
    let config = environment.configDirectory(for: account)
    try FileManager.default.createDirectory(at: config, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: scratchDirectory(for: account), withIntermediateDirectories: true)
    let seed = config.appendingPathComponent(".claude.json")
    if !FileManager.default.fileExists(atPath: seed.path) {
      try Data(#"{"hasCompletedOnboarding": true}"#.utf8).write(to: seed, options: .atomic)
    }
  }

  /// Where runs start: inside the account's folder, never the user's home or a repository.
  public func scratchDirectory(for account: ClaudeAccount) -> URL {
    environment.credentialDirectory(for: account).appendingPathComponent("scratch", isDirectory: true)
  }

  public func identity(for account: ClaudeAccount) -> ClaudeIdentity {
    let url = environment.configDirectory(for: account).appendingPathComponent(".claude.json")
    guard let data = try? Data(contentsOf: url), let json = try? JSONValue.parse(data), let oauth = json["oauthAccount"] else {
      return ClaudeIdentity()
    }
    // `claude_max` → `max`, matching the CLI's own plan names.
    let plan = oauth["organizationType"]?.stringValue.map { $0.replacingOccurrences(of: "claude_", with: "") }
    return ClaudeIdentity(
      email: oauth["emailAddress"]?.stringValue, organizationName: oauth["organizationName"]?.stringValue, subscriptionType: plan)
  }

  /// Re-reads every account's identity, so rows show who each account is now. Returns the updated list.
  @discardableResult
  public func refreshIdentities() -> [ClaudeAccount] {
    var file = load()
    var changed = false
    for index in file.accounts.indices {
      let identity = identity(for: file.accounts[index])
      let before = file.accounts[index]
      if let email = identity.email { file.accounts[index].email = email }
      if let org = identity.organizationName { file.accounts[index].organizationName = org }
      if let plan = identity.subscriptionType { file.accounts[index].subscriptionType = plan }
      changed = changed || before != file.accounts[index]
    }
    if changed { try? save(file) }
    return file.accounts
  }

  /// Signing in twice as the same person replaces the older entry rather than listing it twice.
  public func dedupe(keeping id: UUID) throws {
    var file = load()
    guard let email = file.accounts.first(where: { $0.id == id })?.email else { return }
    let duplicates = file.accounts.filter { $0.id != id && $0.email == email }
    guard !duplicates.isEmpty else { return }
    let duplicateIDs = Set(duplicates.map(\.id))
    file.accounts.removeAll { duplicateIDs.contains($0.id) }
    if let active = file.activeID, duplicateIDs.contains(active) { file.activeID = id }
    try save(file)
    for duplicate in duplicates { try? FileManager.default.removeItem(at: environment.credentialDirectory(for: duplicate)) }
  }

  private static let encoder: JSONEncoder = {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    encoder.dateEncodingStrategy = .iso8601
    return encoder
  }()

  private static let decoder: JSONDecoder = {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return decoder
  }()
}
