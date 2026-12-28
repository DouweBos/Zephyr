import Foundation

/// Where you are in a race: your place on the road, the gaps round you and the groups the field has split into.
nonisolated public struct RacePosition: Hashable, Sendable, Codable {
  public struct Group: Hashable, Sendable, Codable, Identifiable {
    public enum Label: String, Codable, Sendable { case breakaway, chase, bunch, dropped }
    public let label: Label
    public let riders: Int
    /// Seconds ahead of you (positive) or behind, from its front rider.
    public let gapSeconds: Double
    public let hasYou: Bool
    public var id: String { "\(label.rawValue)-\(Int(gapSeconds))-\(riders)" }

    public init(label: Label, riders: Int, gapSeconds: Double, hasYou: Bool) {
      self.label = label
      self.riders = riders
      self.gapSeconds = gapSeconds
      self.hasYou = hasYou
    }

    public var title: String {
      switch label {
      case .breakaway: "Breakaway"
      case .chase: "Chase"
      case .bunch: "Bunch"
      case .dropped: "Dropped"
      }
    }
  }

  public let place: Int
  public let fieldSize: Int
  public let gapToLeaderSeconds: Double
  public let metresToGo: Double
  public let groups: [Group]
  /// Behind the bunch by this many seconds, when you've been dropped from it.
  public let droppedSeconds: Double?
  public let sprintPoints: Int
  public let komPoints: Int
  public let finished: Bool

  public init(place: Int, fieldSize: Int, gapToLeaderSeconds: Double, metresToGo: Double, groups: [Group], droppedSeconds: Double?,
              sprintPoints: Int, komPoints: Int, finished: Bool) {
    self.place = place
    self.fieldSize = fieldSize
    self.gapToLeaderSeconds = gapToLeaderSeconds
    self.metresToGo = metresToGo
    self.groups = groups
    self.droppedSeconds = droppedSeconds
    self.sprintPoints = sprintPoints
    self.komPoints = komPoints
    self.finished = finished
  }

  public var isInBunch: Bool { groups.contains { $0.label == .bunch && $0.hasYou } }

  /// A rider next to you in the race: who, and seconds ahead of you (positive) or behind.
  public struct Neighbour: Hashable, Sendable, Codable {
    public let name: String
    public let gapSeconds: Double

    public init(name: String, gapSeconds: Double) {
      self.name = name
      self.gapSeconds = gapSeconds
    }
  }

  /// The riders just ahead of and behind you in race order, and the seconds to your line at your pace so far. Optional,
  /// so a phone reads a Mac from before them.
  public var ahead: Neighbour?
  public var behind: Neighbour?
  public var etaSeconds: Double?
  /// The riders you picked as rivals, in race order.
  public var rivals: [RivalGap]?
}

