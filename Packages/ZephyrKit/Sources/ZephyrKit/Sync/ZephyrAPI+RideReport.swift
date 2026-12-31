import Foundation

/// The ride summary's report from the backend's engine (`POST /api/ride-report`): this week against the plan with the
/// ride in it, the on-plan streak, how it moved fitness, fatigue and form, and its power bests against the window's.
public struct RideReport: Codable, Hashable, Sendable {
  public struct Week: Codable, Hashable, Sendable {
    public var start: Date
    public var plannedMinutes: Double
    public var doneMinutes: Double
    public var plannedTSS: Double
    public var doneTSS: Double
    /// This ride's part of the done minutes and load.
    public var rideMinutes: Double
    public var rideTSS: Double

    public init(start: Date, plannedMinutes: Double, doneMinutes: Double, plannedTSS: Double, doneTSS: Double,
                rideMinutes: Double, rideTSS: Double) {
      self.start = start
      self.plannedMinutes = plannedMinutes
      self.doneMinutes = doneMinutes
      self.plannedTSS = plannedTSS
      self.doneTSS = doneTSS
      self.rideMinutes = rideMinutes
      self.rideTSS = rideTSS
    }
  }

  public struct Streak: Codable, Hashable, Sendable {
    /// Weeks in a row on plan, this one included once it is.
    public var weeks: Int
    public var thisWeekCounts: Bool
    /// This week's done load over its planned load.
    public var share: Double

    public init(weeks: Int, thisWeekCounts: Bool, share: Double) {
      self.weeks = weeks
      self.thisWeekCounts = thisWeekCounts
      self.share = share
    }
  }

  public struct Form: Codable, Hashable, Sendable {
    public var fitness: Double
    public var fatigue: Double
    public var form: Double
    public var state: FormState

    public init(fitness: Double, fatigue: Double, form: Double) {
      self.fitness = fitness
      self.fatigue = fatigue
      self.form = form
      self.state = FormState(form: form)
    }
  }

  public struct FormChange: Codable, Hashable, Sendable {
    /// The ride's day without it: form as the rider started.
    public var before: Form
    /// With it: fitness and fatigue tonight, form as tomorrow starts.
    public var after: Form

    public init(before: Form, after: Form) {
      self.before = before
      self.after = after
    }
  }

  public struct Best: Codable, Hashable, Sendable, Identifiable {
    public var seconds: Int
    public var ride: Double?
    public var best: Double?
    public var id: Int { seconds }
    /// The ride beat every other ride in the window.
    public var isNew: Bool { (ride ?? 0) > (best ?? 0) && ride != nil }

    public init(seconds: Int, ride: Double?, best: Double?) {
      self.seconds = seconds
      self.ride = ride
      self.best = best
    }
  }

  public struct Bests: Codable, Hashable, Sendable {
    public var windowDays: Int
    public var durations: [Best]

    public init(windowDays: Int, durations: [Best]) {
      self.windowDays = windowDays
      self.durations = durations
    }
  }

  public var week: Week?
  public var streak: Streak
  public var form: FormChange
  public var bests: Bests

  public init(week: Week?, streak: Streak, form: FormChange, bests: Bests) {
    self.week = week
    self.streak = streak
    self.form = form
    self.bests = bests
  }
}

extension ZephyrAPI {
  /// The report for a finished ride, saved or not; nothing is stored.
  public func rideReport(_ activity: Activity) async throws -> RideReport {
    struct Body: Encodable { var activity: Activity }
    var ride = activity.forUpload
    // The report needs the ride's totals and mean-max, not its seconds.
    ride.streams = nil
    return try await send("POST", "api/ride-report", body: Body(activity: ride))
  }
}
