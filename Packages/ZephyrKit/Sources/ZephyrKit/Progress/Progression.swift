import Foundation

/// The rider's XP, level, achievements, route badges, plan streak, Garage locks and ride snapshot, as the server derives
/// them from activities and the plan (`GET /api/achievements`). The server awards all of it: nothing here computes any.
nonisolated public struct Progression: Codable, Hashable, Sendable {
  public let awards: [XPAward]
  public let level: Level
  public let achievements: [Achievement]
  public let routeBadges: [RouteBadge]
  /// Planned days kept in a row up to today, and the longest run.
  public let streak: Int
  public let bestStreak: Int
  public let garage: GarageProgress
  public let ride: RideProgressSnapshot

  public init(awards: [XPAward], level: Level, achievements: [Achievement], routeBadges: [RouteBadge], streak: Int,
              bestStreak: Int, garage: GarageProgress, ride: RideProgressSnapshot) {
    self.awards = awards
    self.level = level
    self.achievements = achievements
    self.routeBadges = routeBadges
    self.streak = streak
    self.bestStreak = bestStreak
    self.garage = garage
    self.ride = ride
  }

  /// Nothing yet, until the server answers: no locks are known, so none are shown.
  public static let empty = Progression(
    awards: [], level: Level(number: 1, xp: 0, startXP: 0, nextXP: nil), achievements: [], routeBadges: [], streak: 0,
    bestStreak: 0, garage: GarageProgress(unlocked: 0, total: 0, locked: [], next: nil),
    ride: RideProgressSnapshot(day: "", xp: 0, xpPerMinute: 0, dailyMinutesCap: 0, minutesLeftToday: 0, levels: [], routes: [],
                               climbs: [], everest: .init(count: 0, nextInM: 0, everyM: 0)))

  public var xp: Int { level.xp }
  public func award(for activityID: String) -> XPAward? { awards.first { $0.activityID == activityID } }
  public func badge(for routeID: String) -> RouteBadge? { routeBadges.first { $0.id == routeID } }
  public var earnedAchievements: Int { achievements.filter(\.isEarned).count }
  public var earnedBadges: Int { routeBadges.filter(\.isEarned).count }
}

/// Where the server's XP total puts the rider: their level and how far through it they are.
nonisolated public struct Level: Codable, Hashable, Sendable {
  public let number: Int
  public let xp: Int
  /// XP where this level began and where the next begins (nil at the top).
  public let startXP: Int
  public let nextXP: Int?

  public init(number: Int, xp: Int, startXP: Int, nextXP: Int?) {
    self.number = number
    self.xp = xp
    self.startXP = startXP
    self.nextXP = nextXP
  }

  /// Share of the way to the next level, 0–1; 1 at the top.
  public var progress: Double {
    guard let nextXP, nextXP > startXP else { return 1 }
    return Double(xp - startXP) / Double(nextXP - startXP)
  }

  public var xpToNext: Int? { nextXP.map { $0 - xp } }
}

/// The XP one activity earned, as the server awarded it: time trained, a bonus for the plan done as planned, an event.
nonisolated public struct XPAward: Codable, Hashable, Sendable, Identifiable {
  public enum Bonus: String, Codable, Sendable {
    case none, onPlan, nailed

    public var title: String {
      switch self {
      case .none: "Time trained"
      case .onPlan: "On plan"
      case .nailed: "Nailed it"
      }
    }
  }

  public let activityID: String
  public let date: Date
  public let base: Int
  public let bonus: Bonus
  public let bonusXP: Int
  public var eventXP = 0

  public var id: String { activityID }
  public var total: Int { base + bonusXP + eventXP }
}

/// A Garage choice that levels unlock, named as the server keys it (`paint.yellow`, `tanWalls`).
nonisolated public enum GarageItem: Hashable, Sendable {
  case paint(RiderLook.Paint)
  case design(RiderLook.KitDesign)
  case sponsor(RiderLook.Sponsor)
  case lens(RiderLook.Lens)
  case rims(RiderLook.Rims)
  case tanWalls

  public var key: String {
    switch self {
    case .paint(let value): "paint.\(value)"
    case .design(let value): "design.\(value)"
    case .sponsor(let value): "sponsor.\(value)"
    case .lens(let value): "lens.\(value)"
    case .rims(let value): "rims.\(value)"
    case .tanWalls: "tanWalls"
    }
  }
}

/// What the Garage locks at the rider's level, as the server answers it.
nonisolated public struct GarageProgress: Codable, Hashable, Sendable {
  public struct Lock: Codable, Hashable, Sendable {
    public let key: String
    public let level: Int

    public init(key: String, level: Int) {
      self.key = key
      self.level = level
    }
  }

  public struct Next: Codable, Hashable, Sendable {
    public let level: Int
    public let title: String
    public let symbol: String

    public init(level: Int, title: String, symbol: String) {
      self.level = level
      self.title = title
      self.symbol = symbol
    }
  }

  public let unlocked: Int
  public let total: Int
  public let locked: [Lock]
  public let next: Next?
  /// The drop balance and the shop (spec/engine/equipment.md); nil from an answer cached before it.
  public var shop: GarageShop?

  public init(unlocked: Int, total: Int, locked: [Lock], next: Next?, shop: GarageShop? = nil) {
    self.unlocked = unlocked
    self.total = total
    self.locked = locked
    self.next = next
    self.shop = shop
  }

  /// The level that opens `item`, while it's still locked.
  public func lockedUntil(_ item: GarageItem) -> Int? { locked.first { $0.key == item.key }?.level }
  public func isUnlocked(_ item: GarageItem) -> Bool { lockedUntil(item) == nil }
}

/// A ride's progress, as the server's answer to its upload worked it out, for its summary and the phone.
nonisolated public struct ProgressMoment: Codable, Hashable, Sendable {
  public let xp: Int
  public let bonus: XPAward.Bonus
  public let bonusXP: Int
  public let level: Level
  public let previousLevel: Int
  public let unlocks: [EarnedItem]
  public let routeBadges: [EarnedItem]
  public let achievements: [EarnedItem]
  /// Drops the ride earned and frame stages it reached (spec/engine/equipment.md).
  public var drops: Int?
  public var stages: [EarnedItem]?

  public init(xp: Int, bonus: XPAward.Bonus, bonusXP: Int, level: Level, previousLevel: Int, unlocks: [EarnedItem],
              routeBadges: [EarnedItem], achievements: [EarnedItem], drops: Int? = nil, stages: [EarnedItem]? = nil) {
    self.drops = drops
    self.stages = stages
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

extension Progression {
  /// The same progression with the shop a purchase answered.
  public func with(shop: GarageShop) -> Progression {
    var garage = garage
    garage.shop = shop
    return Progression(awards: awards, level: level, achievements: achievements, routeBadges: routeBadges, streak: streak,
                       bestStreak: bestStreak, garage: garage, ride: ride)
  }
}
