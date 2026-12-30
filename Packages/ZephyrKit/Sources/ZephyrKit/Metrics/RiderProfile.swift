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
  /// Threshold from the rider's hand-set FTP rather than the 20-minute best.
  public var isHandSet = false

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
  /// The table the scores were read against: women's, or men's by default.
  public var sex: Sex = .male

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
  /// Coggan's table, women's rows at the same anchors.
  static let womensReference: [PowerDimension: ClosedRange<Double>] = [
    .neuromuscular: 9.29...19.42, .anaerobic: 5.03...9.29, .map: 2.26...6.74, .ftp: 1.83...5.69,
  ]
  static func reference(for sex: Sex) -> [PowerDimension: ClosedRange<Double>] {
    sex == .female ? womensReference : reference
  }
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
  /// Uphill ability scales with W/kg and level-ground ability with W·kg^-0.32.
  static let levelMassExponent = 0.32
  /// The reference adult's mass, at which the two scalings read the same.
  static func referenceMassKg(for sex: Sex) -> Double { sex == .female ? 60 : 73 }

  /// The profile from rides in the window ending `now`. `ftp` is the rider's FTP from settings or the estimate (nil when
  /// unknown); a 20-minute best well under it wasn't all-out. `handSetFTP` is the rider's own FTP and when they set it:
  /// threshold reads it instead of the 20-minute best when it's newer.
  public static func assess(activities: [Activity], weightKg: Double, ftp: Double?, sex: Sex? = nil,
                            handSetFTP: (watts: Double, date: Date)? = nil, now: Date) -> RiderProfile {
    let since = now.addingTimeInterval(-Double(windowDays) * 86_400)
    var bests: [PowerDimension: (watts: Double, date: Date)] = [:]
    for activity in activities where activity.startDate >= since && activity.startDate <= now {
      for dimension in PowerDimension.allCases {
        guard let watts = activity.meanMax?[dimension.duration], watts > 0,
              watts > bests[dimension]?.watts ?? 0 else { continue }
        bests[dimension] = (watts, activity.startDate)
      }
    }
    return assess(bests: bests, weightKg: weightKg, ftp: ftp, sex: sex, handSetFTP: handSetFTP, now: now)
  }

  static func assess(bests: [PowerDimension: (watts: Double, date: Date)], weightKg: Double, ftp: Double?,
                     sex: Sex? = nil, handSetFTP: (watts: Double, date: Date)? = nil, now: Date) -> RiderProfile {
    let mass = max(weightKg, 30)
    let sex = sex ?? .male
    let table = reference(for: sex)
    var missing: [PowerDimension] = []
    var scores: [DimensionScore] = []
    // Threshold first: every other dimension reads against it. A hand-set FTP newer than the 20-minute best replaces it.
    var bests = bests
    if let twenty = bests[.ftp] { bests[.ftp] = (twenty.watts * FitnessTest.twentyMinuteFactor, twenty.date) }
    var handSet = false
    if let handSetFTP, handSetFTP.watts > 0, handSetFTP.date <= now,
       bests[.ftp].map({ handSetFTP.date > $0.date }) ?? true {
      bests[.ftp] = handSetFTP
      handSet = true
    }
    let profileFTP = bests[.ftp]?.watts
    if !handSet, let profileFTP, let ftp, profileFTP < ftp * 0.9 { missing.append(.ftp) }
    for dimension in PowerDimension.allCases {
      guard let best = bests[dimension] else {
        if !missing.contains(dimension) { missing.append(dimension) }
        continue
      }
      let watts = best.watts
      let ratio = profileFTP.map { watts / $0 } ?? 0
      if let floor = maximalFloor[dimension], profileFTP != nil, ratio < floor { missing.append(dimension) }
      let range = table[dimension] ?? 0...1
      let perKg = watts / mass
      scores.append(DimensionScore(
        dimension: dimension, watts: watts, wattsPerKg: perKg, ratioToFTP: ratio,
        rawScore: (perKg - range.lowerBound) / (range.upperBound - range.lowerBound) * 100, date: best.date,
        isHandSet: dimension == .ftp && handSet))
    }
    missing = PowerDimension.allCases.filter(missing.contains)
    guard missing.isEmpty else {
      return RiderProfile(scores: scores, missing: missing, type: nil, confidence: nil, strengths: [], limiter: nil,
                          sex: sex)
    }
    let raw = Dictionary(uniqueKeysWithValues: scores.map { ($0.dimension, $0.rawScore) })
    // Summed in dimension order: a dictionary's own order changes per launch, and with it the mean's last bits.
    let mean = scores.map(\.rawScore).reduce(0, +) / Double(raw.count)
    let delta = raw.mapValues { $0 - mean }
    let ordered = PowerDimension.allCases.sorted { delta[$0, default: 0] > delta[$1, default: 0] }
    let spread = (raw.values.max() ?? 0) - (raw.values.min() ?? 0)
    let strengths = spread < allrounderSpread ? [] : ordered.filter { delta[$0, default: 0] >= strengthMargin }
    let limiter = spread < limiterSpread ? nil : ordered.last
    let sustained = sustainedType(ftpWatts: profileFTP ?? 0, weightKg: mass, sex: sex)
    let (type, lead) = classify(delta: delta, spread: spread, sustained: sustained)
    var confidence: ProfileConfidence = type == .allrounder
      ? (spread < limiterSpread ? .high : .moderate)
      : (lead >= highLead ? .high : lead >= moderateLead ? .moderate : .low)
    let stale = now.addingTimeInterval(-Double(staleDays) * 86_400)
    if scores.contains(where: { $0.date < stale }), confidence > .low {
      confidence = ProfileConfidence(rawValue: confidence.rawValue - 1) ?? .low
    }
    return RiderProfile(scores: scores, missing: [], type: type, confidence: confidence, strengths: strengths,
                        limiter: limiter, sex: sex)
  }

  /// Climber or time trialist: sustained power per kg (uphill) against per kg^0.32 (level ground), the latter put in
  /// W/kg at the reference adult's mass so the two read on one scale.
  static func sustainedType(ftpWatts: Double, weightKg: Double, sex: Sex) -> RiderType {
    let uphill = ftpWatts / weightKg
    let level = ftpWatts / pow(weightKg, levelMassExponent) / pow(referenceMassKg(for: sex), 1 - levelMassExponent)
    return uphill >= level ? .climber : .timeTrialist
  }

  /// The type from the strongest dimension against the rider's own mean, and its lead in points over the nearest
  /// dimension that would make a different type.
  static func classify(delta: [PowerDimension: Double], spread: Double, sustained: RiderType) -> (RiderType, Double) {
    guard spread >= allrounderSpread else { return (.allrounder, allrounderSpread - spread) }
    let nm = delta[.neuromuscular, default: 0], ac = delta[.anaerobic, default: 0]
    let map = delta[.map, default: 0], ftp = delta[.ftp, default: 0]
    switch max(nm, ac, map, ftp) {
    case nm: return (.sprinter, nm - max(ac, map, ftp))
    case ac: return (.puncheur, ac - max(nm, ftp))
    case map: return ac >= ftp ? (.puncheur, min(map - nm, ac - ftp)) : (sustained, min(map - nm, ftp - ac))
    default: return (sustained, ftp - max(nm, ac))
    }
  }
}
