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
public struct Readiness: Codable, Hashable, Sendable {
  public enum Level: String, Codable, Sendable {
    case ready, steady, recover
  }

  /// One reason the score moved, in points.
  public struct Factor: Codable, Hashable, Sendable {
    public let title: String
    public let detail: String
    public let points: Int

    public init(title: String, detail: String, points: Int) {
      self.title = title
      self.detail = detail
      self.points = points
    }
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

  public init(score: Int, level: Level, factors: [Factor], feeling: Feeling? = nil, soreness: Soreness? = nil,
              health: [HealthMarker] = []) {
    self.score = score
    self.level = level
    self.factors = factors
    self.feeling = feeling
    self.soreness = soreness
    self.health = health
  }
}

extension Feeling: Comparable {
  public static func < (lhs: Feeling, rhs: Feeling) -> Bool { lhs.rawValue < rhs.rawValue }
}

extension Soreness: Comparable {
  public static func < (lhs: Soreness, rhs: Soreness) -> Bool { lhs.rawValue < rhs.rawValue }
}
