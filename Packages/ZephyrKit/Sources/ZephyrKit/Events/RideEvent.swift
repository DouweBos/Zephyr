import Foundation

/// One event on Zephyr Ride's calendar, ridden with a field of bots: a group ride behind a leader at a stated W/kg, a
/// group workout the field rides in ERG with you, or a race with a pen, a neutral roll-out and a finish line.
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

  public let id: String
  public let kind: Kind
  public let name: String
  public let start: Date
  public let routeID: String
  public let laps: Int
  /// The group ride leader's W/kg band; they ride its middle.
  public let band: ClosedRange<Double>?
  /// The workout a group workout rides.
  public var workoutID: String?
  /// Bots signed up, not counting you.
  public let fieldSize: Int
  /// A group workout riding the rider's own planned session.
  public var sessionID: String?
  /// Where a race ends: the end of its laps, or the top of the route's climb on the last lap.
  public var finish: Finish?

  public enum Finish: String, Codable, Sendable {
    case line, summit
  }

  public init(id: String, kind: Kind, name: String, start: Date, routeID: String, laps: Int, band: ClosedRange<Double>? = nil,
              workoutID: String? = nil, fieldSize: Int, sessionID: String? = nil, finish: Finish? = nil) {
    self.id = id
    self.kind = kind
    self.name = name
    self.start = start
    self.routeID = routeID
    self.laps = laps
    self.band = band
    self.workoutID = workoutID
    self.fieldSize = fieldSize
    self.sessionID = sessionID
    self.finish = finish
  }

  public var route: Route? { RouteLibrary.route(id: routeID) }
  public var isSummitFinish: Bool { kind == .race && finish == .summit }
  /// To the line: every lap, or on a summit finish the laps before the last and the last up to the climb's top.
  public var distanceM: Double {
    guard let route else { return 0 }
    guard isSummitFinish, let summit = route.summitM else { return route.lengthM * Double(laps) }
    return route.lengthM * Double(laps - 1) + summit
  }
  /// The leader's pace: the band's middle, to a tenth.
  public var leaderWattsPerKg: Double? { band.map { (($0.lowerBound + $0.upperBound) / 2 * 10).rounded() / 10 } }

  /// The pen opens this long before the start (convention: Zwift opens its pens about 10 minutes ahead).
  public static let penOpensS = 600.0
  /// Group rides and workouts take riders this long after the start, dropped in with the field; races close at the gun.
  public static let lateJoinS = 600.0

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
    let toStart = start.timeIntervalSince(now)
    if toStart > Self.penOpensS { return .upcoming(seconds: toStart - Self.penOpensS) }
    if toStart > 0 { return .pen(seconds: toStart) }
    if kind != .race, -toStart < Self.lateJoinS { return .lateJoin(seconds: -toStart) }
    return .closed
  }

  public func canJoin(at now: Date) -> Bool {
    switch availability(at: now) {
    case .pen, .lateJoin: true
    case .upcoming, .closed: false
    }
  }
}

/// Race categories by FTP per kilo, as Zwift's category enforcement sets them for open events [E3 in Events].
nonisolated public enum RaceCategory: String, Codable, CaseIterable, Sendable, Comparable {
  case a = "A", b = "B", c = "C", d = "D"

  /// The lowest FTP W/kg (and watts) each category takes.
  public var floor: (wattsPerKg: Double, watts: Double) {
    switch self {
    case .a: (4.2, 250)
    case .b: (3.36, 200)
    case .c: (2.63, 150)
    case .d: (0, 0)
    }
  }

  /// The W/kg a category's field is drawn from: its floor to the next one up (A to 5.4, D from 1.8).
  public var range: ClosedRange<Double> {
    switch self {
    case .a: 4.2...5.4
    case .b: 3.36...4.2
    case .c: 2.63...3.36
    case .d: 1.8...2.63
    }
  }

  public static func of(ftp: Double, kg: Double) -> RaceCategory {
    let wkg = ftp / max(kg, 1)
    return [.a, .b, .c].first { wkg >= $0.floor.wattsPerKg && ftp >= $0.floor.watts } ?? .d
  }

  public var above: RaceCategory? { RaceCategory.allCases.firstIndex(of: self).flatMap { $0 > 0 ? RaceCategory.allCases[$0 - 1] : nil } }
  public var below: RaceCategory? {
    RaceCategory.allCases.firstIndex(of: self).flatMap { $0 < RaceCategory.allCases.count - 1 ? RaceCategory.allCases[$0 + 1] : nil }
  }

  public static func < (lhs: RaceCategory, rhs: RaceCategory) -> Bool { lhs.rawValue > rhs.rawValue }
}
