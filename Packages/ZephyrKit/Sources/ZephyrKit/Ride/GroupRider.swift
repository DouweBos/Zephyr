import Foundation

/// One rider of a group ride: you (id 0) or a bot with their own weight, FTP and habits.
nonisolated public struct GroupRider: Hashable, Sendable, Identifiable {
  public let id: Int
  public let name: String
  public let kg: Double
  public let ftp: Double
  /// Metres along the route, laps included.
  public internal(set) var distance: Double
  /// Metres right of the road's centre line.
  public internal(set) var lane: Double
  /// m/s.
  public internal(set) var speed = 0.0
  public internal(set) var power = 0.0
  /// The share of air drag the riders round them take away.
  public internal(set) var draft = 0.0
  /// Joules left above FTP (W′): spent in surges, won back riding below FTP; empty, they can only hold FTP.
  public internal(set) var reserve: Double

  /// Share of FTP they ride alone on the flat.
  let pace: Double
  /// Metres ahead of you (negative behind) they settle at while riding with you.
  let slot: Double
  let homeLane: Double
  /// Seconds they take to answer a change in your speed.
  let reaction: Double
  let phase: Double
  /// Your speed as they've answered it so far.
  var heardSpeed = 0.0

  public var isYou: Bool { id == 0 }
  public var wattsPerKg: Double { power / kg }
  /// Rpm: coasting below 15 W, spinning faster the harder they ride.
  public var cadence: Double {
    guard power >= 15, ftp > 0 else { return 0 }
    return min(104, max(70, 84 + 22 * (power / ftp - 0.7)))
  }
  public var spot: PackSpot { PackSpot(distance: distance, lane: lane) }

  init(id: Int, name: String, kg: Double, ftp: Double, distance: Double, lane: Double, pace: Double = 0.65, slot: Double = 0,
       reaction: Double = 1, phase: Double = 0) {
    self.id = id
    self.name = name
    self.kg = kg
    self.ftp = ftp
    self.distance = distance
    self.lane = lane
    self.pace = pace
    self.slot = slot
    homeLane = lane
    self.reaction = reaction
    self.phase = phase
    reserve = GroupRide.reserveJ
  }
}

/// A row of the rider list: who, how hard they're riding, and how far ahead of you (positive) or behind in seconds.
nonisolated public struct GroupStanding: Hashable, Sendable, Identifiable, Codable {
  public let id: Int
  public let name: String
  public let wattsPerKg: Double
  public let gapSeconds: Double
  public let isYou: Bool

  public init(id: Int, name: String, wattsPerKg: Double, gapSeconds: Double, isYou: Bool) {
    self.id = id
    self.name = name
    self.wattsPerKg = wattsPerKg
    self.gapSeconds = gapSeconds
    self.isYou = isYou
  }
}

extension GroupRide {
  /// Invented riders; a seed picks the group from them.
  static let names = [
    "Mara Kessel", "Joost Verhagen", "Lena Ostrow", "Tomas Reyes", "Ines Duarte", "Pieter Hals", "Noor Basri", "Felix Arnaud",
    "Sanne Mol", "Ruben Oakes", "Ada Lindqvist", "Milo Ferrante", "Yara Haddad", "Kenji Morita", "Elif Kaya", "Bram de Wit",
    "Clara Voss", "Dario Conti", "Freya Holm", "Oskar Brandt", "Lucía Prado", "Wim Ketel", "Hana Novak", "Theo Marsh"
  ]
  /// Where riders settle round you: one on the wheel in front, the rest ahead, behind and alongside.
  static let slots: [Double] = [3.0, -3.0, 5.6, 8.2, -5.8, 10.8, -8.6, 13.4, -11.2]
  static let lanes: [Double] = [3.75, 3.7, 2.95, 3.8, 3.0, 3.6, 2.9, 3.85, 3.1]

  /// The bots a seed gives: weights of 58–86 kg, FTPs of 2.6–4.3 W/kg, each with their own pace and reactions.
  static func bots(seed: UInt64, count: Int, at distance: Double) -> [GroupRider] {
    var random = SeededRandom(seed: seed)
    let names = Self.names.shuffled(using: &random)
    return (0..<min(count, slots.count)).map { k in
      let kg = Double.random(in: 58...86, using: &random)
      let wkg = Double.random(in: 2.6...4.3, using: &random)
      let slot = slots[k] + Double.random(in: -0.2...0.2, using: &random)
      return GroupRider(id: k + 1, name: names[k % names.count], kg: kg, ftp: (wkg * kg).rounded(),
                        distance: distance + slot, lane: lanes[k], pace: Double.random(in: 0.55...0.75, using: &random),
                        slot: slot, reaction: Double.random(in: 0.4...1.2, using: &random),
                        phase: Double.random(in: 0...(2 * .pi), using: &random))
    }
  }
}
