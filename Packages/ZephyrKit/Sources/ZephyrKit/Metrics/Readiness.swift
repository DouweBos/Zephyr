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
  /// The health markers that went in, each with its factor among `factors`.
  public let health: [HealthMarker]

  /// "From your training load, how you feel and Health".
  public var source: String {
    let parts = ["your training load"] + (feeling == nil ? [] : ["how you feel"]) + (health.isEmpty ? [] : ["Health"])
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

  /// Needs two weeks of history and some fitness; nil means not enough to say.
  public static func assess(_ points: [FitnessPoint], feeling: Feeling? = nil, health: [HealthMarker] = []) -> Readiness? {
    guard points.count >= 14, let today = points.last, today.fitness >= 3 else { return nil }
    let yesterday = points[points.count - 2]
    var factors: [Factor] = []

    let form = Int((min(max(today.form, -45 / formWeight), 20 / formWeight) * formWeight).rounded())
    factors.append(Factor(title: "Form", detail: "\(today.form >= 0 ? "+" : "")\(Int(today.form.rounded())) TSB", points: form))

    if let feeling {
      factors.append(Factor(title: "Feeling", detail: feeling.title, points: feeling.points))
    }

    factors += health.map(factor)

    if yesterday.tss > max(yesterday.fitness * 1.5, 80) {
      factors.append(Factor(title: "Big day yesterday", detail: "\(Int(yesterday.tss.rounded())) TSS", points: -8))
    }

    let streak = points.dropLast().reversed().prefix { $0.tss >= 20 }.count
    if streak >= 5 {
      factors.append(Factor(title: "Days in a row", detail: "\(streak) training days without a break", points: -5))
    }

    let score = Int(min(max(baseline + Double(factors.reduce(0) { $0 + $1.points }), 0), 100))
    let level: Level = score >= readyFrom ? .ready : score >= steadyFrom ? .steady : .recover
    return Readiness(score: score, level: level, factors: factors, feeling: feeling, health: health)
  }

  /// Only the direction that signals strain counts; the other side of normal shows at zero.
  static func factor(_ marker: HealthMarker) -> Factor {
    let points = switch marker.kind {
    case .hrv: lowHRV
    case .restingHeartRate: raisedRestingHR
    case .sleep: shortSleep
    }
    return Factor(title: marker.kind.title, detail: marker.detail, points: marker.isStrain ? points : 0)
  }
}
