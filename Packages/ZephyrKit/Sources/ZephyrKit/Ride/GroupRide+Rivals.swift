import Foundation

/// A rider of the race's field offered as a rival: who, their W/kg at FTP, their category, and whether they're yours.
nonisolated public struct RivalPick: Hashable, Sendable, Codable, Identifiable {
  public let id: Int
  public let name: String
  public let wattsPerKg: Double
  public let category: RaceCategory?
  public let isRival: Bool

  public init(id: Int, name: String, wattsPerKg: Double, category: RaceCategory?, isRival: Bool) {
    self.id = id
    self.name = name
    self.wattsPerKg = wattsPerKg
    self.category = category
    self.isRival = isRival
  }
}

/// The race's field offered by strength next to yours: riders around you, easier and faster, and those you've picked.
nonisolated public struct RivalPicks: Hashable, Sendable, Codable {
  public let yourWattsPerKg: Double
  public let around: [RivalPick]
  public let easier: [RivalPick]
  public let faster: [RivalPick]
  public let rivals: [RivalPick]

  public init(yourWattsPerKg: Double, around: [RivalPick], easier: [RivalPick], faster: [RivalPick], rivals: [RivalPick]) {
    self.yourWattsPerKg = yourWattsPerKg
    self.around = around
    self.easier = easier
    self.faster = faster
    self.rivals = rivals
  }
}

/// A rival on the race card: their place on the road and seconds ahead of you (positive) or behind.
nonisolated public struct RivalGap: Hashable, Sendable, Codable, Identifiable {
  public let id: Int
  public let name: String
  public let place: Int
  public let gapSeconds: Double

  public init(id: Int, name: String, place: Int, gapSeconds: Double) {
    self.id = id
    self.name = name
    self.place = place
    self.gapSeconds = gapSeconds
  }
}

nonisolated extension GroupRide {
  /// Riders within this share of your W/kg at FTP are "around you"; below it easier, above it faster (convention: JOIN
  /// Ride's quick picks; unreviewed for 5%).
  public static let rivalAroundShare = 0.05

  /// The field offered as rivals, `limit` in each band nearest your W/kg first; races only.
  public func rivalPicks(limit: Int = 4) -> RivalPicks? {
    guard let run, run.isRace, you.kg > 0 else { return nil }
    let yours = you.ftp / you.kg
    func pick(_ rider: GroupRider) -> RivalPick {
      RivalPick(id: rider.id, name: rider.name, wattsPerKg: rider.ftp / rider.kg, category: rider.category,
                isRival: run.rivals.contains(rider.id))
    }
    let field = bots.map(pick).sorted { abs($0.wattsPerKg - yours) < abs($1.wattsPerKg - yours) }
    let band = yours * Self.rivalAroundShare
    return RivalPicks(yourWattsPerKg: yours,
                      around: Array(field.filter { abs($0.wattsPerKg - yours) <= band }.prefix(limit)),
                      easier: Array(field.filter { $0.wattsPerKg < yours - band }.prefix(limit)),
                      faster: Array(field.filter { $0.wattsPerKg > yours + band }.prefix(limit)),
                      rivals: field.filter(\.isRival).sorted { $0.name < $1.name })
  }

  /// Picks `id` as a rival, or lets them go; in a race only, from the pen to the line.
  public mutating func toggleRival(_ id: Int) {
    guard run?.isRace == true, id != 0, riders.contains(where: { $0.id == id }) else { return }
    if run?.rivals.contains(id) == true { run?.rivals.remove(id) } else { run?.rivals.insert(id) }
  }

  public var rivalIDs: Set<Int> { run?.rivals ?? [] }

  /// Your rivals' places and gaps, in race order.
  func rivalGaps(order: [GroupRider], run: EventRun) -> [RivalGap] {
    order.enumerated().filter { run.rivals.contains($0.element.id) }.map { index, rider in
      RivalGap(id: rider.id, name: rider.name, place: index + 1, gapSeconds: raceGap(to: rider, run: run))
    }
  }

  /// How you did against each rival: their place, and whether you beat them over the line.
  func rivalOutcomes(order: [GroupRider], run: EventRun) -> [EventResult.Rival] {
    let yours = order.firstIndex { $0.isYou }
    return order.enumerated().filter { run.rivals.contains($0.element.id) }.map { index, rider in
      let beaten = run.finishTimes[0] != nil && (yours ?? .max) < index
      return EventResult.Rival(name: rider.name, place: run.finishTimes[rider.id] == nil ? nil : index + 1, beaten: beaten)
    }
  }
}
