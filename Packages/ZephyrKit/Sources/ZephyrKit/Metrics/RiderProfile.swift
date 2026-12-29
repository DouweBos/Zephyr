import Foundation

/// One of the four durations a power profile reads: sprint, anaerobic capacity, maximal aerobic power and threshold.
public enum PowerDimension: String, Codable, CaseIterable, Sendable, Identifiable {
  case neuromuscular, anaerobic, map, ftp

  public var id: String { rawValue }

  /// The best effort the dimension reads, in seconds; threshold reads the 20-minute best.
  public var duration: Int {
    switch self {
    case .neuromuscular: 5
    case .anaerobic: 60
    case .map: 300
    case .ftp: 1200
    }
  }

  public var title: String {
    switch self {
    case .neuromuscular: "Sprint"
    case .anaerobic: "Anaerobic"
    case .map: "VO2max"
    case .ftp: "Threshold"
    }
  }

  /// The duration as the card labels it.
  public var durationLabel: String {
    switch self {
    case .neuromuscular: "5 s"
    case .anaerobic: "1 min"
    case .map: "5 min"
    case .ftp: "FTP"
    }
  }

  /// What to ride to fill this dimension in.
  public var effortToComplete: String {
    switch self {
    case .neuromuscular: "an all-out 5-second sprint"
    case .anaerobic: "an all-out 1-minute effort"
    case .map: "an all-out 5-minute effort"
    case .ftp: "an all-out 20-minute effort or an FTP test"
    }
  }

  /// The zone-nudge focus that trains this dimension, for "Train my limiter".
  public var focus: NudgeFocus {
    switch self {
    case .neuromuscular, .anaerobic: .anaerobic
    case .map: .vo2max
    case .ftp: .threshold
    }
  }
}

public enum RiderType: String, Codable, Sendable, CaseIterable {
  case sprinter, puncheur, climber, timeTrialist, allrounder

  public var title: String {
    switch self {
    case .sprinter: "Sprinter"
    case .puncheur: "Puncheur"
    case .climber: "Climber"
    case .timeTrialist: "Time trialist"
    case .allrounder: "All-rounder"
    }
  }

  public var explanation: String {
    switch self {
    case .sprinter: "Your sprint stands out: made for fast finishes and short, explosive efforts."
    case .puncheur: "Your 1 to 5 minute power stands out: made for short climbs, attacks and breaks."
    case .climber: "Strong sustained power for your weight: made for long climbs."
    case .timeTrialist: "Strong sustained power in watts: made for time trials and long flat efforts."
    case .allrounder: "No duration stands out: at home on most terrain."
    }
  }

  public var symbol: String {
    switch self {
    case .sprinter: "bolt.fill"
    case .puncheur: "flame.fill"
    case .climber: "mountain.2.fill"
    case .timeTrialist: "stopwatch.fill"
    case .allrounder: "circle.grid.cross.fill"
    }
  }
}

/// How far the rider's curve carries the type.
public enum ProfileConfidence: Int, Codable, Sendable, Comparable {
  case low, moderate, high

  public var title: String {
    switch self {
    case .low: "Low confidence"
    case .moderate: "Moderate confidence"
    case .high: "High confidence"
    }
  }

  public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// One dimension of the rider's profile.
public struct DimensionScore: Hashable, Sendable, Identifiable {
  public let dimension: PowerDimension
  /// The best effort's watts; for threshold, FTP from the 20-minute best.
  public let watts: Double
  public let wattsPerKg: Double
  /// Watts over the profile's FTP: 1 for threshold.
  public let ratioToFTP: Double
  /// Where the W/kg sits from average untrained (0) to world champion (100), unclamped.
  public let rawScore: Double
  public let date: Date

  public var id: PowerDimension { dimension }
  /// 0–100, as shown.
  public var score: Int { Int(min(100, max(0, rawScore)).rounded()) }
}

/// The rider's power profile: four dimension scores against population reference values, the rider type their pattern
/// suggests, its strengths and limiter, and how far the data carries it.
public struct RiderProfile: Hashable, Sendable {
  public let scores: [DimensionScore]
  /// Dimensions with no recent maximal effort; the type needs all four.
  public let missing: [PowerDimension]
  public let type: RiderType?
  public let confidence: ProfileConfidence?
  public let strengths: [PowerDimension]
  public let limiter: PowerDimension?

  public var isComplete: Bool { missing.isEmpty }
  public func score(_ dimension: PowerDimension) -> DimensionScore? { scores.first { $0.dimension == dimension } }

  /// The curve read over the last 90 days.
  public static let windowDays = 90
  /// Bests older than this lower the confidence a step: fitness moves in six weeks.
  public static let staleDays = 42
  /// Coggan's table, men's: average untrained (0) and world champion (100) W/kg for 5 s, 1 min, 5 min and FTP.
  static let reference: [PowerDimension: ClosedRange<Double>] = [
    .neuromuscular: 11.26...25.18, .anaerobic: 6.10...11.50, .map: 2.74...7.60, .ftp: 2.22...6.60,
  ]
  /// A best under this multiple of FTP was almost certainly not all-out: below the lowest ratio on Coggan's table.
  static let maximalFloor: [PowerDimension: Double] = [.neuromuscular: 2.5, .anaerobic: 1.5, .map: 1.1]
  /// A profile whose scores sit within this many points of each other is an all-rounder: about one category band.
  static let allrounderSpread = 10.0
  /// A strength stands this many points above the rider's own mean; the limiter needs at least this spread.
  static let strengthMargin = 5.0
  static let limiterSpread = 6.0
  /// Lead of the type's dimension over the next type's, in points, for high and moderate confidence.
  static let highLead = 10.0
  static let moderateLead = 5.0
  /// Climbers and time trialists both lead on sustained power; at or under this mass W/kg rules, above it watts.
  static let referenceMassKg = 70.0

