import Foundation

/// A new interval for the rider to feel: harder or easier than the last.
nonisolated public enum IntervalCue: Equatable, Sendable {
  case harder, easier

  /// The cue from `previous` to `status`, riding a workout: none for the same interval, a pause or the first status.
  public init?(from previous: RideRemoteStatus?, to status: RideRemoteStatus) {
    guard status.phase == .riding, previous?.phase == .riding, let now = status.interval, let before = previous?.interval else {
      return nil
    }
    // By its place in the workout, so a minute more or a 5% nudge isn't a new interval; by name from a Mac that doesn't say.
    let changed = if let a = now.index, let b = before.index { a != b } else { now.label != before.label }
    guard changed else { return nil }
    self = (now.targetWatts ?? .max) > (before.targetWatts ?? .max) ? .harder : .easier
  }
}
