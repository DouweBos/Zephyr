import Foundation

/// How closely a ride followed its workout: each work interval's average power against its target, and the load ridden
/// against the load planned.
public struct WorkoutCompliance: Codable, Hashable, Sendable {
  public struct Interval: Codable, Hashable, Sendable {
    public let index: Int
    public let seconds: Int
    public let averageWatts: Double
    public let targetWatts: Double
    public let allOut: Bool

    public init(index: Int, seconds: Int, averageWatts: Double, targetWatts: Double, allOut: Bool) {
      self.index = index
      self.seconds = seconds
      self.averageWatts = averageWatts
      self.targetWatts = targetWatts
      self.allOut = allOut
    }

    /// Average over target: all-out steps count against the effort they were expected to take.
    public var ratio: Double { targetWatts > 0 ? averageWatts / targetWatts : 0 }
    /// Within `band` of the target; an all-out step only needs to reach its lower edge.
    public var isHit: Bool { allOut ? ratio >= WorkoutCompliance.band.lowerBound : WorkoutCompliance.band.contains(ratio) }
    /// How close to the target, 0–1: the smaller of average/target and target/average, so 10% under and 10% over
    /// both lose about a tenth; an all-out step scores full once it reaches the band's lower edge.
    public var score: Double {
      guard ratio > 0 else { return 0 }
      return allOut ? min(1, ratio / WorkoutCompliance.band.lowerBound) : min(ratio, 1 / ratio)
    }
  }

  /// The work intervals ridden for at least `minimumSec`, in order.
  public let intervals: [Interval]
  /// Load ridden over load planned, when both are known.
  public let loadRatio: Double?
  /// The workout's load as planned and as ridden (its own part, inside a longer ride).
  public let plannedTSS: Double?
  public let actualTSS: Double?
  /// Seconds the workout spent in each power zone (1–7).
  public let timeInZone: [Int: Int]

  public init(intervals: [Interval], loadRatio: Double?, plannedTSS: Double? = nil, actualTSS: Double? = nil,
              timeInZone: [Int: Int] = [:]) {
    self.intervals = intervals
    self.loadRatio = loadRatio
    self.plannedTSS = plannedTSS
    self.actualTSS = actualTSS
    self.timeInZone = timeInZone
  }

  /// Compliance as a share: each work interval's score weighted by its seconds; nil without work intervals.
  public var score: Double? {
    let seconds = intervals.reduce(0) { $0 + $1.seconds }
    guard seconds > 0 else { return nil }
    return intervals.reduce(0) { $0 + $1.score * Double($1.seconds) } / Double(seconds)
  }

  /// An interval is hit when its average lands within 10% of its target.
  public static let band = 0.9...1.1
  /// Load within 80–120% of plan reads as done as planned.
  public static let loadBand = 0.8...1.2
  /// Intervals cut shorter than this by a skip don't count.
  public static let minimumSec = 30

  public var hit: Int { intervals.filter(\.isHit).count }
  public var isLoadAsPlanned: Bool { loadRatio.map { Self.loadBand.contains($0) } ?? true }
}

/// Collects each second's power against the interval it was ridden in, so skips and intensity changes are judged as
/// ridden; the ride's live views read the current interval's average from it.
public struct ComplianceTracker: Codable, Hashable, Sendable {
  private struct Entry: Codable, Hashable, Sendable {
    var seconds = 0
    var power = 0.0
    var target = 0.0
    var counts: Bool
    var allOut: Bool
  }

  private var entries: [Int: Entry] = [:]

  public init() {}

  /// One second ridden at `power` in `interval`, whose target (or expected all-out effort) was `target` watts.
  public mutating func record(power: Double?, interval: ResolvedInterval?, target: Double?) {
    guard let interval, let target else { return }
    var entry = entries[interval.index]
      ?? Entry(counts: (interval.kind == .interval || interval.kind == .steady || interval.kind == .ramp) && !interval.freeRide, allOut: interval.allOut)
    entry.seconds += 1
    entry.power += power ?? 0
    entry.target += target
    entries[interval.index] = entry
  }

  /// The average power so far in an interval.
  public func averageWatts(in index: Int) -> Double? {
    entries[index].flatMap { $0.seconds > 0 ? $0.power / Double($0.seconds) : nil }
  }

  public func compliance(actualTSS: Double?, plannedTSS: Double?, timeInZone: [Int: Int] = [:]) -> WorkoutCompliance {
    let intervals = entries.sorted { $0.key < $1.key }.compactMap { index, entry -> WorkoutCompliance.Interval? in
      guard entry.counts, entry.seconds >= WorkoutCompliance.minimumSec else { return nil }
      return .init(index: index, seconds: entry.seconds, averageWatts: entry.power / Double(entry.seconds),
                   targetWatts: entry.target / Double(entry.seconds), allOut: entry.allOut)
    }
    let ratio: Double? = if let actualTSS, let plannedTSS, plannedTSS > 0 { actualTSS / plannedTSS } else { nil }
    return WorkoutCompliance(intervals: intervals, loadRatio: ratio, plannedTSS: plannedTSS, actualTSS: actualTSS, timeInZone: timeInZone)
  }
}

extension WorkoutPlayer {
  /// The watts the rider is asked for now: the target, or for an all-out step the effort it's expected to take; a free
  /// ride asks for nothing.
  public var askedWatts: Double? {
    guard let current, !current.freeRide else { return nil }
    if let targetWatts { return Double(targetWatts) }
    return current.target(at: position - current.startSec) * intensity
  }
}
