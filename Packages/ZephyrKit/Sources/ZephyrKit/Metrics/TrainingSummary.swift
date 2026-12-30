import Foundation

/// Totals for a stretch of time.
public struct ActivityTotals: Codable, Hashable, Sendable {
  public var activities = 0
  public var seconds = 0
  public var distanceM = 0.0
  public var elevationM = 0.0
  public var tss = 0.0

  public init() {}
}

/// Where fitness is heading over the last few weeks.
public struct FitnessTrend: Codable, Hashable, Sendable {
  public enum Direction: String, Codable, Sendable { case improving, holding, dropping }

  public let direction: Direction
  /// Fitness points gained (or lost) over the window.
  public let change: Double

  public var headline: String {
    switch direction {
    case .improving: "Your fitness is improving"
    case .holding: "Your fitness is holding"
    case .dropping: "Your fitness is dropping"
    }
  }
}

/// A duration where the recent best beats everything before it.
public struct PowerRecord: Codable, Hashable, Sendable, Identifiable {
  public let seconds: Int
  public let watts: Double
  public let previous: Double

  public init(seconds: Int, watts: Double, previous: Double) {
    self.seconds = seconds
    self.watts = watts
    self.previous = previous
  }

  public var id: Int { seconds }
}

/// What a ride and its summary count live: time in zones and new bests.
public enum TrainingSummary {
  /// Seconds per power zone (1–7). Power streams count second by second; a ride without one counts by its planned
  /// workout's steps when it has one and no heart rate (with heart rate it counts in the heart-rate zones alone), else
  /// wholly in the zone of its intensity factor.
  public static func timeInZones(
    _ activities: [Activity], ftp: Double, plannedSteps: (Activity) -> [WorkoutStep]? = { _ in nil }
  ) -> [Int: Int] {
    guard ftp > 0 else { return [:] }
    var zones: [Int: Int] = [:]
    func add(_ fraction: Double, _ seconds: Int) { zones[PowerZones.zone(forFraction: fraction).index, default: 0] += seconds }
    for activity in activities where activity.sport.isRide {
      if let power = activity.streams?.power, !power.isEmpty {
        for watts in power where watts > 0 { add(watts / ftp, 1) }
      } else if !activity.hasHeartRate, let steps = plannedSteps(activity) {
        for step in steps { add(step.target, step.durationSec) }
      } else if let np = activity.normalizedPower ?? activity.avgPower, np > 0 {
        add(np / ftp, activity.movingSec ?? activity.durationSec)
      }
    }
    return zones
  }

  /// Seconds per heart-rate zone (1–5) against threshold HR: the stream second by second, else the whole moving time in
  /// the zone of the average.
  public static func timeInHeartRateZones(_ activities: [Activity], thresholdHR: Double) -> [Int: Int] {
    guard thresholdHR > 0 else { return [:] }
    var zones: [Int: Int] = [:]
    for activity in activities where activity.sport.isRide {
      if let heart = activity.streams?.heartRate, heart.contains(where: { $0 > 0 }) {
        zones.merge(timeInHeartRateZones(heartRate: heart, thresholdHR: thresholdHR), uniquingKeysWith: +)
      } else if let average = activity.avgHeartRate, average > 0 {
        zones[heartRateZone(average / thresholdHR), default: 0] += activity.movingSec ?? activity.durationSec
      }
    }
    return zones
  }

  public static func timeInHeartRateZones(heartRate: some Sequence<Double>, thresholdHR: Double) -> [Int: Int] {
    guard thresholdHR > 0 else { return [:] }
    var zones: [Int: Int] = [:]
    for bpm in heartRate where bpm > 0 { zones[heartRateZone(bpm / thresholdHR), default: 0] += 1 }
    return zones
  }

  static func heartRateZone(_ fraction: Double) -> Int {
    HeartRateZones.all.last { fraction >= $0.lower }?.index ?? 1
  }

  /// Seconds per power zone (1–7) of a power stream, for one ride or part of one.
  public static func timeInZones(power: some Sequence<Double>, ftp: Double) -> [Int: Int] {
    guard ftp > 0 else { return [:] }
    var zones: [Int: Int] = [:]
    for watts in power where watts > 0 { zones[PowerZones.zone(forFraction: watts / ftp).index, default: 0] += 1 }
    return zones
  }

  public static let recordDurations = [5, 60, 300, 1200, 3600]

  /// Durations where the best since `since` beats every earlier ride; needs earlier history to compare with.
  public static func records(_ activities: [Activity], since: Date) -> [PowerRecord] {
    let recent = PowerCurve.curve(for: activities, since: since)
    let before = PowerCurve.merge(activities.filter { $0.startDate < since }.compactMap(\.meanMax))
    return recordDurations.compactMap { seconds in
      guard let watts = recent[seconds], let previous = before[seconds], watts > previous else { return nil }
      return PowerRecord(seconds: seconds, watts: watts, previous: previous)
    }
  }

}

extension Activity {
  /// A heart-rate stream or at least an average.
  public var hasHeartRate: Bool {
    (streams?.heartRate?.contains { $0 > 0 } ?? false) || (avgHeartRate ?? 0) > 0
  }
}
