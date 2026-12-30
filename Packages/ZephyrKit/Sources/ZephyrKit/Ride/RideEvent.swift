import Foundation

/// One event on Zephyr Ride's calendar as its server lays it out (`GET /api/events`): a group ride behind a leader at a
/// stated W/kg, a group workout the field rides in ERG with you, or a race with a pen and a finish line.
nonisolated public struct RideEvent: Hashable, Sendable, Identifiable, Codable {
  public enum Kind: String, Codable, CaseIterable, Sendable {
    case groupRide, groupWorkout, race

    public var title: String {
      switch self {
      case .groupRide: "Group ride"
      case .groupWorkout: "Group workout"
      case .race: "Race"
      }
    }

    public var symbol: String {
      switch self {
      case .groupRide: "person.3.fill"
      case .groupWorkout: "figure.indoor.cycle"
      case .race: "flag.checkered"
      }
    }
  }

  /// Where a race ends: the end of its laps, or the top of the route's climb on the last lap.
  public enum Finish: String, Codable, Sendable {
    case line, summit
  }

  public let id: String
  public let kind: Kind
  public let name: String
  public let start: Date
  public let routeID: String
  public let routeName: String
  public let laps: Int
  /// The group ride leader's W/kg band; they ride its middle.
  public let band: ClosedRange<Double>?
  /// The workout a group workout rides.
  public let workoutID: String?
  /// Bots signed up, not counting you.
  public let fieldSize: Int
  /// A group workout riding the rider's own planned session.
  public let sessionID: String?
  public let finish: Finish?
  /// To the line: every lap, or on a summit finish the laps before the last and the last up to the climb's top.
  public let distanceM: Double
  public let isSummitFinish: Bool
  /// The leader's pace: the band's middle, to a tenth.
  public let leaderWattsPerKg: Double?
  /// When the pen opens, and when the event stops taking riders (a race at the gun, a ride or workout a while after).
  public let penOpens: Date
  public let closes: Date

  public init(id: String, kind: Kind, name: String, start: Date, routeID: String, routeName: String? = nil, laps: Int,
              band: ClosedRange<Double>? = nil, workoutID: String? = nil, fieldSize: Int, sessionID: String? = nil, finish: Finish? = nil,
              distanceM: Double = 0, isSummitFinish: Bool = false, leaderWattsPerKg: Double? = nil, penOpens: Date? = nil,
              closes: Date? = nil) {
    self.id = id
    self.kind = kind
    self.name = name
    self.start = start
    self.routeID = routeID
    self.routeName = routeName ?? routeID
    self.laps = laps
    self.band = band
    self.workoutID = workoutID
    self.fieldSize = fieldSize
    self.sessionID = sessionID
    self.finish = finish
    self.distanceM = distanceM
    self.isSummitFinish = isSummitFinish
    self.leaderWattsPerKg = leaderWattsPerKg
    self.penOpens = penOpens ?? start
    self.closes = closes ?? start
  }

  public enum Availability: Hashable, Sendable {
    /// Not open yet: the pen opens in this many seconds.
    case upcoming(seconds: Double)
    /// In the pen: the start is this many seconds off.
    case pen(seconds: Double)
    /// Started this many seconds ago and still taking riders.
    case lateJoin(seconds: Double)
    /// Under way and closed, or over.
    case closed
  }

  public func availability(at now: Date) -> Availability {
    if now < penOpens { return .upcoming(seconds: penOpens.timeIntervalSince(now)) }
    if now < start { return .pen(seconds: start.timeIntervalSince(now)) }
    if now < closes { return .lateJoin(seconds: now.timeIntervalSince(start)) }
    return .closed
  }

  public func canJoin(at now: Date) -> Bool {
    switch availability(at: now) {
    case .pen, .lateJoin: true
    case .upcoming, .closed: false
    }
  }
}

/// Race categories by FTP per kilo, as Zwift's category enforcement sets them; the server places riders in them.
nonisolated public enum RaceCategory: String, Codable, CaseIterable, Sendable, Comparable {
  case a = "A", b = "B", c = "C", d = "D"

  public static func < (lhs: RaceCategory, rhs: RaceCategory) -> Bool { lhs.rawValue > rhs.rawValue }
}

/// Where an event's furniture stands along its route, as the ride engine lays it out: the arch over the start and the
/// finish (one where a loop race starts and finishes in the same place), and a race's pen behind the start.
nonisolated public struct EventCourseLayout: Hashable, Sendable {
  public enum Arch: UInt8, Hashable, Sendable {
    case start, finish, startFinish

    public var title: String {
      switch self {
      case .start: "Start"
      case .finish: "Finish"
      case .startFinish: "Start · Finish"
      }
    }
  }

  public struct Gate: Hashable, Sendable {
    public let arch: Arch
    public let metres: Double

    public init(arch: Arch, metres: Double) {
      self.arch = arch
      self.metres = metres
    }
  }

  public let gates: [Gate]
  /// A race's pen, metres along the route behind the start.
  public let pen: ClosedRange<Double>?

  public init(gates: [Gate], pen: ClosedRange<Double>?) {
    self.gates = gates
    self.pen = pen
  }
}
