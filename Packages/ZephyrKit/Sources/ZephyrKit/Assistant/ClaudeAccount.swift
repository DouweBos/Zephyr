import Foundation

/// A Claude login owned by Zephyr. There is deliberately no "system default" account: the CLI never sees ~/.claude.
nonisolated public struct ClaudeAccount: Identifiable, Hashable, Sendable, Codable {
  public enum Kind: String, Hashable, Sendable, Codable {
    /// A Claude subscription (Pro, Max, Team).
    case claudeai
    /// Anthropic Console, billed per use.
    case console
  }

  public var id: UUID
  /// User-editable; empty falls back to the email.
  public var label: String
  public var email: String?
  public var organizationName: String?
  /// `pro`, `max`, `team`, as the CLI names plans.
  public var subscriptionType: String?
  public var kind: Kind
  /// A run failed to authenticate; the account needs a fresh login.
  public var needsReauth: Bool
  /// A run hit the plan's usage limit; the credentials are fine.
  public var rateLimited: Bool
  public var createdAt: Date

  public init(
    id: UUID = UUID(), label: String = "", email: String? = nil, organizationName: String? = nil,
    subscriptionType: String? = nil, kind: Kind = .claudeai, needsReauth: Bool = false, rateLimited: Bool = false,
    createdAt: Date = .now
  ) {
    self.id = id
    self.label = label
    self.email = email
    self.organizationName = organizationName
    self.subscriptionType = subscriptionType
    self.kind = kind
    self.needsReauth = needsReauth
    self.rateLimited = rateLimited
    self.createdAt = createdAt
  }

  public var displayName: String { label.isEmpty ? (email ?? "Claude account") : label }

  /// "Acme · Team", "Pro", or nil when nothing is known yet.
  public var planDescription: String? {
    let plan = subscriptionType.map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? (kind == .console ? "Console" : nil)
    let parts = [organizationName, plan].compactMap { $0 }.filter { !$0.isEmpty }
    return parts.isEmpty ? nil : parts.joined(separator: " · ")
  }

  /// Two letters for the avatar, from the label or email.
  public var initials: String {
    let source = label.isEmpty ? (email?.split(separator: "@").first.map(String.init) ?? "C") : label
    let words = source.split { $0 == " " || $0 == "." || $0 == "_" || $0 == "-" }
    let letters = words.count > 1 ? words.prefix(2).compactMap(\.first) : Array(source.prefix(2))
    return String(letters).uppercased()
  }
}
