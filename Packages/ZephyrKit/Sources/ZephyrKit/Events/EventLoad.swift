import Foundation

/// What an event is expected to cost a rider: how long, how hard (intensity factor) and the training load (TSS).
nonisolated public struct EventLoad: Hashable, Sendable {
  public let minutes: Int
  public let intensityFactor: Double
  public var tss: Double { Double(minutes) / 60 * intensityFactor * intensityFactor * 100 }
  /// Hard or long enough that the replan eases the next day ([Replanning]: IF ≥ 0.85 and ≥ 30 TSS, or ≥ 100 TSS).
  public var needsRecovery: Bool { tss >= 100 || (intensityFactor >= 0.85 && tss >= 30) }
  /// Races are high-intensity sessions: their NP sits at or above FTP for an hour or less [E1] [E4].
  public var isHighIntensity: Bool { intensityFactor >= 0.9 }

  public init(minutes: Int, intensityFactor: Double) {
    self.minutes = minutes
    self.intensityFactor = intensityFactor
  }
}

public enum EventLoadEstimate {
  /// Race intensity factor by duration in minutes: Coggan's bands (≥ 0.95 under 2.5 h, 0.85–0.95 longer) [E1], an hour's
  /// race at about FTP [E1], a half-hour e-race near 1.05 [E5]; linear between the points, flat beyond them.
  public static let raceCurve: [(minutes: Double, intensity: Double)] = [(20, 1.08), (30, 1.05), (60, 1.0), (150, 0.92), (240, 0.88)]

  public static func raceIntensity(minutes: Double) -> Double {
    guard let first = raceCurve.first, let last = raceCurve.last else { return 1 }
    if minutes <= first.minutes { return first.intensity }
    if minutes >= last.minutes { return last.intensity }
    for (a, b) in zip(raceCurve, raceCurve.dropFirst()) where minutes <= b.minutes {
      return a.intensity + (b.intensity - a.intensity) * (minutes - a.minutes) / (b.minutes - a.minutes)
    }
    return last.intensity
  }

  /// A race ridden solo at a steady `power`: its laps, or to a summit finish the laps before and the last to the top.
  static func raceSeconds(_ event: RideEvent, route: Route, physics: RidePhysics, power: Double) -> Double {
    let lap = physics.estimatedSeconds(for: route, power: power)
    guard event.isSummitFinish, let summit = route.summitM else { return lap * Double(event.laps) }
    return lap * Double(event.laps - 1) + physics.estimatedSeconds(for: route, power: power, to: summit)
  }

  /// The load an event puts on a rider of `ftp` and `kg`:
  /// - a race at the IF its duration gives (a summit finish too: a climb raced to the top is a time trial by its
  ///   duration, which Coggan puts in the same bands [E1]), ridden at that NP solo-equivalent speed (bunch draft and surges cancel,
  ///   convention: Zephyr), worked out twice so speed and intensity agree;
  /// - a group ride behind a leader at the band's middle W/kg: the leader's solo pace sets the time, and the rider's NP
  ///   is the leader's W/kg at their own weight (draft and surges cancel, convention: Zephyr);
  /// - a group workout at its own load, ridden in ERG.
  public static func estimate(_ event: RideEvent, ftp: Double, kg: Double) -> EventLoad? {
    guard let route = event.route, ftp > 0 else { return nil }
    switch event.kind {
    case .groupWorkout:
      guard let template = WorkoutLibrary.template(id: event.workoutID ?? "") else { return nil }
      return EventLoad(minutes: template.durationMinutes(for: .indoor), intensityFactor: template.intensityFactor(for: .indoor))
    case .groupRide:
      let leader = event.leaderWattsPerKg ?? 2
      let seconds = RidePhysics(riderKg: PacePartner.kg).estimatedSeconds(for: route, power: leader * PacePartner.kg) * Double(event.laps)
      return EventLoad(minutes: Int((seconds / 60).rounded()), intensityFactor: min(1.2, leader * kg / ftp))
    case .race:
      let physics = RidePhysics(riderKg: kg)
      var intensity = 1.0, seconds = 0.0
      for _ in 0..<3 {
        seconds = raceSeconds(event, route: route, physics: physics, power: intensity * ftp)
        intensity = raceIntensity(minutes: seconds / 60)
      }
      return EventLoad(minutes: Int((seconds / 60).rounded()), intensityFactor: intensity)
    }
  }
}
