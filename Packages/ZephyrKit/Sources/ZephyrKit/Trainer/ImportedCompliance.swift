import Foundation

/// Scores a ride recorded elsewhere (Strava, Garmin) against its planned workout with the same rules as a ride in
/// Zephyr: the workout is laid over the power stream where it fits best, then each second is booked against its step.
public enum ImportedCompliance {
  /// Offsets are tried this far apart, then the best is refined to the second.
  public static let coarseStepSec = 5
  /// A ride shorter than this share of the workout isn't scored: too little of it was ridden to judge.
  public static let minimumCoverage = 0.5

  public static func score(
    _ activity: Activity, template: WorkoutTemplate, variant: RideVariant, ftp: Double, plannedTSS: Double?
  ) -> WorkoutCompliance? {
    guard activity.sport.isRide, activity.compliance == nil, ftp > 0, let streams = activity.streams,
      let power = perSecond(streams)
    else { return nil }
    let intervals = WorkoutPlayer(template: template, ftp: ftp, variant: variant).intervals
    var targets: [Double?] = []
    for interval in intervals {
      for offset in 0..<interval.durationSec {
        targets.append(interval.freeRide ? nil : interval.target(at: offset))
      }
    }
    guard !targets.isEmpty, Double(power.count) >= Double(targets.count) * minimumCoverage else { return nil }
    let start = bestOffset(power: power, targets: targets)
    var tracker = ComplianceTracker()
    var window: [Double] = []
    var second = 0
    for interval in intervals {
      for offset in 0..<interval.durationSec {
        defer { second += 1 }
        let index = start + second
        guard index < power.count else { continue }
        window.append(power[index])
        tracker.record(power: power[index], interval: interval, target: interval.freeRide ? nil : interval.target(at: offset))
      }
    }
    let actualTSS = TrainingLoad.normalizedPower(window).map { TrainingLoad.tss(durationSec: window.count, normalizedPower: $0, ftp: ftp) }
    return tracker.compliance(actualTSS: actualTSS, plannedTSS: plannedTSS,
                              timeInZone: TrainingSummary.timeInZones(power: window, ftp: ftp))
  }

  /// The stream as one value a second from its start; gaps (auto-pause) read as zero.
  static func perSecond(_ streams: ActivityStreams) -> [Double]? {
    guard let power = streams.power, !power.isEmpty, power.count == streams.time.count,
      let first = streams.time.first, let last = streams.time.last, last >= first
    else { return nil }
    var series = [Double](repeating: 0, count: last - first + 1)
    for (time, watts) in zip(streams.time, power) { series[time - first] = watts }
    return series
  }

  /// Where the workout starts in the ride: the offset with the least squared error between power and target.
  static func bestOffset(power: [Double], targets: [Double?]) -> Int {
    let latest = max(0, power.count - targets.count)
    func error(_ start: Int) -> Double {
      var sum = 0.0
      for (k, target) in targets.enumerated() {
        guard let target else { continue }
        let watts = start + k < power.count ? power[start + k] : 0
        sum += (watts - target) * (watts - target)
      }
      return sum
    }
    var best = 0
    var bestError = Double.infinity
    for start in stride(from: 0, through: latest, by: coarseStepSec) {
      let e = error(start)
      if e < bestError { (best, bestError) = (start, e) }
    }
    for start in max(0, best - coarseStepSec + 1)...min(latest, best + coarseStepSec - 1) {
      let e = error(start)
      if e < bestError { (best, bestError) = (start, e) }
    }
    return best
  }
}
