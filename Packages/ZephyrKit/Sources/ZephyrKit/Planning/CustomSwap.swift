import Foundation

/// What swapping a workout in for a planned session would do to the day and the week (`POST /api/plan/preview`).
public struct CustomSwapPreview: Codable, Hashable, Sendable {
  public struct Side: Codable, Hashable, Sendable {
    public let name: String
    public let tss: Double
    public let minutes: Int
    public let isKey: Bool
    /// Seconds in each power zone, Z1 to Z7; all zero for strength.
    public let zoneSeconds: [Int]
  }

  public let planned: Side
  public let replacement: Side
  public let weekTSSBefore: Double
  public let weekTSSAfter: Double
  public let weekTarget: Double
  /// What the planner warns about, as sentences.
  public let warnings: [String]

  public var tssDelta: Double { replacement.tss - planned.tss }
  public var minutesDelta: Int { replacement.minutes - planned.minutes }
  public var zoneDeltaSeconds: [Int] { zip(replacement.zoneSeconds, planned.zoneSeconds).map { $0 - $1 } }
}
