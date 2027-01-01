import Foundation

/// The rider's strength history and next targets, as the backend's engine worked them out (`GET /api/strength`).
public struct StrengthAnswer: Codable, Hashable, Sendable {
  public struct LoggedSet: Codable, Hashable, Sendable {
    public var reps: Int
    public var weightKg: Double

    public init(reps: Int, weightKg: Double) {
      self.reps = reps
      self.weightKg = weightKg
    }
  }

  /// An exercise's sets the last time it was done.
  public struct LastSets: Codable, Hashable, Sendable {
    public var performedAt: Date
    public var templateID: String
    public var isTimed: Bool
    public var sets: [LoggedSet]

    public init(performedAt: Date, templateID: String, isTimed: Bool, sets: [LoggedSet]) {
      self.performedAt = performedAt
      self.templateID = templateID
      self.isTimed = isTimed
      self.sets = sets
    }
  }

  public enum Reason: String, Codable, Hashable, Sendable {
    case start, addWeight, addRep, `repeat`, harderVariant
  }

  /// What to aim for next time: reps (seconds for holds) and, for a loaded variant with a last time, the weight.
  public struct Target: Codable, Hashable, Sendable {
    public var reps: Int
    public var weightKg: Double?
    public var reason: Reason

    public init(reps: Int, weightKg: Double? = nil, reason: Reason) {
      self.reps = reps
      self.weightKg = weightKg
      self.reason = reason
    }
  }

  /// A logged session as Progress lists it.
  public struct SessionBrief: Codable, Hashable, Sendable, Identifiable {
    public var activityId: String
    public var templateID: String
    public var name: String
    public var performedAt: Date
    public var durationMinutes: Int
    public var completedSets: Int
    public var volumeKg: Double
    public var tss: Double

    public var id: String { activityId }
  }

  public var equipment: Equipment
  /// Each exercise's last sets, by exercise id.
  public var last: [String: LastSets]
  /// The next target for every exercise of every session, by template id, then exercise id.
  public var next: [String: [String: Target]]
  /// The latest logged sessions, newest first.
  public var recent: [SessionBrief]
  public var last28Days: Int

  public init(
    equipment: Equipment, last: [String: LastSets] = [:], next: [String: [String: Target]] = [:],
    recent: [SessionBrief] = [], last28Days: Int = 0
  ) {
    self.equipment = equipment
    self.last = last
    self.next = next
    self.recent = recent
    self.last28Days = last28Days
  }

  public func target(session: String, exercise: String) -> Target? { next[session]?[exercise] }

  /// The latest log with the exercise done, with `equipment` (or none recorded): the history's own answer before the
  /// backend's, for a session logged offline.
  public static func lastSets(in logs: [StrengthLog], exerciseID: String, equipment: Equipment) -> LastSets? {
    for log in logs.sorted(by: { $0.performedAt > $1.performedAt }) where log.equipment == nil || log.equipment == equipment {
      guard let entry = log.exercises.first(where: { $0.exerciseID == exerciseID && $0.skipped != true }) else { continue }
      let done = entry.sets.filter(\.completed)
      if done.isEmpty { continue }
      return LastSets(performedAt: log.performedAt, templateID: log.templateID, isTimed: entry.isTimed ?? false,
                      sets: done.map { LoggedSet(reps: $0.reps, weightKg: $0.weightKg) })
    }
    return nil
  }
}

extension ZephyrAPI {
  public func strength() async throws -> StrengthAnswer { try await get("api/strength") }
}
