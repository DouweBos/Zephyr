// Ride/RideStatusTypes.swift
// ZephyrKit
//
// What the ride engine says about a ride in progress, as the app and the phone show it: the bunch's standings, a race's
// position, lines, fence and bottle, rivals, race watch and the announcer's lines. Data only: the engine runs the ride.

import Foundation

/// Dropped from a group ride: how far back the group's last rider is, and whether the sticky bottle is ready, cooling
/// down or towing you now.
nonisolated public struct CatchUpStatus: Hashable, Sendable, Codable {
  public let metresToGroup: Double
  /// Seconds until the bottle can be taken again; 0 when it's ready.
  public let readyInSeconds: Int
  public let isTowing: Bool

  public init(metresToGroup: Double, readyInSeconds: Int, isTowing: Bool) {
    self.metresToGroup = metresToGroup
    self.readyInSeconds = readyInSeconds
    self.isTowing = isTowing
  }

  public var isReady: Bool { readyInSeconds == 0 && !isTowing }
}

/// One sprint or KOM line crossed: its name, the lap, and the points given so far.
nonisolated public struct LineResult: Hashable, Sendable, Identifiable, Codable {
  public let key: String
  public let name: String
  public let kind: Segment.Kind
  public let lap: Int
  public internal(set) var top: [Scorer]
  public var id: String { key }

  public init(key: String, name: String, kind: Segment.Kind, lap: Int, top: [Scorer]) {
    self.key = key
    self.name = name
    self.kind = kind
    self.lap = lap
    self.top = top
  }

  public struct Scorer: Hashable, Sendable, Codable {
    public let name: String
    public let points: Int
    public let isYou: Bool

    public init(name: String, points: Int, isYou: Bool) {
      self.name = name
      self.points = points
      self.isYou = isYou
    }
  }

  public var yours: Scorer? { top.first(where: \.isYou) }
}

/// Off the front of a group ride: how far you're ahead of its leader, how far past the fence, and how long you have to
/// ease off before you leave the event.
nonisolated public struct FenceStatus: Hashable, Sendable, Codable {
  /// Your lead over the leader in seconds at your speed.
  public let aheadSeconds: Double
  public let pastFenceM: Double
  public let secondsLeft: Int

  public init(aheadSeconds: Double, pastFenceM: Double, secondsLeft: Int) {
    self.aheadSeconds = aheadSeconds
    self.pastFenceM = pastFenceM
    self.secondsLeft = secondsLeft
  }

  /// The countdown's last seconds: the warning becomes "ease off or you leave".
  public var isLastSeconds: Bool { secondsLeft <= 10 }
}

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

