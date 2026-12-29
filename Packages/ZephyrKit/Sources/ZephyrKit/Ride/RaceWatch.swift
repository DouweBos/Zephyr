import Foundation

/// Who the camera follows once you're over a race's line.
nonisolated public enum WatchTarget: Hashable, Sendable, Codable {
  /// The front of the race still riding to the line.
  case leader
  /// The rider due over the line soonest at their speed.
  case nextToFinish
  /// Your rivals still racing, in race order; asked again it moves to the next.
  case rival
  /// One rider, picked from the results or stepped to along the field.
  case rider(Int)

  public var title: String {
    switch self {
    case .leader: "Leader"
    case .nextToFinish: "Next to finish"
    case .rival: "Rival"
    case .rider: "Picked"
    }
  }
}

/// A rider in the live results while you watch: over the line with their time, or on the road with the distance left.
nonisolated public struct WatchRow: Hashable, Sendable, Codable, Identifiable {
  public let id: Int
  public let place: Int
  public let name: String
  public let category: RaceCategory?
  /// Seconds from the gun to their line, once over it.
  public let seconds: Double?
  public let metresToGo: Double
  public let isYou: Bool
  public let isRival: Bool
  public let isWatched: Bool

  public init(id: Int, place: Int, name: String, category: RaceCategory?, seconds: Double?, metresToGo: Double, isYou: Bool = false,
              isRival: Bool = false, isWatched: Bool = false) {
    self.id = id
    self.place = place
    self.name = name
    self.category = category
    self.seconds = seconds
    self.metresToGo = metresToGo
    self.isYou = isYou
    self.isRival = isRival
    self.isWatched = isWatched
  }
}

/// What the watch shows: who's followed and why, where they are, and the results as they come in.
nonisolated public struct RaceWatchStatus: Hashable, Sendable, Codable {
  public let target: WatchTarget
  public let riderID: Int?
  public let riderName: String?
  /// The rider's place in race order, and the metres they have left (0 over the line).
  public let place: Int?
  public let metresToGo: Double?
  public let finished: Bool
  /// Riders still on the road to the line.
  public let racing: Int
  public let rows: [WatchRow]

  public init(target: WatchTarget, riderID: Int?, riderName: String?, place: Int?, metresToGo: Double?, finished: Bool, racing: Int,
              rows: [WatchRow]) {
    self.target = target
    self.riderID = riderID
    self.riderName = riderName
    self.place = place
    self.metresToGo = metresToGo
    self.finished = finished
    self.racing = racing
    self.rows = rows
  }

  public var isOver: Bool { racing == 0 }
}

