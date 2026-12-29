import Foundation

/// The phone's copy of the Mac's assistant, built from the events the Mac sends: its state, saved chats and the open
/// chat's transcript. The phone keeps nothing past the link; the chats live on the Mac.
nonisolated public struct AssistantRemoteTranscript: Hashable, Sendable {
  public private(set) var state: AssistantRemoteState?
  public private(set) var chats: [AssistantRemoteChat] = []
  public private(set) var chatID: UUID?
  public private(set) var title = "New Chat"
  public private(set) var items: [AssistantRemoteItem] = []
  public private(set) var isRunning = false
  public private(set) var followUps: [String] = []
  public private(set) var issue: String?

  public init() {}

  public var canAsk: Bool {
    if case .available = state { true } else { false }
  }

  public mutating func apply(_ event: AssistantRemoteEvent) {
    switch event {
    case .state(let state): self.state = state
    case .chats(let chats): self.chats = chats.sorted { $0.updatedAt > $1.updatedAt }
    case .chat(let id, let title):
      chatID = id
      self.title = title
      items = []
      isRunning = false
      followUps = []
      issue = nil
    case .item(let chatID, let item):
      guard chatID == self.chatID else { return }
      if let index = items.firstIndex(where: { $0.id == item.id }) { items[index] = item } else { items.append(item) }
    case .turn(let chatID, let running, let followUps, let issue):
      guard chatID == self.chatID else { return }
      isRunning = running
      self.followUps = running ? [] : followUps
      self.issue = issue
    }
  }

  /// A fresh chat on the phone; the Mac starts it with the first question.
  public mutating func startFresh() {
    chatID = nil
    title = "New Chat"
    items = []
    isRunning = false
    followUps = []
    issue = nil
  }

  /// The link went: nothing more arrives, so a turn shown as running is left as it was and asking waits for the Mac.
  public mutating func lostMac() {
    state = nil
    isRunning = false
  }
}
