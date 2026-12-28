import Foundation

/// A line about the race round you in a free ride (a rider attacking, the breakaway going or being caught, a sprint
/// starting, a KOM line coming up), or about the rider's progress in any ride (a new level, a badge).
nonisolated public struct RideAnnouncement: Hashable, Sendable {
  public enum Kind: String, Hashable, Sendable { case attack, breakaway, caught, sprint, kom, levelUp, badge }

  public let kind: Kind
  public let message: String
  /// A level-up's new level and what it unlocked, for the moment the HUD makes of it.
  public let level: Int?
  public let unlock: String?

  public init(kind: Kind, message: String, level: Int? = nil, unlock: String? = nil) {
    self.kind = kind
    self.message = message
    self.level = level
    self.unlock = unlock
  }

  /// How long it shows: a level-up is a moment of its own, the rest one calm line.
  public var showSeconds: Double { kind == .levelUp ? RideAnnouncer.levelUpSeconds : RideAnnouncer.showSeconds }

  /// A line about the race, said only when riding free.
  public var isRace: Bool { kind != .levelUp && kind != .badge }

  public var symbol: String {
    switch kind {
    case .attack: "bolt.horizontal.fill"
    case .breakaway: "arrow.up.forward"
    case .caught: "person.3.fill"
    case .sprint: "flag.checkered"
    case .kom: "mountain.2.fill"
    case .levelUp: "arrow.up.circle.fill"
    case .badge: "checkmark.seal.fill"
    }
  }
}

/// Watches the group and the road once a second and says what's happening, one line at a time: each shows for
/// `showSeconds`, the next waits its turn, and a line that waited past `staleSeconds` is dropped rather than shown late.
nonisolated public struct RideAnnouncer: Sendable {
  public static let showSeconds = 5.0
  public static let levelUpSeconds = 8.0
  public static let staleSeconds = 12.0
  /// A KOM line is announced this far before it.
  public static let komAheadM = 500.0
  /// Attacks further than this from you go unsaid: you wouldn't see them.
  public static let nearbyM = 200.0
  /// The break is caught once its riders have sat up and are this close to you, or behind.
  public static let caughtM = 15.0

  public private(set) var current: RideAnnouncement?
  private var shownAt = 0.0
  private var waiting: [(announcement: RideAnnouncement, at: Double)] = []
  private var moves: [Int: GroupRider.Move] = [:]
  private var breakaway: [Int] = []
  private var said: Set<String> = []

  public init() {}

  /// One second on, at `time` on the ride's clock: what the group and the road say now.
  public mutating func observe(group: GroupRide, route: Route, distance: Double, time: Double) {
    for announcement in news(group: group, route: route, distance: distance) { waiting.append((announcement, time)) }
    advance(time: time)
  }

  /// A line from outside the race (the rider's progress), queued like any other so lines never stack.
  public mutating func post(_ announcement: RideAnnouncement, time: Double) {
    waiting.append((announcement, time))
  }

  /// In a workout: race lines go at once, shown or waiting; progress lines keep their turn.
  public mutating func quietRace(time: Double) {
    if current?.isRace == true { current = nil }
    waiting.removeAll { $0.announcement.isRace }
    advance(time: time)
  }

  /// The queue alone, without watching the race.
  public mutating func advance(time: Double) {
    if let current, time - shownAt >= current.showSeconds { self.current = nil }
    // A level-up waits its turn however long it takes; it happens once.
    waiting.removeAll { time - $0.at > Self.staleSeconds && $0.announcement.kind != .levelUp }
    if current == nil, !waiting.isEmpty {
      current = waiting.removeFirst().announcement
      shownAt = time
    }
  }

  private mutating func news(group: GroupRide, route: Route, distance: Double) -> [RideAnnouncement] {
    var out: [RideAnnouncement] = []
    let bots = group.bots.filter(\.isOnRoad)
    let lap = route.isLoop && route.lengthM > 0 ? Int(distance / route.lengthM) : 0
    var sprinting: [RouteSegment] = []
    var away: [GroupRider] = []
    for bot in bots {
      let was = moves[bot.id] ?? .none
      defer { moves[bot.id] = bot.move }
      guard !Self.same(was, bot.move) else { continue }
      switch bot.move {
      case .attack where abs(bot.distance - distance) < Self.nearbyM:
        out.append(.init(kind: .attack, message: "\(bot.name) attacks"))
      case .breakaway:
        away.append(bot)
      case .sprint:
        if let segment = route.segment(at: bot.distance), segment.segment.kind == .sprint { sprinting.append(segment) }
      default:
        break
      }
    }
    if !away.isEmpty {
      breakaway = away.map(\.id)
      let names = away.map(\.name)
      out.append(.init(kind: .breakaway, message: "\(names.joined(separator: " and ")) \(names.count == 1 ? "goes" : "go") up the road"))
    }
    if !breakaway.isEmpty {
      let riders = bots.filter { breakaway.contains($0.id) }
      // Once they've sat up, they're caught when they're back with you.
      let sat = riders.allSatisfy { if case .breakaway = $0.move { false } else { true } }
      if riders.isEmpty || sat && riders.allSatisfy({ $0.distance - distance < Self.caughtM }) {
        breakaway = []
        out.append(.init(kind: .caught, message: "The break is caught"))
      }
    }
    if let sprint = sprinting.first, said.insert("sprint-\(sprint.id)-\(lap)").inserted {
      out.append(.init(kind: .sprint, message: "Sprint on: \(sprint.segment.name)"))
    }
    let into = distance - Double(lap) * route.lengthM
    for climb in route.segments where climb.segment.kind == .climb && into > climb.startM && climb.endM - into <= Self.komAheadM
      && climb.endM > into && said.insert("kom-\(climb.id)-\(lap)").inserted {
      out.append(.init(kind: .kom, message: "KOM line in \(Int(((climb.endM - into) / 50).rounded()) * 50) m: \(climb.segment.name)"))
    }
    return out
  }

  /// The same move, whatever its end time.
  private static func same(_ a: GroupRider.Move, _ b: GroupRider.Move) -> Bool {
    switch (a, b) {
    case (.none, .none), (.attack, .attack), (.sprint, .sprint), (.breakaway, .breakaway), (.spent, .spent): true
    default: false
    }
  }
}
