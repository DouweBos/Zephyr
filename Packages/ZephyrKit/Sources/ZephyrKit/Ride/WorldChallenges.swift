import Foundation

/// Zephyr Ride's community challenges as `GET /api/world/challenges` (or, signed in, `GET /api/challenges`) answers them
/// (`ChallengesAnswer` in api/): the week's distance or the year's end, a Route of the Week and a Climb of the Week.
nonisolated public struct WorldChallenges: Codable, Hashable, Sendable {
  public struct Challenge: Codable, Hashable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable { case distance, route, climb }
    public enum Unit: String, Codable, Sendable { case km, laps, ascents }

    /// The rider's part, awarded by the server from their uploaded rides.
    public struct Progress: Codable, Hashable, Sendable {
      public var value: Double
      public var joined: Bool
      public var completedAt: Date?
      public var bestSeconds: Int?

      public init(value: Double, joined: Bool, completedAt: Date? = nil, bestSeconds: Int? = nil) {
        self.value = value
        self.joined = joined
        self.completedAt = completedAt
        self.bestSeconds = bestSeconds
      }
    }

    public let id: String
    public let kind: Kind
    public let title: String
    public let detail: String
    public let starts: Date
    public let ends: Date
    public let target: Double
    public let unit: Unit
    public let routeID: String?
    public let segmentID: String?
    public var participants: Int
    public var rider: Progress?

    public init(id: String, kind: Kind, title: String, detail: String, starts: Date, ends: Date, target: Double, unit: Unit,
                routeID: String? = nil, segmentID: String? = nil, participants: Int, rider: Progress? = nil) {
      self.id = id
      self.kind = kind
      self.title = title
      self.detail = detail
      self.starts = starts
      self.ends = ends
      self.target = target
      self.unit = unit
      self.routeID = routeID
      self.segmentID = segmentID
      self.participants = participants
      self.rider = rider
    }

    /// Days left counting today, as the server counts them.
    public func daysLeft(at now: Date) -> Int { max(0, Int((ends.timeIntervalSince(now) / 86_400).rounded(.up))) }

    /// The rider's share of the target, 0 to 1; nil before the server has answered for them.
    public var share: Double? { rider.map { min(1, max(0, $0.value / max(target, 1))) } }
  }

  /// Unix seconds the answer was worked out at.
  public let at: Int
  public var challenges: [Challenge]

  public init(at: Int, challenges: [Challenge]) {
    self.at = at
    self.challenges = challenges
  }
}

// MARK: - Offline

/// The backend's seeded challenges (engine/src/world/challenges.ts) worked out here, so the lobby shows the same week
/// offline; a golden from the engine keeps the two equal. Progress stays the server's.
extension WorldChallenges {
  static let weekS = 604_800
  static let mondayS = 345_600
  static let people = 3_000
  static let weeklyKm = [100, 150, 200, 250]
  static let yearEndKm = 500

  static let routes: [(id: String, name: String)] = [
    ("polder-loop", "Polder Loop"), ("windmill-run", "Windmill Run"), ("mills-and-marsh", "Mills and Marsh"),
    ("newland-ring", "Newland Ring"), ("harbour-loop", "Harbour Loop"), ("cliffs-and-vines", "Cliffs and Vines"),
    ("lighthouse-loop", "Lighthouse Loop"), ("north-coast", "North Coast"), ("two-bays", "Two Bays"),
    ("polder-classic", "Polder Classic"), ("tern-isle", "Tern Isle"), ("beech-hills", "Hedgerow Hills"), ("ridgeway", "Ridgeway"),
    ("valley-circuit", "Valley Circuit"), ("pinewood-gravel", "Pinewood Gravel"), ("chapel-circuit", "Chapel Circuit"),
    ("three-walls", "Three Walls"), ("old-isle", "Old Isle"), ("gull-head", "Gull Head"), ("col-du-vent", "Col du Vent"),
    ("high-passes", "High Passes"),
  ]

  static let climbs: [(segmentID: String, name: String, routeID: String)] = [
    ("fort-street", "Fort Street", "harbour-crit"), ("cobblers-wall", "Cobbler's Wall", "polder-classic"),
    ("beacon-hill", "Beacon Hill", "beacon-loop"), ("chapel-wall", "Chapel Wall", "chapel-circuit"),
    ("isle-hill", "Isle Hill", "old-isle"), ("gull-head", "Gull Head", "gull-head"),
    ("col-du-vent-south", "Col du Vent, south side", "col-du-vent"), ("col-du-vent-north", "Col du Vent, north side", "the-long-road"),
    ("ventoux-bedoin", "Mont Ventoux", "ventoux-bedoin"), ("alpe-dhuez", "Alpe d'Huez", "alpe-dhuez"),
    ("stelvio-prato", "Passo dello Stelvio", "stelvio-prato"), ("koppenberg", "Koppenberg", "koppenberg"),
  ]

