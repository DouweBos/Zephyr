import Foundation

/// The rider's XP, level, achievements, route badges and plan streak, as the backend's engine derives them from
/// activities and the plan (`GET /api/achievements`), so it's the same on every device.
nonisolated public struct Progression: Codable, Hashable, Sendable {
  public let awards: [XPAward]
  public let level: Level
  public let achievements: [Achievement]
  public let routeBadges: [RouteBadge]
  /// Planned days kept in a row up to today, and the longest run.
  public let streak: Int
  public let bestStreak: Int

  public static let empty = Progression(awards: [], level: Level(xp: 0), achievements: [], routeBadges: [], streak: 0, bestStreak: 0)

  public var xp: Int { level.xp }

  /// The same rider this many minutes of riding short of the next level, so a level-up can be seen live in development.
  public func minutesShortOfNextLevel(_ minutes: Int) -> Progression {
    let next = Level.threshold(level.number + 1)
    return Progression(awards: awards, level: Level(xp: max(level.startXP, next - minutes * XPRules.perMinute)),
                       achievements: achievements, routeBadges: routeBadges, streak: streak, bestStreak: bestStreak)
  }
  public func award(for activityID: String) -> XPAward? { awards.first { $0.activityID == activityID } }
  public func badge(for routeID: String) -> RouteBadge? { routeBadges.first { $0.id == routeID } }
  public var earnedAchievements: Int { achievements.filter(\.isEarned).count }
  public var earnedBadges: Int { routeBadges.filter(\.isEarned).count }

  /// A ride completes a route's badge when it was ridden on that route for at least a full lap.
  public static let routeCompletionShare = 0.99

  /// What changed since `earlier`: the XP the new activity earned, a level-up and what it unlocked, and any badges.
  public func moment(since earlier: Progression, activityID: String) -> ProgressMoment {
    let award = award(for: activityID)
    let unlocks = GarageUnlocks.unlocked(from: earlier.level.number, to: level.number)
      .map { EarnedItem(title: $0.title, symbol: $0.symbol) }
    let badges = routeBadges.filter { badge in
      badge.completions.count > (earlier.badge(for: badge.id)?.completions.count ?? 0) && earlier.badge(for: badge.id)?.isEarned != true
    }.map { EarnedItem(title: $0.name, symbol: $0.isClassicClimb ? "flag.fill" : "checkmark.seal.fill") }
    let before = Dictionary(earlier.achievements.map { ($0.id, $0.count) }, uniquingKeysWith: { first, _ in first })
    let achievements = self.achievements.filter { $0.count > before[$0.id, default: 0] }
      .map { EarnedItem(title: $0.count > 1 ? "\($0.title) ×\($0.count)" : $0.title, symbol: $0.symbol) }
    return ProgressMoment(xp: award?.total ?? 0, bonus: award?.bonus ?? .none, bonusXP: award?.bonusXP ?? 0,
                          level: level, previousLevel: earlier.level.number, unlocks: unlocks, routeBadges: badges,
                          achievements: achievements)
  }
}

/// A ride's progress, shown calmly on its summary and on the phone.
nonisolated public struct ProgressMoment: Codable, Hashable, Sendable {
  public let xp: Int
  public let bonus: XPAward.Bonus
  public let bonusXP: Int
  public let level: Level
  public let previousLevel: Int
  public let unlocks: [EarnedItem]
  public let routeBadges: [EarnedItem]
  public let achievements: [EarnedItem]

  public init(xp: Int, bonus: XPAward.Bonus, bonusXP: Int, level: Level, previousLevel: Int, unlocks: [EarnedItem],
              routeBadges: [EarnedItem], achievements: [EarnedItem]) {
    self.xp = xp
    self.bonus = bonus
    self.bonusXP = bonusXP
    self.level = level
    self.previousLevel = previousLevel
    self.unlocks = unlocks
    self.routeBadges = routeBadges
    self.achievements = achievements
  }

  public var leveledUp: Bool { level.number > previousLevel }
  /// Anything worth a toast: a new level or a badge.
  public var isNotable: Bool { leveledUp || !routeBadges.isEmpty || !achievements.isEmpty }
}
