import Foundation

/// A badge for training well: following the plan, keeping rest days, getting fitter, or a challenge on the island.
nonisolated public struct Achievement: Codable, Hashable, Sendable, Identifiable {
  public enum Group: String, Codable, CaseIterable, Sendable, Identifiable {
    case training, consistency, challenges, events

    public var id: String { rawValue }
    public var title: String {
      switch self {
      case .training: "Training"
      case .consistency: "Consistency"
      case .challenges: "Challenges"
      case .events: "Events"
      }
    }
  }

  public let id: String
  public let title: String
  /// How it's earned, as the rider reads it.
  public let detail: String
  public let symbol: String
  public let group: Group
  /// Each time it was earned, oldest first; empty until it is.
  public let earned: [Date]
  /// Toward the next time, 0–1, with a label ("3 of 5"); nil when there's nothing to count.
  public let progress: Double?
  public let progressLabel: String?

  public init(id: String, title: String, detail: String, symbol: String, group: Group, earned: [Date],
              progress: Double? = nil, progressLabel: String? = nil) {
    self.id = id
    self.title = title
    self.detail = detail
    self.symbol = symbol
    self.group = group
    self.earned = earned.sorted()
    self.progress = progress
    self.progressLabel = progressLabel
  }

  public var isEarned: Bool { !earned.isEmpty }
  public var count: Int { earned.count }
  public var firstEarned: Date? { earned.first }
}

/// A route's badge: earned by riding all of it, a whole lap, in Zephyr Ride.
nonisolated public struct RouteBadge: Codable, Hashable, Sendable, Identifiable {
  public let id: String
  public let name: String
  public let isClassicClimb: Bool
  /// Each ride that completed it, oldest first.
  public let completions: [Date]

  public init(id: String, name: String, isClassicClimb: Bool, completions: [Date]) {
    self.id = id
    self.name = name
    self.isClassicClimb = isClassicClimb
    self.completions = completions
  }

  public var isEarned: Bool { !completions.isEmpty }
}

/// Something new the rider earned, for the ride summary and the phone.
nonisolated public struct EarnedItem: Codable, Hashable, Sendable {
  public let title: String
  public let symbol: String

  public init(title: String, symbol: String) {
    self.title = title
    self.symbol = symbol
  }
}