  static func takeUp(_ kind: Challenge.Kind) -> Double {
    switch kind {
    case .distance: 0.38
    case .route: 0.22
    case .climb: 0.17
    }
  }

  /// FNV-1a over UTF-16 units, as the engine hashes.
  static func hash(_ text: String) -> UInt32 {
    var h: UInt32 = 0x811c_9dc5
    for unit in text.utf16 {
      h ^= UInt32(unit)
      h = h &* 0x0100_0193
    }
    return h
  }

  static func participants(id: String, kind: Challenge.Kind, starts: Int, ends: Int, at: Int) -> Int {
    let minute = Int((Double(at) / 60).rounded(.down)) * 60
    let elapsed = min(1, max(0, Double(minute - starts) / Double(ends - starts)))
    let jitter = 0.9 + (0.2 * Double(hash(id) % 1000)) / 1000
    return Int((Double(people) * takeUp(kind) * (0.3 + 0.7 * elapsed.squareRoot()) * jitter).rounded())
  }

  /// The challenges running at unix second `at`, as the server would answer without sign-ups.
  public static func seeded(at: Int) -> WorldChallenges {
    let week = Int((Double(at - mondayS) / Double(weekS)).rounded(.down))
    let starts = mondayS + week * weekS
    let ends = starts + weekS
    func make(_ id: String, _ kind: Challenge.Kind, _ title: String, _ detail: String, _ target: Int, _ unit: Challenge.Unit,
              route: String? = nil, segment: String? = nil, from: Int = starts, to: Int = ends) -> Challenge {
      Challenge(id: id, kind: kind, title: title, detail: detail, starts: Date(timeIntervalSince1970: TimeInterval(from)),
                ends: Date(timeIntervalSince1970: TimeInterval(to)), target: Double(target), unit: unit, routeID: route,
                segmentID: segment, participants: participants(id: id, kind: kind, starts: from, ends: to, at: at))
    }
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = TimeZone(identifier: "UTC")!
    let year = utc.component(.year, from: Date(timeIntervalSince1970: TimeInterval(at)))
    let festiveStart = Int(utc.date(from: DateComponents(year: year, month: 12, day: 24))!.timeIntervalSince1970)
    let festiveEnd = Int(utc.date(from: DateComponents(year: year + 1, month: 1, day: 1))!.timeIntervalSince1970)
    let km = weeklyKm[Int(hash("distance:\(week)") % UInt32(weeklyKm.count))]
    let distance = at >= festiveStart && at < festiveEnd
      ? make("year-end-\(year)", .distance, "Year's End \(yearEndKm)", "Ride \(yearEndKm) km between 24 and 31 December.", yearEndKm, .km,
             from: festiveStart, to: festiveEnd)
      : make("distance-w\(week)", .distance, "\(km) km this week", "Ride \(km) km by Sunday night.", km, .km)
    let route = routes[Int(hash("route:\(week)") % UInt32(routes.count))]
    let climb = climbs[Int(hash("climb:\(week)") % UInt32(climbs.count))]
    return WorldChallenges(at: at, challenges: [
      distance,
      make("route-w\(week)", .route, route.name, "Route of the Week: ride a full lap of \(route.name).", 1, .laps, route: route.id),
      make("climb-w\(week)", .climb, climb.name, "Climb of the Week: ride \(climb.name) to the top.", 1, .ascents, route: climb.routeID,
           segment: climb.segmentID),
    ])
  }
}

extension ZephyrAPI {
  /// The week's challenges everyone sees, signed in or not.
  public func worldChallenges() async throws -> WorldChallenges {
    try await get("api/world/challenges", authenticated: false)
  }

  /// The week's challenges with the rider's progress.
  public func challenges() async throws -> WorldChallenges {
    try await get("api/challenges")
  }

  /// Joins a running challenge; the answer is them all, as `challenges()` gives.
  public func joinChallenge(id: String) async throws -> WorldChallenges {
    try await send("POST", "api/challenges/\(id)/join", body: Optional<String>.none)
  }
}
