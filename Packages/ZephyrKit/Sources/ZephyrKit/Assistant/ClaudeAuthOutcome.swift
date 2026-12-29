import Foundation

/// What a failed run says about its account, as Argus's `classifyRunFailure` reads it: `auth status` reports dead
/// tokens as signed in, so a run's own output is the only signal that a re-login is needed.
nonisolated public enum ClaudeAuthOutcome: String, Sendable, Hashable {
  case ok
  case rateLimited
  case reauth
  /// The output said nothing about auth (offline, a crash), so no flag should move.
  case unknown

  private static let authFailure = regex([
    #"OAuth (?:token|session) expired"#, #"(?:token|credentials) (?:has|have) been revoked"#, "could not be refreshed",
    "Failed to authenticate", "invalid_grant", "invalid_api_key", "authentication_error",
    "Could not resolve authentication method", #"Please run [`"]?/login"#, "Not logged in",
  ])

  // Bare 429 would match a port or a byte count, so it only counts next to status, error or code.
  private static let rateLimit = regex([
    "weekly limit", "usage limit", "rate.?limit exceeded", "hit your (?:weekly|hourly|daily|monthly|session) limit",
    "too many requests", #"(?:status|error|code)[ ="-]*429\b"#,
  ])

  private static func regex(_ alternatives: [String]) -> NSRegularExpression? {
    try? NSRegularExpression(pattern: alternatives.joined(separator: "|"), options: [.caseInsensitive])
  }

  /// The rate limit wins when both match: quota errors often carry a "run /login" hint.
  public static func classify(failureText text: String) -> ClaudeAuthOutcome {
    let range = NSRange(text.startIndex..., in: text)
    if rateLimit?.firstMatch(in: text, range: range) != nil { return .rateLimited }
    if authFailure?.firstMatch(in: text, range: range) != nil { return .reauth }
    return .unknown
  }

  /// Trusts only the CLI's own error envelopes: tool results quote arbitrary text.
  public static func classify(streamLine line: String) -> ClaudeAuthOutcome {
    guard let message = try? JSONValue.parse(line) else { return .unknown }
    switch message["type"]?.stringValue {
    case "assistant":
      switch message["error"]?.stringValue {
      case "rate_limit": return .rateLimited
      case "authentication_failed": return .reauth
      default: return .unknown
      }
    case "result" where message["is_error"]?.boolValue == true:
      return classify(failureText: message["result"]?.stringValue ?? "")
    default:
      return .unknown
    }
  }
}
