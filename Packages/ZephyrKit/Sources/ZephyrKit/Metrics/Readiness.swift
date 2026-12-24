import Foundation

/// How ready the rider is to train today, from load alone: form, a recent load spike, yesterday's ride and days in a row.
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
  static let spikeRatio = 1.3
  static let readyFrom = 70
  static let steadyFrom = 50

  /// Needs two weeks of history and some fitness; nil means not enough to say.
  public static func assess(_ points: [FitnessPoint]) -> Readiness? {
    guard points.count >= 14, let today = points.last, today.fitness >= 3 else { return nil }
    let yesterday = points[points.count - 2]
    var factors: [Factor] = []

    let form = Int((min(max(today.form, -45 / formWeight), 20 / formWeight) * formWeight).rounded())
    factors.append(Factor(title: "Form", detail: "\(today.form >= 0 ? "+" : "")\(Int(today.form.rounded())) TSB", points: form))

    // Fatigue well above fitness means the last week was a jump, whatever the form says.
    let ratio = yesterday.fatigue / max(yesterday.fitness, 1)
    if ratio > spikeRatio {
      let points = -Int(min((ratio - spikeRatio) * 50, 20).rounded())
      factors.append(Factor(title: "Load spike", detail: "Last week was \(Int((ratio * 100).rounded()))% of usual", points: points))
    }

    if yesterday.tss > max(yesterday.fitness * 1.5, 80) {
      factors.append(Factor(title: "Big day yesterday", detail: "\(Int(yesterday.tss.rounded())) TSS", points: -8))
    }

    let streak = points.dropLast().reversed().prefix { $0.tss >= 20 }.count
    if streak >= 5 {
      factors.append(Factor(title: "Days in a row", detail: "\(streak) training days without a break", points: -5))
    }

    let score = Int(min(max(baseline + Double(factors.reduce(0) { $0 + $1.points }), 0), 100))
    let level: Level = score >= readyFrom ? .ready : score >= steadyFrom ? .steady : .recover
    return Readiness(score: score, level: level, factors: factors)
  }
}
