import Foundation

/// Watches a ride as it goes for what it earns: a new level from the time ridden, the route's badge once a lap is in,
/// a classic climb's summit, an Everest of climbing. Each is said once, as a calm ride announcement; the bonus for the
/// plan only counts once the ride is saved, so the summary may add a level the ride didn't announce.
nonisolated public struct RideProgressWatch: Sendable {
  private let startXP: Int
  /// Minutes already earning XP today, so the daily cap holds during the ride.
  private let minutesToday: Int
  private var level: Int
  private let route: ProgressionWorld.BadgeRoute?
  private var routeEarned: Bool
  private let climbs: [String: String]
  private var summited: Set<String>
  private let climbedBefore: Double
  private var everests: Int

  public init(progression: Progression, minutesToday: Int, routeID: String?, world: ProgressionWorld = .aeolia) {
    startXP = progression.xp
    self.minutesToday = minutesToday
    level = progression.level.number
    route = world.routes.first { $0.id == routeID }
    routeEarned = progression.badge(for: routeID ?? "")?.isEarned ?? true
    climbs = Dictionary(world.climbs.map { ($0.segmentID, $0.name) }, uniquingKeysWith: { first, _ in first })
    summited = Set(progression.achievements.filter { $0.id.hasPrefix("summit-") && $0.isEarned }.map { String($0.id.dropFirst(7)) })
    let everest = progression.achievements.first { $0.id == "everest" }
    everests = everest?.count ?? 0
    climbedBefore = Double(everests) * AchievementRules.everestM + (everest?.progress ?? 0) * AchievementRules.everestM
  }

  /// What the ride has earned by now that it hadn't a moment ago.
  public mutating func update(seconds: Int, riddenM: Double, climbedM: Double, segmentIDs: [String]) -> [RideAnnouncement] {
    var out: [RideAnnouncement] = []
    let minutes = max(0, min(seconds / 60, XPRules.dailyMinutesCap - minutesToday))
    let now = Level(xp: startXP + minutes * XPRules.perMinute).number
    if now > level {
      let unlock = GarageUnlocks.unlocked(from: level, to: now).last
      out.append(.init(kind: .levelUp, message: unlock.map { "Level \(now): \($0.title) unlocked" } ?? "Level \(now)",
                       level: now, unlock: unlock?.title))
      level = now
    }
    if let route, !routeEarned, riddenM >= route.lengthM * Progression.routeCompletionShare {
      routeEarned = true
      out.append(.init(kind: .badge, message: "Route badge: \(route.name)"))
    }
    for id in segmentIDs where climbs[id] != nil && summited.insert(id).inserted {
      out.append(.init(kind: .badge, message: "Summit: \(climbs[id]!)"))
    }
    let total = Int((climbedBefore + climbedM) / AchievementRules.everestM)
    if total > everests {
      everests = total
      out.append(.init(kind: .badge, message: total > 1 ? "Everest ×\(total) climbed" : "Everest climbed"))
    }
    return out
  }
}
