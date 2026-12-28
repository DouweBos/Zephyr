import Foundation

/// How an event sits with the day's plan: a group workout of the planned session, a stand-in for it, or an extra ride
/// the replan will answer, with what it will do.
public struct EventFit: Hashable, Sendable {
  public enum Verdict: Hashable, Sendable {
    /// The field rides the planned session: it completes it like riding it alone.
    case ridesSession(PlannedSession)
    /// Its load and intensity match the planned ride closely enough to count as it.
    case standsIn(PlannedSession)
    /// Not the session: it counts as a ride all the same, and the replan answers it.
    case offPlan
  }

  public enum Warning: Hashable, Sendable {
    /// A race on a day planned easy (or a rest day with a ride planned tomorrow).
    case hardOnEasyDay(session: String)
    /// A rest day.
    case restDay
    /// Its load is far off the session's (as a share of it).
    case loadOff(session: String, share: Double)
    /// Hard or long enough that tomorrow's ride will ease after it.
    case tomorrowEases

    public var message: String {
      switch self {
      case .hardOnEasyDay(let session):
        "A race is a hard session and today is \(session): the plan reads it as overdone."
      case .restDay: "Today is a rest day: this counts as an extra ride."
      case .loadOff(let session, let share):
        "About \(Int((share * 100).rounded()))% of \(session)'s load, so it can't stand in for it."
      case .tomorrowEases: "Tomorrow's ride will ease after it, as after any hard ride."
      }
    }
  }

  public let event: RideEvent
  public let load: EventLoad?
  public let verdict: Verdict
  public let warnings: [Warning]

  /// The planned session the ride will complete, when it fits the plan.
  public var session: PlannedSession? {
    switch verdict {
    case .ridesSession(let session), .standsIn(let session): session
    case .offPlan: nil
    }
  }
}

public enum EventPlanner {
  /// Races stand in for these: the hard work races are made of, at and above threshold with repeated surges [E2] [E4].
  public static let raceStandsFor: Set<WorkoutCategory> = [.threshold, .vo2max, .anaerobic, .sprint]
  /// A group ride stands in for a ride within this much intensity factor of it (convention: Zephyr).
  public static let groupRideIntensityBand = 0.05

  /// How `event` fits `sessions` (the day's planned sessions) for a rider of `ftp` and `kg`. `tomorrow` is tomorrow's.
  public static func fit(_ event: RideEvent, sessions: [PlannedSession], tomorrow: [PlannedSession] = [], ftp: Double,
                         kg: Double) -> EventFit {
    let load = EventLoadEstimate.estimate(event, ftp: ftp, kg: kg)
    let ride = sessions.first { $0.kind.isRide && $0.status == .planned }
    let template = ride.flatMap { WorkoutLibrary.template(id: $0.kind.templateID) }
    var warnings: [EventFit.Warning] = []
    let eases = load?.needsRecovery == true && tomorrow.contains { $0.kind.isRide && $0.status == .planned }
    guard let ride, let template else {
      if !sessions.contains(where: { $0.status == .planned }) { warnings.append(.restDay) }
      if eases { warnings.append(.tomorrowEases) }
      return EventFit(event: event, load: load, verdict: .offPlan, warnings: warnings)
    }
    if event.kind == .groupWorkout, event.sessionID == ride.id || event.workoutID == template.id {
      return EventFit(event: event, load: load, verdict: .ridesSession(ride), warnings: [])
    }
    let share = (load?.tss ?? 0) / max(ride.plannedTSS, 1)
    let inBand = WorkoutCompliance.loadBand.contains(share)
    let standsIn: Bool = switch event.kind {
    case .race: inBand && raceStandsFor.contains(template.category)
    case .groupRide:
      inBand && abs((load?.intensityFactor ?? 0) - template.intensityFactor(for: ride.kind.variant ?? .outdoor)) <= groupRideIntensityBand
    case .groupWorkout: false
    }
    if standsIn { return EventFit(event: event, load: load, verdict: .standsIn(ride), warnings: []) }
    if event.kind == .race, !ride.isKey { warnings.append(.hardOnEasyDay(session: template.name)) }
    if !inBand { warnings.append(.loadOff(session: template.name, share: share)) }
    if eases || (event.kind == .race && !ride.isKey && load?.needsRecovery == true) { warnings.append(.tomorrowEases) }
    return EventFit(event: event, load: load, verdict: .offPlan, warnings: warnings)
  }

  /// What the route picker offers first: the group workouts of today's session, then events that can stand in for it,
  /// each still open to join or yet to come.
  public static func offers(_ events: [RideEvent], sessions: [PlannedSession], tomorrow: [PlannedSession] = [], at now: Date,
                            ftp: Double, kg: Double, limit: Int = 3) -> [EventFit] {
    let open = events.filter { $0.availability(at: now) != .closed }
    let fits = open.map { fit($0, sessions: sessions, tomorrow: tomorrow, ftp: ftp, kg: kg) }
    let session = fits.filter { if case .ridesSession = $0.verdict { true } else { false } }
    let standIns = fits.filter { if case .standsIn = $0.verdict { true } else { false } }
    return Array((session + standIns).prefix(limit))
  }
}
