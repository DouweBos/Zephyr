import Foundation

/// What the iPhone asks of the Mac's assistant over the companion's link. The Mac runs every turn as its rider's own
/// Claude account; the phone only sends text and shows what comes back.
nonisolated public enum AssistantRemoteRequest: Codable, Hashable, Sendable {
  /// A question in a chat (nil starts a new one), with what the rider picked with `@` as zephyr:// links.
  case ask(chatID: UUID?, text: String, mentions: [ZephyrLink])
  case stop(chatID: UUID)
  case open(chatID: UUID)
  case history
  /// Undo the plan change a transcript item made.
  case undo(chatID: UUID, itemID: UUID)
}

/// One line of a chat as the phone draws it: the same kinds the Mac's transcript shows.
nonisolated public struct AssistantRemoteItem: Codable, Hashable, Sendable, Identifiable {
  public enum Kind: Codable, Hashable, Sendable {
    case user(String)
    case assistant(String)
    /// A tool call's one-line title; `waitsForYes` for a destructive action Claude asked about.
    case tool(title: String, status: ToolStatus, waitsForYes: Bool)
    case change(summary: String, undone: Bool)
    case footer(seconds: Double?, cost: Double?)
  }

  public enum ToolStatus: String, Codable, Hashable, Sendable { case running, done, failed }

  public var id: UUID
  public var kind: Kind
  /// What the line links to, for the reference cards under an answer: the phone builds them from its own synced data.
  public var links: [ZephyrLink]

  public init(id: UUID = UUID(), kind: Kind, links: [ZephyrLink] = []) {
    self.id = id
    self.kind = kind
    self.links = links
  }

  /// Text past this is cut, so every item fits in one message on the link.
  public static let maxTextBytes = 48 * 1024

  /// The item with any text over `maxTextBytes` cut at a character boundary and ended with an ellipsis.
  public func fitted() -> AssistantRemoteItem {
    func cut(_ text: String) -> String {
      guard text.utf8.count > Self.maxTextBytes else { return text }
      var out = ""
      for character in text {
        guard out.utf8.count + character.utf8.count <= Self.maxTextBytes - 3 else { break }
        out.append(character)
      }
      return out + "…"
    }
    var item = self
    switch kind {
    case .user(let text): item.kind = .user(cut(text))
    case .assistant(let text): item.kind = .assistant(cut(text))
    default: break
    }
    return item
  }
}

/// Whether the phone can use the Mac's assistant, and why not.
nonisolated public enum AssistantRemoteState: Codable, Hashable, Sendable {
  /// Ready, as this account (its name or email) and model.
  case available(account: String, model: String)
  /// The Mac has no Claude account for this rider: one is added on the Mac, never on the phone.
  case noAccount
  /// The account's login expired or its plan's limit is reached; fixed on the Mac.
  case needsSignIn
  case limitReached
  /// Zephyr on the Mac is open as another rider, or signed out; the assistant is theirs, not this phone's.
  case otherRider
}

/// A saved chat in the phone's history list.
nonisolated public struct AssistantRemoteChat: Codable, Hashable, Sendable, Identifiable {
  public var id: UUID
  public var title: String
  public var updatedAt: Date

  public init(id: UUID, title: String, updatedAt: Date) {
    self.id = id
    self.title = title
    self.updatedAt = updatedAt
  }
}

/// What the Mac's assistant sends the phone.
nonisolated public enum AssistantRemoteEvent: Codable, Hashable, Sendable {
  case state(AssistantRemoteState)
  case chats([AssistantRemoteChat])
  /// A chat opened or started: the phone clears its transcript and the items follow one by one.
  case chat(id: UUID, title: String)
  /// A transcript line, new or updated in place by its id.
  case item(chatID: UUID, AssistantRemoteItem)
  /// A turn's state: running, or ended with its follow-up suggestions and any error in plain words.
  case turn(chatID: UUID, running: Bool, followUps: [String], issue: String?)
}

/// Who may use the Mac's assistant from a phone: only a phone signed in to the Mac's active rider. Unlike watching a
/// ride, a phone that says no account gets nothing: the chats and plan are that rider's.
nonisolated public enum AssistantRemoteAccess {
  public static func allows(phone: String?, rider: String?) -> Bool {
    guard let phone, let rider else { return false }
    return phone == rider
  }
}

/// A link crosses the wire as its zephyr:// URL.
extension ZephyrLink: Codable {
  public init(from decoder: Decoder) throws {
    let text = try decoder.singleValueContainer().decode(String.self)
    guard let url = URL(string: text), let link = ZephyrLink(url: url) else {
      throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Not a zephyr link: \(text)"))
    }
    self = link
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(url.absoluteString)
  }
}