/// A row of the rider list: who, how hard they're riding, and how far ahead of you (positive) or behind in seconds.
nonisolated public struct GroupStanding: Hashable, Sendable, Identifiable, Codable {
  public let id: Int
  public let name: String
  public let wattsPerKg: Double
  public let gapSeconds: Double
  public let isYou: Bool
  /// A pacer, or an event's group ride leader.
  public let isPacer: Bool
  /// A rival you picked for the race; read past by phones from before rivals.
  public let isRival: Bool
  /// Two-letter country code, shown as text; nil for you and an event's riders.
  public let country: String?

  public init(id: Int, name: String, wattsPerKg: Double, gapSeconds: Double, isYou: Bool, isPacer: Bool = false,
              isRival: Bool = false, country: String? = nil) {
    self.id = id
    self.name = name
    self.wattsPerKg = wattsPerKg
    self.gapSeconds = gapSeconds
    self.isYou = isYou
    self.isPacer = isPacer
    self.isRival = isRival
    self.country = country
  }

  private enum CodingKeys: String, CodingKey {
    case id, name, wattsPerKg, gapSeconds, isYou, isRival, country
    case isPacer = "isPacePartner"
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    id = try container.decode(Int.self, forKey: .id)
    name = try container.decode(String.self, forKey: .name)
    wattsPerKg = try container.decode(Double.self, forKey: .wattsPerKg)
    gapSeconds = try container.decode(Double.self, forKey: .gapSeconds)
    isYou = try container.decode(Bool.self, forKey: .isYou)
    isPacer = try container.decodeIfPresent(Bool.self, forKey: .isPacer) ?? false
    isRival = try container.decodeIfPresent(Bool.self, forKey: .isRival) ?? false
    country = try container.decodeIfPresent(String.self, forKey: .country)
  }
}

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

  private struct RiderKey: CodingKey {
    var stringValue: String { "rider" }
    var intValue: Int? { nil }
    init() {}
    init?(stringValue: String) { guard stringValue == "rider" else { return nil } }
    init?(intValue: Int) { nil }
  }

  /// As the ride engine writes it: `"leader"`, `"nextToFinish"`, `"rival"` or `{"rider": id}`.
  public init(from decoder: Decoder) throws {
    if let name = try? decoder.singleValueContainer().decode(String.self) {
      switch name {
      case "leader": self = .leader
      case "nextToFinish": self = .nextToFinish
      case "rival": self = .rival
      default: throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "No watch target \(name)"))
      }
      return
    }
    self = .rider(try decoder.container(keyedBy: RiderKey.self).decode(Int.self, forKey: RiderKey()))
  }

  public func encode(to encoder: Encoder) throws {
    switch self {
    case .leader: var c = encoder.singleValueContainer(); try c.encode("leader")
    case .nextToFinish: var c = encoder.singleValueContainer(); try c.encode("nextToFinish")
    case .rival: var c = encoder.singleValueContainer(); try c.encode("rival")
    case .rider(let id):
      var c = encoder.container(keyedBy: RiderKey.self)
      try c.encode(id, forKey: RiderKey())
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

/// A line about the race round you in a free ride (a rider attacking, the breakaway going or being caught, a sprint
/// starting, a KOM line coming up), or about the rider's progress in any ride (a new level, a badge).
nonisolated public struct RideAnnouncement: Hashable, Sendable {
  public enum Kind: String, Hashable, Sendable { case attack, breakaway, caught, sprint, kom, levelUp, badge, joined, left, thumbsUp, turnRound }

  public let kind: Kind
  public let message: String
  /// A level-up's new level and what it unlocked, for the moment the HUD makes of it.
  public let level: Int?
  public let unlock: String?
  /// The world's rider a thumbs-up came from, to give one back; nil for one given.
  public let rider: Int?

  public init(kind: Kind, message: String, level: Int? = nil, unlock: String? = nil, rider: Int? = nil) {
    self.kind = kind
    self.message = message
    self.level = level
    self.unlock = unlock
    self.rider = rider
  }

  /// A thumbs-up that can be given back.
  public var canThumbBack: Bool { kind == .thumbsUp && rider != nil }

  /// How long it shows: a level-up is a moment of its own, the rest one calm line.
  public var showSeconds: Double { kind == .levelUp ? 8 : 5 }

  /// A line about the race, said only when riding free.
  public var isRace: Bool { [.attack, .breakaway, .caught, .sprint, .kom].contains(kind) }

  public var symbol: String {
    switch kind {
    case .attack: "bolt.horizontal.fill"
    case .breakaway: "arrow.up.forward"
    case .caught: "person.3.fill"
    case .sprint: "flag.checkered"
    case .kom: "mountain.2.fill"
    case .levelUp: "arrow.up.circle.fill"
    case .badge: "checkmark.seal.fill"
    case .joined: "person.badge.plus"
    case .left: "person.badge.minus"
    case .thumbsUp: "hand.thumbsup.fill"
    case .turnRound: "arrow.uturn.backward"
    }
  }
}

/// A segment pass as the HUD shows it.
nonisolated public enum SegmentTimer {
  /// Your pass under way.
  public struct Live: Hashable, Sendable {
    public let segment: Segment
    public let elapsed: Double
    public let metresToGo: Double
    public let fraction: Double
    /// The group's riders who've already finished this pass, fastest first.
    public let field: [FieldTime]

    public init(segment: Segment, elapsed: Double, metresToGo: Double, fraction: Double, field: [FieldTime]) {
      self.segment = segment
      self.elapsed = elapsed
      self.metresToGo = metresToGo
      self.fraction = fraction
      self.field = field
    }
  }
}

extension RiderLook {
  /// The pacers' paints up the ladder, easy to hard.
  public static let pacerPaints: [Paint] = [.mint, .sky, .yellow, .orange, .red, .lilac]

  /// A pacer's kit and bike: the same yoke design and Polderwind print for all, in their own colour, with a white bike
  /// fading into it, so they stand out from the riders round them.
  public static func pacer(_ look: Int) -> RiderLook {
    let paint = pacerPaints[max(0, min(pacerPaints.count - 1, look))]
    return RiderLook(build: look == 2 || look == 4 ? .woman : .rouleur, skin: look == 1 ? .tan : .light, hair: .brown,
                     jersey: paint, accent: .white, design: .yoke, sponsor: .polderwind, helmet: paint, lens: .smoke,
                     frame: .white, fade: paint, rims: .deep, tanWalls: true, socks: paint, shoes: .white)
  }
}
