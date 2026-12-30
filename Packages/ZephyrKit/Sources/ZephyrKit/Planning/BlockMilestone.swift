import Foundation

/// The next landmark in the block for the rider to aim at: the coming recovery week or the next fitness test, from Today's answer.
public struct BlockMilestone: Codable, Hashable, Sendable {
  public enum Kind: String, Codable, Hashable, Sendable { case recoveryWeek, test }

  public let kind: Kind
  /// The recovery week's Monday or the test's day.
  public let date: Date
  /// "Recovery week" or the test's name.
  public let name: String
  public let sessionID: String?

  public init(kind: Kind, date: Date, name: String, sessionID: String?) {
    self.kind = kind
    self.date = date
    self.name = name
    self.sessionID = sessionID
  }
}
