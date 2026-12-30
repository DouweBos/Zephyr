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

extension WorkoutTemplate {
  /// Seconds in each power zone, Z1 to Z7, as a perfect execution would ride them; ramps are read every 10 s.
  public func zoneSeconds(for variant: RideVariant = .indoor) -> [Int] {
    var seconds = Array(repeating: 0, count: PowerZones.all.count)
    for step in steps(for: variant) {
      guard step.isRamp else {
        seconds[PowerZones.zone(forFraction: step.allOut ? 2.0 : step.target).index - 1] += step.durationSec
        continue
      }
      var t = 0
      while t < step.durationSec {
        let dt = min(10, step.durationSec - t)
        let fraction = step.powerLow + (step.powerHigh - step.powerLow) * (Double(t) + Double(dt) / 2) / Double(step.durationSec)
        seconds[PowerZones.zone(forFraction: fraction).index - 1] += dt
        t += dt
      }
    }
    return seconds
  }
}
