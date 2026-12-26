import Foundation

/// When a rider gets out of the saddle: on climbs, in bouts that come more often and last longer the steeper the road,
/// as riders stand to stretch and to push over steep pitches; never on the flat or coasting.
nonisolated public struct SaddlePosture: Hashable, Sendable {
  /// 0 seated, 1 out of the saddle; it moves between them over `riseS`, never in a jump.
  public private(set) var standing = 0.0
  private var clock: Double

  /// Grades where standing starts, and where it reaches its longest, most frequent bouts.
  public static let firstGrade = 0.05
  public static let steepGrade = 0.12
  public static let riseS = 0.7

  /// `seed` offsets the rider's bouts, so a group doesn't stand up together.
  public init(seed: Double = 0) {
    clock = seed
  }

  /// How steep the road is for standing, 0 below `firstGrade` to 1 at `steepGrade`.
  public static func steepness(_ grade: Double) -> Double {
    min(max((grade - firstGrade) / (steepGrade - firstGrade), 0), 1)
  }

  /// Bouts of 6 to 20 s, one every 40 s on a gentle climb down to every 22 s on a steep one.
  public static func wantsToStand(grade: Double, cadence: Double, clock: Double) -> Bool {
    let steep = steepness(grade)
    guard steep > 0, cadence > 30 else { return false }
    let period = 40 - 18 * steep, bout = 6 + 14 * steep
    return clock.truncatingRemainder(dividingBy: period) < bout
  }

  public mutating func update(grade: Double, cadence: Double, dt: Double) {
    clock += dt
    let target = Self.wantsToStand(grade: grade, cadence: cadence, clock: clock) ? 1.0 : 0.0
    let step = dt / Self.riseS
    standing = target > standing ? min(target, standing + step) : max(target, standing - step)
  }
}
