import Foundation

/// How closely a ride followed its workout: each work interval's average power against its target, and the load ridden
/// against the load planned.
public struct WorkoutCompliance: Hashable, Sendable {
  public struct Interval: Hashable, Sendable {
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
  }

  /// The work intervals ridden for at least `minimumSec`, in order.
  public let intervals: [Interval]
  /// Load ridden over load planned, when both are known.
  public let loadRatio: Double?

  public init(intervals: [Interval], loadRatio: Double?) {
    self.intervals = intervals
    self.loadRatio = loadRatio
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
public struct ComplianceTracker: Hashable, Sendable {
  private struct Entry: Hashable, Sendable {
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
      ?? Entry(counts: interval.kind == .interval || interval.kind == .steady, allOut: interval.allOut)
    entry.seconds += 1
    entry.power += power ?? 0
    entry.target += target
    entries[interval.index] = entry
  }

  /// The average power so far in an interval.
  public func averageWatts(in index: Int) -> Double? {
    entries[index].flatMap { $0.seconds > 0 ? $0.power / Double($0.seconds) : nil }
  }

  public func compliance(actualTSS: Double?, plannedTSS: Double?) -> WorkoutCompliance {
    let intervals = entries.sorted { $0.key < $1.key }.compactMap { index, entry -> WorkoutCompliance.Interval? in
      guard entry.counts, entry.seconds >= WorkoutCompliance.minimumSec else { return nil }
      return .init(index: index, seconds: entry.seconds, averageWatts: entry.power / Double(entry.seconds),
                   targetWatts: entry.target / Double(entry.seconds), allOut: entry.allOut)
    }
    let ratio: Double? = if let actualTSS, let plannedTSS, plannedTSS > 0 { actualTSS / plannedTSS } else { nil }
    return WorkoutCompliance(intervals: intervals, loadRatio: ratio)
  }
}

extension WorkoutPlayer {
  /// The watts the rider is asked for now: the target, or for an all-out step the effort it's expected to take.
  public var askedWatts: Double? {
    guard let current else { return nil }
    if let targetWatts { return Double(targetWatts) }
    return current.target(at: position - current.startSec) * intensity
  }
}
