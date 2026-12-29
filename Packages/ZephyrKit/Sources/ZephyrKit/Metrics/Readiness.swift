import Foundation

/// How the rider says they feel today; self-reports track fatigue better than most measured markers.
public enum Feeling: Int, Codable, CaseIterable, Sendable, Identifiable {
  case awful = 1, tired, okay, good, great

  public var id: Int { rawValue }

  public var title: String {
    switch self {
    case .awful: "Awful"
    case .tired: "Tired"
    case .okay: "OK"
    case .good: "Good"
    case .great: "Great"
    }
  }

  /// Weighted so a bad day outweighs good form: feeling wrecked is the clearest single warning sign.
  public var points: Int {
    switch self {
    case .awful: -25
    case .tired: -12
    case .okay: 0
    case .good: 5
    case .great: 10
    }
  }
}

/// How sore the rider's legs are, asked beside how they feel: soreness is its own item in wellness questionnaires.
public enum Soreness: Int, Codable, CaseIterable, Sendable, Identifiable {
  case notSore = 1, light, sore, verySore

  public var id: Int { rawValue }

  public var title: String {
    switch self {
    case .notSore: "Not sore"
    case .light: "A little"
    case .sore: "Sore"
    case .verySore: "Very sore"
    }
  }

  /// Weighted below the matching feelings: soreness is one part of how the rider feels, not all of it.
  public var points: Int {
    switch self {
    case .notSore: 0
    case .light: -2
    case .sore: -6
    case .verySore: -12
    }
  }
}

/// How ready the rider is to train today: training load (form, yesterday's ride, days in a row) and, when given, how they
/// feel and health markers against their own baseline. It describes load and self-report; it doesn't predict performance.
public struct Readiness: Hashable, Sendable {
  public enum Level: String, Sendable {
    case ready, steady, recover
  }

  /// One reason the score moved, in points.
  public struct Factor: Hashable, Sendable {
    public let title: String
    public let detail: String
    public let points: Int
  }

  /// 0–100.
  public let score: Int
  public let level: Level
  public let factors: [Factor]
  public let feeling: Feeling?
  public let soreness: Soreness?
  /// The health markers that went in, each with its factor among `factors`.
  public let health: [HealthMarker]

  /// "From your training load, how you feel and Health".
  public var source: String {
    let parts = ["your training load"] + (feeling == nil && soreness == nil ? [] : ["how you feel"]) + (health.isEmpty ? [] : ["Health"])
    let joined = parts.count > 1 ? parts.dropLast().joined(separator: ", ") + " and " + parts.last! : parts[0]
    return "From " + joined
  }

  public var headline: String {
    switch level {
    case .ready: "You're ready to train"
    case .steady: "Ready for steady work"
    case .recover: "Take it easy today"
    }
  }

  public var advice: String {
    switch level {
    case .ready: "Your load is balanced. A good day for quality."
    case .steady: "Some fatigue is showing. Ride as planned, but keep hard efforts controlled."
    case .recover: "Fatigue is high. An easy spin or a day off will pay off more than intervals."
    }
  }

  static let baseline = 75.0
  static let formWeight = 1.2
  static let readyFrom = 70
  static let steadyFrom = 50
  /// Below-normal HRV, raised resting HR and short sleep; together they never outweigh feeling awful.
  static let lowHRV = -8
  static let raisedRestingHR = -3
  static let shortSleep = -5
  /// Six to seven hours: short for an athlete, though less costly than six or less.
  static let shortishSleep = -2
  /// Each further short night in a row: sleep debt builds over nights.
  static let shortNightInARow = -1
  static let shortNightsExtraCap = -3
  /// Health never outweighs feeling awful.
  static let healthCap = -16

  /// Needs two weeks of history and some fitness; nil means not enough to say.
  public static func assess(_ points: [FitnessPoint], feeling: Feeling? = nil, soreness: Soreness? = nil,
                            health: [HealthMarker] = []) -> Readiness? {
    guard points.count >= 14, let today = points.last, today.fitness >= 3 else { return nil }
    let yesterday = points[points.count - 2]
    var factors: [Factor] = []

    let form = Int((min(max(today.form, -45 / formWeight), 20 / formWeight) * formWeight).rounded())
    factors.append(Factor(title: "Form", detail: "\(today.form >= 0 ? "+" : "")\(Int(today.form.rounded())) TSB", points: form))

    if let feeling {
      factors.append(Factor(title: "Feeling", detail: feeling.title, points: feeling.points))
    }

    if let soreness {
      factors.append(Factor(title: "Soreness", detail: soreness.title, points: soreness.points))
    }

    factors += healthFactors(health, feeling: feeling, soreness: soreness)

    if yesterday.tss > max(yesterday.fitness * 1.5, 80) {
      factors.append(Factor(title: "Big day yesterday", detail: "\(Int(yesterday.tss.rounded())) TSS", points: -8))
    }

    let streak = points.dropLast().reversed().prefix { $0.tss >= 20 }.count
    if streak >= 5 {
      factors.append(Factor(title: "Days in a row", detail: "\(streak) training days without a break", points: -5))
    }

    let score = Int(min(max(baseline + Double(factors.reduce(0) { $0 + $1.points }), 0), 100))
    let level: Level = score >= readyFrom ? .ready : score >= steadyFrom ? .steady : .recover
    return Readiness(score: score, level: level, factors: factors, feeling: feeling, soreness: soreness, health: health)
  }

  /// Each marker as a factor, together capped above feeling awful.
  static func healthFactors(_ health: [HealthMarker], feeling: Feeling?, soreness: Soreness?) -> [Factor] {
    // Above-normal HRV is adaptation or overload; a raised resting HR or a poor check-in says which.
    let corroborated = health.contains { $0.kind == .restingHeartRate && $0.status == .high }
      || (feeling.map { $0 <= .tired } ?? false) || (soreness.map { $0 >= .sore } ?? false)
    var budget = healthCap
    return health.map { marker in
      let raw = factor(marker, highHRVCounts: corroborated)
      let points = max(raw.points, budget)
      budget -= points
      return Factor(title: raw.title, detail: raw.detail, points: points)
    }
  }

  /// Only the direction that signals strain counts; the other side of normal shows at zero.
  static func factor(_ marker: HealthMarker, highHRVCounts: Bool = false) -> Factor {
    let points = switch marker.kind {
    case .hrv: marker.status == .low || (marker.status == .high && highHRVCounts) ? lowHRV : 0
    case .restingHeartRate: marker.isStrain ? raisedRestingHR : 0
    case .sleep: marker.isStrain ? sleepPoints(marker) : 0
    }
    return Factor(title: marker.kind.title, detail: marker.detail, points: points)
  }

  /// Six hours or less (or below the rider's normal) takes 5, under seven 2, each further short night in a row 1 more.
  static func sleepPoints(_ marker: HealthMarker) -> Int {
    let night = marker.status == .low ? shortSleep : shortishSleep
    let extra = max(shortNightInARow * max((marker.shortNights ?? 1) - 1, 0), shortNightsExtraCap)
    return night + extra
  }
}

extension Feeling: Comparable {
  public static func < (lhs: Feeling, rhs: Feeling) -> Bool { lhs.rawValue < rhs.rawValue }
}

extension Soreness: Comparable {
  public static func < (lhs: Soreness, rhs: Soreness) -> Bool { lhs.rawValue < rhs.rawValue }
}
