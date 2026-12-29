import Foundation

/// Links the assistant writes into its answers so sessions, workouts, rides and routes become cards that open in Zephyr:
/// zephyr://session/<id>, zephyr://workout/<id>, zephyr://activity/<id>, zephyr://route/<id>, zephyr://screen/<name>.
/// `zephyr://connections/…` stays the OAuth callback and is never one of these.
nonisolated public enum ZephyrLink: Hashable, Sendable, Identifiable {
  case session(id: String)
  case workout(id: String)
  case activity(id: String)
  case route(id: String)
  case screen(String)

  public static let scheme = "zephyr"

  public var id: String { url.absoluteString }

  /// The screens a link or the navigate tool can open.
  public static let screens = ["today", "plan", "progress", "library", "zephyrRide", "connections", "samplePlans", "settings"]

  public init?(url: URL) {
    guard url.scheme == Self.scheme, let host = url.host else { return nil }
    let id = url.pathComponents.filter { $0 != "/" }.joined(separator: "/")
    guard !id.isEmpty else { return nil }
    switch host {
    case "session": self = .session(id: id)
    case "workout": self = .workout(id: id)
    case "activity": self = .activity(id: id)
    case "route": self = .route(id: id)
    case "screen":
      guard Self.screens.contains(id) else { return nil }
      self = .screen(id)
    default: return nil
    }
  }

  public var url: URL {
    let (host, id): (String, String) =
      switch self {
      case .session(let id): ("session", id)
      case .workout(let id): ("workout", id)
      case .activity(let id): ("activity", id)
      case .route(let id): ("route", id)
      case .screen(let name): ("screen", name)
      }
    var components = URLComponents()
    components.scheme = Self.scheme
    components.host = host
    components.path = "/" + id
    return components.url ?? URL(string: "zephyr://screen/today")!
  }

  /// Every distinct zephyr:// link in Markdown, in the order they first appear.
  public static func extract(from markdown: String) -> [ZephyrLink] {
    var seen = Set<ZephyrLink>()
    guard let pattern = try? Regex(#"\]\((zephyr://[^)\s]+)\)|<(zephyr://[^>\s]+)>"#) else { return [] }
    return markdown.matches(of: pattern).compactMap { match in
      guard let raw = match.output[1].substring ?? match.output[2].substring, let url = URL(string: String(raw)),
        let link = ZephyrLink(url: url), seen.insert(link).inserted
      else { return nil }
      return link
    }
  }
}
