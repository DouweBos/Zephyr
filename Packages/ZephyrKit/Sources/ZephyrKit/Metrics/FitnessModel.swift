import Foundation

/// One day of the performance management chart.
public struct FitnessPoint: Codable, Hashable, Sendable, Identifiable {
  public let date: Date
  public let tss: Double
  /// Fitness: 42-day exponentially weighted load (CTL).
  public let fitness: Double
  /// Fatigue: 7-day exponentially weighted load (ATL).
  public let fatigue: Double
  /// Form: yesterday's fitness minus yesterday's fatigue (TSB), so today's ride doesn't change today's form.
  public let form: Double

  public var id: Date { date }
}

public enum FormState: String, Codable, Sendable {
  case fresh, neutral, productive, overreaching

  public init(form: Double) {
    switch form {
    case 5...: self = .fresh
    case -10..<5: self = .neutral
    case -30 ..< -10: self = .productive
    default: self = .overreaching
    }
  }

  public var title: String {
    switch self {
    case .fresh: "Fresh"
    case .neutral: "Neutral"
    case .productive: "Productive"
    case .overreaching: "Very tired"
    }
  }

  public var advice: String {
    switch self {
    case .fresh: "You're rested. A good day for a hard session."
    case .neutral: "Balanced load. Train as planned."
    case .productive: "Fatigue is building, as it should in a build week."
    case .overreaching: "Deep fatigue. Consider an easy day."
    }
  }
}

public enum FitnessModel {
  public static let fitnessDays = 42.0
  public static let fatigueDays = 7.0

  /// Fitness gained per week over the last `days`: above ~8 risks overreaching.
  public static func rampRate(_ points: [FitnessPoint], days: Int = 7) -> Double {
    guard points.count > days, let last = points.last else { return 0 }
    return (last.fitness - points[points.count - 1 - days].fitness) * 7 / Double(days)
  }
}
