import Foundation

/// The workouts, exercises and strength sessions Zephyr plans from, as the Worker serves them at `/api/catalog`.
/// Lengths, load and plans are derived on the device; the catalog only holds what's written.
public struct WorkoutCatalog: Codable, Hashable, Sendable {
  public struct Workout: Codable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var category: WorkoutCategory
    public var notation: String
    public var summary: String
    public var family: String?
    public var test: FitnessTest?
    public var longRide: Bool?
    /// Whether extra lengths are derived; nil picks the default for the category.
    public var scales: Bool?

    public init(
      id: String, name: String, category: WorkoutCategory, notation: String, summary: String, family: String? = nil,
      test: FitnessTest? = nil, longRide: Bool? = nil, scales: Bool? = nil
    ) {
      self.id = id
      self.name = name
      self.category = category
      self.notation = notation
      self.summary = summary
      self.family = family
      self.test = test
      self.longRide = longRide
      self.scales = scales
    }

    var derivesLengths: Bool {
      scales ?? (family == nil && test == nil && longRide != true && ![.recovery, .endurance, .test].contains(category))
    }
  }

  public var version: String
  public var workouts: [Workout]
  public var exercises: [Exercise]
  public var strengthSessions: [StrengthSessionTemplate]

  public init(version: String, workouts: [Workout], exercises: [Exercise], strengthSessions: [StrengthSessionTemplate]) {
    self.version = version
    self.workouts = workouts
    self.exercises = exercises
    self.strengthSessions = strengthSessions
  }

  public static let empty = WorkoutCatalog(version: "", workouts: [], exercises: [], strengthSessions: [])

  public static func decode(_ data: Data) throws -> WorkoutCatalog {
    try JSONDecoder().decode(WorkoutCatalog.self, from: data)
  }

  public func encoded() throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    return try encoder.encode(self)
  }
}
