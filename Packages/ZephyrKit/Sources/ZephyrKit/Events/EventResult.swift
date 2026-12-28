import Foundation

/// How an event went, saved on its activity: where you finished, your points, and the top of the results.
nonisolated public struct EventResult: Codable, Hashable, Sendable {
  public struct Row: Codable, Hashable, Sendable, Identifiable {
    public let place: Int
    public let name: String
    public let category: RaceCategory?
    /// Seconds from the gun to the line; nil for a rider still out on the road.
    public let seconds: Double?
    public let sprintPoints: Int
    public let komPoints: Int
    public let isYou: Bool
    public var id: Int { place }

    public init(place: Int, name: String, category: RaceCategory?, seconds: Double?, sprintPoints: Int = 0, komPoints: Int = 0,
                isYou: Bool = false) {
      self.place = place
      self.name = name
      self.category = category
      self.seconds = seconds
      self.sprintPoints = sprintPoints
      self.komPoints = komPoints
      self.isYou = isYou
    }
  }

  public let eventID: String
  public let kind: RideEvent.Kind
  public let name: String
  /// Your place over the line, and how many rode it with you.
  public let place: Int?
  public let fieldSize: Int
  public let category: RaceCategory?
  public let categoryPlace: Int?
  public let categorySize: Int?
  public let seconds: Double?
  /// Behind the winner, in seconds.
  public let gapSeconds: Double?
  public let sprintPoints: Int
  public let komPoints: Int
  /// The top of the results, with you added when you're further down.
  public let rows: [Row]
  /// The points jerseys you finished with: the most sprint or KOM points in the field. Optional so older saves read.
  public let jerseys: [Jersey]?

  public enum Jersey: String, Codable, Sendable { case sprint, kom }

  /// How you did against a rival you picked: their place over the line (nil still out), and whether you beat them.
  public struct Rival: Codable, Hashable, Sendable {
    public let name: String
    public let place: Int?
    public let beaten: Bool

    public init(name: String, place: Int?, beaten: Bool) {
      self.name = name
      self.place = place
      self.beaten = beaten
    }
  }

  /// Your rivals, in race order; nil when you picked none. Optional so older saves read.
  public let rivals: [Rival]?

  /// Seconds into the event when you left it, riding off the front of a group ride past its fence; nil when you didn't.
  public var leftAfterSeconds: Double?
  /// Times the sticky bottle pulled you back to a group ride; nil when it never did.
  public var stickyBottles: Int?

  public init(eventID: String, kind: RideEvent.Kind, name: String, place: Int?, fieldSize: Int, category: RaceCategory? = nil,
              categoryPlace: Int? = nil, categorySize: Int? = nil, seconds: Double? = nil, gapSeconds: Double? = nil,
              sprintPoints: Int = 0, komPoints: Int = 0, rows: [Row] = [], jerseys: [Jersey]? = nil, rivals: [Rival]? = nil) {
    self.eventID = eventID
    self.kind = kind
    self.name = name
    self.place = place
    self.fieldSize = fieldSize
    self.category = category
    self.categoryPlace = categoryPlace
    self.categorySize = categorySize
    self.seconds = seconds
    self.gapSeconds = gapSeconds
    self.sprintPoints = sprintPoints
    self.komPoints = komPoints
    self.rows = rows
    self.jerseys = jerseys
    self.rivals = rivals
  }

  /// Your place overall, or in your category when it's better: a category win is a win, as in a race's results.
  public var bestPlace: Int? {
    guard let place else { return nil }
    return min(place, categoryPlace ?? place)
  }

  /// "3rd of 24".
  public var placeLine: String? { place.map { "\(Self.ordinal($0)) of \(fieldSize)" } }
  public var categoryLine: String? {
    guard let category, let categoryPlace, let categorySize else { return nil }
    return "\(Self.ordinal(categoryPlace)) of \(categorySize) in \(category.rawValue)"
  }

  public static func ordinal(_ n: Int) -> String {
    let suffix = (11...13).contains(n % 100) ? "th" : ["th", "st", "nd", "rd", "th", "th", "th", "th", "th", "th"][n % 10]
    return "\(n)\(suffix)"
  }
}

/// Points over each sprint and KOM line, lap by lap, to the first riders across (convention: Zephyr, after the usual
/// 10–8–6 scales of road race points).
public enum EventPoints {
  public static let line = [10, 8, 6, 4, 2, 1]
  public static func points(forPlace place: Int) -> Int { place >= 1 && place <= line.count ? line[place - 1] : 0 }
}
