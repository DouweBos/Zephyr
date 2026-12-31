import Foundation

/// What a ride needs to say what it earns as it goes, as the server answers it with the progression: the XP so far, the
/// thresholds ahead and what's left to earn. The ride lays its live numbers against it; the upload's answer awards.
nonisolated public struct RideProgressSnapshot: Codable, Hashable, Sendable {
  public struct LevelStep: Codable, Hashable, Sendable {
    public let number: Int
    public let xp: Int
    public let unlock: EarnedItem?

    public init(number: Int, xp: Int, unlock: EarnedItem? = nil) {
      self.number = number
      self.xp = xp
      self.unlock = unlock
    }
  }

  public struct Route: Codable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let badgeM: Double
    public let earned: Bool

    public init(id: String, name: String, badgeM: Double, earned: Bool) {
      self.id = id
      self.name = name
      self.badgeM = badgeM
      self.earned = earned
    }
  }

  public struct Climb: Codable, Hashable, Sendable {
    public let segmentID: String
    public let name: String
    public let earned: Bool

    public init(segmentID: String, name: String, earned: Bool) {
      self.segmentID = segmentID
      self.name = name
      self.earned = earned
    }
  }

  public struct Everest: Codable, Hashable, Sendable {
    public let count: Int
    /// Metres more to climb for the next one, then every `everyM`.
    public let nextInM: Double
    public let everyM: Double

    public init(count: Int, nextInM: Double, everyM: Double) {
      self.count = count
      self.nextInM = nextInM
      self.everyM = everyM
    }
  }

  /// The rider's day (`YYYY-MM-DD`) `minutesLeftToday` refers to.
  public let day: String
  public let xp: Int
  public let xpPerMinute: Int
  public let dailyMinutesCap: Int
  public let minutesLeftToday: Int
  public let levels: [LevelStep]
  public let routes: [Route]
  public let climbs: [Climb]
  public let everest: Everest

  public init(day: String, xp: Int, xpPerMinute: Int, dailyMinutesCap: Int, minutesLeftToday: Int, levels: [LevelStep],
              routes: [Route], climbs: [Climb], everest: Everest) {
    self.day = day
    self.xp = xp
    self.xpPerMinute = xpPerMinute
    self.dailyMinutesCap = dailyMinutesCap
    self.minutesLeftToday = minutesLeftToday
    self.levels = levels
    self.routes = routes
    self.climbs = climbs
    self.everest = everest
  }

  /// The same snapshot this many minutes of riding short of its next level, to see a level-up live in development.
  public func minutesShortOfNextLevel(_ minutes: Int) -> RideProgressSnapshot {
    guard let next = levels.first else { return self }
    return RideProgressSnapshot(day: day, xp: max(0, next.xp - minutes * xpPerMinute), xpPerMinute: xpPerMinute,
                                dailyMinutesCap: dailyMinutesCap, minutesLeftToday: minutesLeftToday, levels: levels,
                                routes: routes, climbs: climbs, everest: everest)
  }

  /// `date`'s day as the server writes it, in `calendar`.
  public static func day(of date: Date, in calendar: Calendar = .training) -> String {
    let c = calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
  }
}

/// Says once what a ride reaches of its snapshot as it goes: a level from the time ridden (within the minutes left that
/// day), the route's badge once a lap is in, a classic climb's summit, an Everest. Nothing here awards.
nonisolated public struct RideProgressAnnouncer: Sendable {
  private let snapshot: RideProgressSnapshot
  private let minutesLeft: Int
  private var level: Int
  private let route: RideProgressSnapshot.Route?
  private var routeSaid: Bool
  private var summited: Set<String>
  private var everests: Int

  /// `today` is the ride's day; a snapshot from another day has the whole day's minutes left.
  public init(snapshot: RideProgressSnapshot, routeID: String?, today: String) {
    self.snapshot = snapshot
    minutesLeft = snapshot.day == today ? snapshot.minutesLeftToday : snapshot.dailyMinutesCap
    level = (snapshot.levels.first?.number ?? 1) - 1
    route = snapshot.routes.first { $0.id == routeID }
    routeSaid = route?.earned ?? true
    summited = Set(snapshot.climbs.filter(\.earned).map(\.segmentID))
    everests = snapshot.everest.count
  }

  /// What the ride has reached by now that it hadn't a moment ago.
  public mutating func update(seconds: Int, riddenM: Double, climbedM: Double, segmentIDs: [String]) -> [RideAnnouncement] {
    var out: [RideAnnouncement] = []
    let xp = snapshot.xp + max(0, min(seconds / 60, minutesLeft)) * snapshot.xpPerMinute
    let reached = snapshot.levels.filter { $0.number > level && $0.xp <= xp }
    if let top = reached.last {
      let unlock = reached.last { $0.unlock != nil }?.unlock
      out.append(.init(kind: .levelUp, message: unlock.map { "Level \(top.number): \($0.title) unlocked" } ?? "Level \(top.number)",
                       level: top.number, unlock: unlock?.title))
      level = top.number
    }
    if let route, !routeSaid, riddenM >= route.badgeM {
      routeSaid = true
      out.append(.init(kind: .badge, message: "Route badge: \(route.name)"))
    }
    for climb in snapshot.climbs where segmentIDs.contains(climb.segmentID) && summited.insert(climb.segmentID).inserted {
      out.append(.init(kind: .badge, message: "Summit: \(climb.name)"))
    }
    let everest = snapshot.everest
    if everest.everyM > 0, climbedM >= everest.nextInM {
      let total = everest.count + 1 + Int((climbedM - everest.nextInM) / everest.everyM)
      if total > everests {
        everests = total
        out.append(.init(kind: .badge, message: total > 1 ? "Everest ×\(total) climbed" : "Everest climbed"))
      }
    }
    return out
  }
}
