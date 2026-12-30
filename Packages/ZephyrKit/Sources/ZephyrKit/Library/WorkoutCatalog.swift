import Foundation

/// The workouts, exercises and strength sessions Zephyr plans from, as the Worker serves them at `/api/catalog`: every
/// workout at every length, both variants already expanded with their load and zones.
public struct WorkoutCatalog: Codable, Hashable, Sendable {
  /// A power zone with how it should feel: Borg CR10 and the share of threshold heart rate, none above VO2max.
  public struct ZoneFeel: Codable, Hashable, Sendable {
    public var index: Int
    public var name: String
    public var lower: Double
    public var upper: Double?
    public var rpe: [Int]
    public var heartRate: [Double]?
  }

  public var version: String
  public var workouts: [WorkoutTemplate]
  /// One workout per family, the length closest to an hour, in library order.
  public var families: [String]
  public var exercises: [Exercise]
  public var strengthSessions: [StrengthSessionTemplate]
  public var zones: [ZoneFeel]

  public init(version: String, workouts: [WorkoutTemplate], families: [String] = [], exercises: [Exercise],
              strengthSessions: [StrengthSessionTemplate], zones: [ZoneFeel] = []) {
    self.version = version
    self.workouts = workouts
    self.families = families
    self.exercises = exercises
    self.strengthSessions = strengthSessions
    self.zones = zones
  }

  public static let empty = WorkoutCatalog(version: "", workouts: [], exercises: [], strengthSessions: [])

  public static func decode(_ data: Data) throws -> WorkoutCatalog {
    try JSONDecoder().decode(WorkoutCatalog.self, from: data)
  }

  public func encoded() throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return try encoder.encode(self)
  }
}
