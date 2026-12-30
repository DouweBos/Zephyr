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
public struct DimensionScore: Codable, Hashable, Sendable, Identifiable {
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

  public init(dimension: PowerDimension, watts: Double, wattsPerKg: Double, ratioToFTP: Double, rawScore: Double,
              date: Date, isHandSet: Bool = false) {
    self.dimension = dimension
    self.watts = watts
    self.wattsPerKg = wattsPerKg
    self.ratioToFTP = ratioToFTP
    self.rawScore = rawScore
    self.date = date
    self.isHandSet = isHandSet
  }

  public var id: PowerDimension { dimension }
  /// 0–100, as shown.
  public var score: Int { Int(min(100, max(0, rawScore)).rounded()) }
}

/// The rider's power profile: four dimension scores against population reference values, the rider type their pattern
/// suggests, its strengths and limiter, and how far the data carries it.
public struct RiderProfile: Codable, Hashable, Sendable {
  public let scores: [DimensionScore]
  /// Dimensions with no recent maximal effort; the type needs all four.
  public let missing: [PowerDimension]
  public let type: RiderType?
  public let confidence: ProfileConfidence?
  public let strengths: [PowerDimension]
  public let limiter: PowerDimension?
  /// The table the scores were read against: women's, or men's by default.
  public var sex: Sex = .male

  /// Before the backend has answered: every dimension missing.
  public init(scores: [DimensionScore], missing: [PowerDimension], type: RiderType?, confidence: ProfileConfidence?,
              strengths: [PowerDimension], limiter: PowerDimension?, sex: Sex = .male) {
    self.scores = scores
    self.missing = missing
    self.type = type
    self.confidence = confidence
    self.strengths = strengths
    self.limiter = limiter
    self.sex = sex
  }

  public static let empty = RiderProfile(scores: [], missing: PowerDimension.allCases, type: nil, confidence: nil, strengths: [], limiter: nil)

  public var isComplete: Bool { missing.isEmpty }
  public func score(_ dimension: PowerDimension) -> DimensionScore? { scores.first { $0.dimension == dimension } }

  /// The curve read over the last 90 days.
  public static let windowDays = 90
  /// Bests older than this lower the confidence a step: fitness moves in six weeks.
  public static let staleDays = 42
}
