import Foundation

/// One rider of a group ride: you (id 0) or a bot with their own weight, FTP and habits.
nonisolated public struct GroupRider: Hashable, Sendable, Identifiable {
  /// Who they are on the road: you, a rider of the group round you (or round the pace partner), a solo rider on their
  /// own ride, or the pace partner holding a set W/kg.
  public enum Role: String, Hashable, Sendable { case you, group, solo, pacePartner }

  /// What a group rider is up to beyond riding in the group, each until a time on the ride's clock.
  public enum Move: Hashable, Sendable {
    case none
    /// Away up a climb as hard as their reserve allows.
    case attack(until: Double)
    /// Flat out for a sprint segment's line.
    case sprint(until: Double)
    /// Off the front at about FTP, hoping to stay away.
    case breakaway(until: Double)
    /// Sat up after an effort: easy until the group comes back to them.
    case spent(until: Double)
  }

  public let id: Int
  public let name: String
  public let kg: Double
  public let ftp: Double
  public internal(set) var role: Role
  /// Off the road: a joiner who hasn't turned onto it yet, or a rider who turned off at a junction.
  public internal(set) var isOnRoad = true
  public internal(set) var move = Move.none
  /// Metres along the route, laps included.
  public internal(set) var distance: Double
  /// Metres right of a main road's centre line (shifted towards the centre on narrower roads, `Route.laneShift`).
  public internal(set) var lane: Double
  /// m/s.
  public internal(set) var speed = 0.0
  public internal(set) var power = 0.0
  /// The share of air drag the riders round them take away.
  public internal(set) var draft = 0.0
  /// Joules left above FTP (W′): spent in surges, won back riding below FTP; empty, they can only hold FTP.
  public internal(set) var reserve: Double
  /// The pace partner's W/kg, held whatever the group does, and the pace they're named for (their kit's colour).
  public internal(set) var holdWattsPerKg: Double?
  /// A speed held instead (m/s), with `holdWattsPerKg` its ceiling: a race's neutral roll-out.
  public internal(set) var holdSpeed: Double?
  public internal(set) var partnerPace: PacePartner.Pace?

  /// Share of FTP they ride alone on the flat.
  let pace: Double
  /// Their place in the group's formation: rows ahead (positive) or behind you, two abreast or single file.
  var rank: Int
  /// Seconds they take to answer a change in your speed.
  let reaction: Double
  let phase: Double
  /// Your speed as they've answered it so far.
  var heardSpeed = 0.0
  /// Held up behind a slower wheel this step: they look for a way round.
  var isBlocked = false
  /// Who's held them up, and for how long without a break.
  var blockedBy: Int?
  var blockedS = 0.0
  /// The rider they're going round and the line they took, kept until they're past.
  var passingID: Int?
  var passingLane = 0.0
  /// Metres a second across the road, eased so lane changes are gentle.
  public internal(set) var laneSpeed = 0.0
  /// When a joiner turns onto the road at the next junction ahead, on the ride's clock.
  var joinsAfter: Double?
  /// Leaves the road at the first junction they reach after this time.
  var leavesAfter: Double?
  /// Easing off the back to turn off at the junction ahead, or over an event's line and riding it out.
  var sitsUp = false
  /// An event's category, drawn from their FTP per kilo.
  public internal(set) var category: RaceCategory?

  public var isYou: Bool { id == 0 }
  var isLeaving: Bool { sitsUp }
  public var isPacePartner: Bool { role == .pacePartner }
  public var wattsPerKg: Double { power / kg }
  /// Rpm: coasting below 15 W, spinning faster the harder they ride.
  public var cadence: Double {
    guard power >= 15, ftp > 0 else { return 0 }
    return min(104, max(70, 84 + 22 * (power / ftp - 0.7)))
  }
  public var spot: PackSpot { PackSpot(distance: distance, lane: lane) }
  /// Away on an attack, a sprint or a breakaway.
  public var isAway: Bool {
    switch move {
    case .attack, .sprint, .breakaway: true
    case .none, .spent: false
    }
  }

  init(id: Int, name: String, kg: Double, ftp: Double, distance: Double, lane: Double, role: Role = .group,
       pace: Double = 0.65, rank: Int = 0, reaction: Double = 1, phase: Double = 0, holdWattsPerKg: Double? = nil) {
    self.id = id
    self.name = name
    self.kg = kg
    self.ftp = ftp
    self.distance = distance
    self.lane = lane
    self.role = role
    self.pace = pace
    self.rank = rank
    self.reaction = reaction
    self.phase = phase
    self.holdWattsPerKg = holdWattsPerKg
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
  public let isPacePartner: Bool
  /// A rival you picked for the race; read past by phones from before rivals.
  public let isRival: Bool

  public init(id: Int, name: String, wattsPerKg: Double, gapSeconds: Double, isYou: Bool, isPacePartner: Bool = false,
              isRival: Bool = false) {
    self.id = id
    self.name = name
    self.wattsPerKg = wattsPerKg
    self.gapSeconds = gapSeconds
    self.isYou = isYou
    self.isPacePartner = isPacePartner
    self.isRival = isRival
  }

  private enum CodingKeys: String, CodingKey { case id, name, wattsPerKg, gapSeconds, isYou, isPacePartner, isRival }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    id = try container.decode(Int.self, forKey: .id)
    name = try container.decode(String.self, forKey: .name)
    wattsPerKg = try container.decode(Double.self, forKey: .wattsPerKg)
    gapSeconds = try container.decode(Double.self, forKey: .gapSeconds)
    isYou = try container.decode(Bool.self, forKey: .isYou)
    isPacePartner = try container.decodeIfPresent(Bool.self, forKey: .isPacePartner) ?? false
    isRival = try container.decodeIfPresent(Bool.self, forKey: .isRival) ?? false
  }
}