nonisolated extension GroupRide {
  /// Riders closer than this many seconds at the field's speed ride in one group.
  public static let groupGapS = 2.0

  /// Everyone in race order: over the line first by time, then by how far along the road.
  func raceOrder() -> [GroupRider] {
    guard let run else { return [] }
    let done = run.finishOrder.compactMap { id in riders.first { $0.id == id } }
    let out = riders.filter { $0.isOnRoad && run.finishTimes[$0.id] == nil }.sorted { $0.distance > $1.distance }
    return done + out
  }

  /// Your race position, once a second; nil outside a race.
  public func racePosition() -> RacePosition? {
    guard let run, run.isRace else { return nil }
    let order = raceOrder()
    let you = self.you, pace = max(you.speed, 8)
    let place = (order.firstIndex { $0.isYou } ?? 0) + 1
    let leaderGap: Double
    if let first = run.finishOrder.first, let won = run.finishTimes[first] {
      leaderGap = (run.finishTimes[0] ?? time + max(0, run.finishM - you.distance) / pace) - won
    } else {
      leaderGap = ((order.first?.distance ?? you.distance) - you.distance) / pace
    }
    // Groups among those still racing, front to back: a gap of two seconds splits them.
    let racing = order.filter { run.finishTimes[$0.id] == nil }
    var clusters: [[GroupRider]] = []
    for rider in racing {
      if let last = clusters.last?.last, last.distance - rider.distance <= pace * Self.groupGapS {
        clusters[clusters.count - 1].append(rider)
      } else {
        clusters.append([rider])
      }
    }
    let bunchIndex = clusters.indices.first { clusters[$0].contains { $0.isPacePartner } }
      ?? clusters.indices.max { clusters[$0].count < clusters[$1].count } ?? 0
    let groups = clusters.enumerated().map { index, members in
      let label: RacePosition.Group.Label = index == bunchIndex ? .bunch : index < bunchIndex ? (index == 0 ? .breakaway : .chase) : .dropped
      return RacePosition.Group(label: label, riders: members.count, gapSeconds: ((members.first?.distance ?? 0) - you.distance) / pace,
                                hasYou: members.contains { $0.isYou })
    }
    let yourGroup = clusters.firstIndex { $0.contains { $0.isYou } }
    let dropped = yourGroup.flatMap { $0 > bunchIndex ? ((clusters[bunchIndex].last?.distance ?? you.distance) - you.distance) / pace : nil }
    var position = RacePosition(place: place, fieldSize: riders.count, gapToLeaderSeconds: max(0, leaderGap),
                                metresToGo: max(0, run.finishM - you.distance), groups: groups, droppedSeconds: dropped,
                                sprintPoints: run.sprintPoints[0] ?? 0, komPoints: run.komPoints[0] ?? 0,
                                finished: run.finishTimes[0] != nil)
    let mine = place - 1
    position.ahead = order.indices.contains(mine - 1) ? neighbour(order[mine - 1], run: run) : nil
    position.behind = order.indices.contains(mine + 1) ? neighbour(order[mine + 1], run: run) : nil
    position.etaSeconds = run.finishTimes[0] == nil ? position.metresToGo / yourRacePace(run) : nil
    position.rivals = run.rivals.isEmpty ? nil : rivalGaps(order: order, run: run)
    return position
  }

  /// Your average speed since the gun (m/s), and your speed now until a minute has gone, for the time to the line.
  func yourRacePace(_ run: EventRun) -> Double {
    guard time >= 60 else { return max(you.speed, 4) }
    return max(4, (you.distance - run.yourStartM) / time)
  }

  func neighbour(_ rider: GroupRider, run: EventRun) -> RacePosition.Neighbour {
    RacePosition.Neighbour(name: rider.name, gapSeconds: raceGap(to: rider, run: run))
  }

  /// Seconds `rider` is ahead of you (positive) or behind: by time over the line where both have crossed, by an
  /// estimate where one has, and by the road at the speed of whoever's behind where neither has.
  func raceGap(to rider: GroupRider, run: EventRun) -> Double {
    let yours = run.finishTimes[0], theirs = run.finishTimes[rider.id]
    switch (yours, theirs) {
    case let (mine?, them?): return mine - them
    case let (mine?, nil): return mine - (time + max(0, run.finishM - rider.distance) / max(rider.speed, 4))
    case let (nil, them?): return time + max(0, run.finishM - you.distance) / max(you.speed, 4) - them
    case (nil, nil):
      let behind = rider.distance > you.distance ? you : rider
      return (rider.distance - you.distance) / max(behind.speed, 4)
    }
  }

  /// How the event went for you, from the results so far: those over the line by time, the rest by how far they'd got.
  public func eventResult(eventID: String, fieldSize: Int? = nil, top: Int = 10) -> EventResult? {
    guard let run else { return nil }
    let order = raceOrder()
    let yourPlace = run.finishTimes[0] != nil ? order.firstIndex { $0.isYou }.map { $0 + 1 } : nil
    guard run.isRace else {
      var result = EventResult(eventID: eventID, kind: run.kind, name: run.name, place: nil, fieldSize: riders.count,
                               seconds: run.finishTimes[0])
      result.leftAfterSeconds = run.leftAt
      result.stickyBottles = run.bottles > 0 ? run.bottles : nil
      return result
    }
    let category = you.category
    let mates = order.filter { $0.category == category }
    let rows = order.enumerated().map { index, rider in
      EventResult.Row(place: index + 1, name: rider.name, category: rider.category, seconds: run.finishTimes[rider.id],
                      sprintPoints: run.sprintPoints[rider.id] ?? 0, komPoints: run.komPoints[rider.id] ?? 0, isYou: rider.isYou)
    }
    let shown = Array(rows.prefix(top)) + rows.dropFirst(top).filter(\.isYou)
    let winner = run.finishOrder.first.flatMap { run.finishTimes[$0] }
    // Yours when you finished with the field's most points, ties shared.
    let jerseys: [EventResult.Jersey] = yourPlace == nil ? [] : [(EventResult.Jersey.sprint, run.sprintPoints), (.kom, run.komPoints)]
      .compactMap { jersey, points in
        let yours = points[0] ?? 0
        return yours > 0 && yours >= (points.values.max() ?? 0) ? jersey : nil
      }
    return EventResult(eventID: eventID, kind: run.kind, name: run.name, place: yourPlace, fieldSize: fieldSize ?? riders.count,
                       category: category, categoryPlace: yourPlace == nil ? nil : mates.firstIndex { $0.isYou }.map { $0 + 1 },
                       categorySize: mates.count, seconds: run.finishTimes[0],
                       gapSeconds: both(run.finishTimes[0], winner).map { $0.0 - $0.1 },
                       sprintPoints: run.sprintPoints[0] ?? 0, komPoints: run.komPoints[0] ?? 0, rows: shown, jerseys: jerseys,
                       rivals: run.rivals.isEmpty ? nil : rivalOutcomes(order: order, run: run))
  }
}

private func both(_ a: Double?, _ b: Double?) -> (Double, Double)? {
  guard let a, let b else { return nil }
  return (a, b)
}
