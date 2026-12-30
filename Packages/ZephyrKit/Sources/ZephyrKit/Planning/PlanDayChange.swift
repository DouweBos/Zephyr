import Foundation

/// A day "Shape my training" rewrote: its planned sessions before and after, as the backend's answer lists them.
public struct PlanDayChange: Codable, Hashable, Sendable, Identifiable {
  public let date: Date
  public let before: [String]
  public let after: [String]
  /// The day's first planned session after the change, for opening it; nil when the day is now a rest day.
  public var sessionID: String?
  public var id: Date { date }

  public init(date: Date, before: [String], after: [String], sessionID: String? = nil) {
    self.date = date
    self.before = before
    self.after = after
    self.sessionID = sessionID
  }
}