/// Watching the rest of a race after your line: follows a target, holds a rider over the line for a few seconds, then
/// moves on to the next of the same kind, until the last rider is in.
nonisolated public struct RaceWatch: Hashable, Sendable {
  public private(set) var target: WatchTarget
  public private(set) var riderID: Int?
  /// When the rider followed crossed the line, on the group's clock.
  private var crossedAt: Double?

  /// A rider over the line stays on camera this long (convention: Zephyr, long enough to see them sit up).
  public static let holdS = 5.0
  /// The leader followed stays while within this many metres of the front, and the next to finish while within this
  /// many seconds of the soonest, so a sprint doesn't cut the camera back and forth (convention: Zephyr).
  public static let leaderSlackM = 10.0
  public static let nextSlackS = 2.0

  public init(_ target: WatchTarget = .leader, in group: GroupRide) {
    self.target = target
    follow(target, in: group)
  }

  /// Follows `target`; asking for a rival again moves to the next rival still racing.
  public mutating func follow(_ target: WatchTarget, in group: GroupRide) {
    let current = riderID
    crossedAt = nil
    self.target = target
    switch target {
    case .rival:
      let rivals = group.stillRacing.filter { group.rivalIDs.contains($0.id) }
      guard !rivals.isEmpty else { return follow(.leader, in: group) }
      let next = current.flatMap { id in rivals.firstIndex { $0.id == id } }.map { ($0 + 1) % rivals.count } ?? 0
      riderID = rivals[next].id
    case .rider(let id):
      riderID = group.riders.contains { $0.id == id && !$0.isYou } ? id : riderID
    case .leader, .nextToFinish:
      riderID = Self.resolve(target, current: nil, in: group)
    }
  }

  /// The rider ahead of (or behind) the one followed among those still racing.
  public mutating func step(ahead: Bool, in group: GroupRide) {
    let racing = group.stillRacing
    guard !racing.isEmpty else { return }
    let index = riderID.flatMap { id in racing.firstIndex { $0.id == id } }
    let next = index.map { min(racing.count - 1, max(0, $0 + (ahead ? -1 : 1))) } ?? 0
    follow(.rider(racing[next].id), in: group)
  }

  /// Once a second: the leader or next to finish as the race changes, and a rider over the line held, then left.
  public mutating func update(in group: GroupRide) {
    guard let id = riderID else {
      riderID = Self.resolve(target == .rival ? .leader : target, current: nil, in: group)
      return
    }
    guard group.hasFinished(id) else {
      if target == .leader || target == .nextToFinish { riderID = Self.resolve(target, current: id, in: group) }
      return
    }
    let crossed = crossedAt ?? group.time
    crossedAt = crossed
    guard group.time - crossed >= Self.holdS, !group.raceIsOver else { return }
    switch target {
    case .rider: follow(.leader, in: group)
    case .rival: follow(.rival, in: group)
    case .leader, .nextToFinish: follow(target, in: group)
    }
  }

  /// The last rider is in and has been on camera over the line.
  public func isDone(in group: GroupRide) -> Bool {
    group.raceIsOver && crossedAt.map { group.time - $0 >= Self.holdS } ?? true
  }

  static func resolve(_ target: WatchTarget, current: Int?, in group: GroupRide) -> Int? {
    let racing = group.stillRacing
    guard let run = group.run, let front = racing.first else { return current }
    let held = current.flatMap { id in racing.first { $0.id == id } }
    switch target {
    case .nextToFinish:
      func eta(_ rider: GroupRider) -> Double { max(0, run.finishM - rider.distance) / max(rider.speed, 1) }
      let soonest = racing.min { eta($0) < eta($1) } ?? front
      if let held, eta(held) - eta(soonest) <= nextSlackS { return held.id }
      return soonest.id
    default:
      if let held, front.distance - held.distance <= leaderSlackM { return held.id }
      return front.id
    }
  }

  public func status(in group: GroupRide) -> RaceWatchStatus? {
    guard let run = group.run else { return nil }
    let rivals = group.rivalIDs
    let rows = group.raceOrder().enumerated().map { index, rider in
      WatchRow(id: rider.id, place: index + 1, name: rider.name, category: rider.category, seconds: run.finishTimes[rider.id],
               metresToGo: max(0, run.finishM - rider.distance), isYou: rider.isYou, isRival: rivals.contains(rider.id),
               isWatched: rider.id == riderID)
    }
    let watched = rows.first(where: \.isWatched)
    return RaceWatchStatus(target: target, riderID: riderID, riderName: watched?.name, place: watched?.place,
                           metresToGo: watched?.metresToGo, finished: watched?.seconds != nil, racing: group.stillRacing.count,
                           rows: rows)
  }
}

nonisolated extension GroupRide {
  /// The field still riding to the line, front first; never you.
  public var stillRacing: [GroupRider] {
    guard let run else { return [] }
    return riders.filter { !$0.isYou && $0.isOnRoad && run.finishTimes[$0.id] == nil }.sorted { $0.distance > $1.distance }
  }

  /// A race whose whole field is over the line.
  public var raceIsOver: Bool { run?.isRace == true && stillRacing.isEmpty }

  public func hasFinished(_ id: Int) -> Bool { run?.finishTimes[id] != nil }
}