  /// The profile from rides in the window ending `now`. `ftp` is the rider's FTP from settings or the estimate (nil when
  /// unknown); a 20-minute best well under it wasn't all-out.
  public static func assess(activities: [Activity], weightKg: Double, ftp: Double?, now: Date) -> RiderProfile {
    let since = now.addingTimeInterval(-Double(windowDays) * 86_400)
    var bests: [PowerDimension: (watts: Double, date: Date)] = [:]
    for activity in activities where activity.startDate >= since && activity.startDate <= now {
      for dimension in PowerDimension.allCases {
        guard let watts = activity.meanMax?[dimension.duration], watts > 0,
              watts > bests[dimension]?.watts ?? 0 else { continue }
        bests[dimension] = (watts, activity.startDate)
      }
    }
    return assess(bests: bests, weightKg: weightKg, ftp: ftp, now: now)
  }

  static func assess(bests: [PowerDimension: (watts: Double, date: Date)], weightKg: Double, ftp: Double?,
                     now: Date) -> RiderProfile {
    let mass = max(weightKg, 30)
    var missing: [PowerDimension] = []
    var scores: [DimensionScore] = []
    // Threshold first: every other dimension reads against it.
    let profileFTP = bests[.ftp].map { $0.watts * FitnessTest.twentyMinuteFactor }
    if let profileFTP, let ftp, profileFTP < ftp * 0.9 { missing.append(.ftp) }
    for dimension in PowerDimension.allCases {
      guard let best = bests[dimension] else {
        if !missing.contains(dimension) { missing.append(dimension) }
        continue
      }
      let watts = dimension == .ftp ? best.watts * FitnessTest.twentyMinuteFactor : best.watts
      let ratio = profileFTP.map { watts / $0 } ?? 0
      if let floor = maximalFloor[dimension], profileFTP != nil, ratio < floor { missing.append(dimension) }
      let range = reference[dimension] ?? 0...1
      let perKg = watts / mass
      scores.append(DimensionScore(
        dimension: dimension, watts: watts, wattsPerKg: perKg, ratioToFTP: ratio,
        rawScore: (perKg - range.lowerBound) / (range.upperBound - range.lowerBound) * 100, date: best.date))
    }
    missing = PowerDimension.allCases.filter(missing.contains)
    guard missing.isEmpty else {
      return RiderProfile(scores: scores, missing: missing, type: nil, confidence: nil, strengths: [], limiter: nil)
    }
    let raw = Dictionary(uniqueKeysWithValues: scores.map { ($0.dimension, $0.rawScore) })
    let mean = raw.values.reduce(0, +) / Double(raw.count)
    let delta = raw.mapValues { $0 - mean }
    let ordered = PowerDimension.allCases.sorted { delta[$0, default: 0] > delta[$1, default: 0] }
    let spread = (raw.values.max() ?? 0) - (raw.values.min() ?? 0)
    let strengths = spread < allrounderSpread ? [] : ordered.filter { delta[$0, default: 0] >= strengthMargin }
    let limiter = spread < limiterSpread ? nil : ordered.last
    let (type, lead) = classify(delta: delta, spread: spread, weightKg: mass)
    var confidence: ProfileConfidence = type == .allrounder
      ? (spread < limiterSpread ? .high : .moderate)
      : (lead >= highLead ? .high : lead >= moderateLead ? .moderate : .low)
    let stale = now.addingTimeInterval(-Double(staleDays) * 86_400)
    if scores.contains(where: { $0.date < stale }), confidence > .low {
      confidence = ProfileConfidence(rawValue: confidence.rawValue - 1) ?? .low
    }
    return RiderProfile(scores: scores, missing: [], type: type, confidence: confidence, strengths: strengths,
                        limiter: limiter)
  }

  /// The type from the strongest dimension against the rider's own mean, and its lead in points over the nearest
  /// dimension that would make a different type.
  static func classify(delta: [PowerDimension: Double], spread: Double, weightKg: Double) -> (RiderType, Double) {
    guard spread >= allrounderSpread else { return (.allrounder, allrounderSpread - spread) }
    let nm = delta[.neuromuscular, default: 0], ac = delta[.anaerobic, default: 0]
    let map = delta[.map, default: 0], ftp = delta[.ftp, default: 0]
    let sustained: RiderType = weightKg <= referenceMassKg ? .climber : .timeTrialist
    switch max(nm, ac, map, ftp) {
    case nm: return (.sprinter, nm - max(ac, map, ftp))
    case ac: return (.puncheur, ac - max(nm, ftp))
    case map: return ac >= ftp ? (.puncheur, min(map - nm, ac - ftp)) : (sustained, min(map - nm, ftp - ac))
    default: return (sustained, ftp - max(nm, ac))
    }
  }
}
