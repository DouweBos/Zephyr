import Foundation

/// When a rider gets out of the saddle: on climbs, in bouts that come more often and last longer the steeper the road,
/// as riders stand to stretch and to push over steep pitches; and to sprint, when power jumps well above what they've
/// been riding into sprint power. Never on the flat at a steady effort, or coasting.
nonisolated public struct SaddlePosture: Hashable, Sendable {
  /// 0 seated, 1 out of the saddle; it moves between them over `riseS` (`sprintRiseS` into a sprint), never in a jump.
  public private(set) var standing = 0.0
  /// How much of the standing is a sprint (0 climbing out of the saddle, 1 sprinting), eased like `standing`.
  public private(set) var sprint = 0.0
  private var clock: Double
  /// Power over the last half minute or so, the effort a surge is measured against.
  private var recentPower: Double?
  private var sprinting = false

  /// Grades where standing starts, and where it reaches its longest, most frequent bouts.
  public static let firstGrade = 0.05
  public static let steepGrade = 0.12
  public static let riseS = 0.7
  /// Riders jump out of the saddle to sprint.
  public static let sprintRiseS = 0.35
  /// A sprint starts at this much over the recent effort and at least `sprintFTP` of FTP (zone 7, neuromuscular),
  /// and lasts until power drops below `holdRatio` of the recent effort or `holdFTP` of FTP.
  public static let surgeRatio = 1.5
  public static let sprintFTP = 1.5
  public static let holdRatio = 1.2
  public static let holdFTP = 1.2
  public static let recentS = 30.0
  public static let sprintCadence = 50.0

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

  /// Whether a rider at `power` sprints, given the effort they've been riding and whether they already are.
  public static func sprints(power: Double, recent: Double, ftp: Double, cadence: Double, already: Bool) -> Bool {
    guard cadence > sprintCadence, ftp > 0 else { return false }
    if already { return power >= holdRatio * recent && power >= holdFTP * ftp }
    return power >= surgeRatio * recent && power >= sprintFTP * ftp
  }

  /// `power` and `ftp` in watts; without them the rider only stands on climbs.
  public mutating func update(grade: Double, cadence: Double, power: Double? = nil, ftp: Double? = nil, dt: Double) {
    clock += dt
    if let power, let ftp {
      let recent = recentPower ?? power
      sprinting = Self.sprints(power: power, recent: recent, ftp: ftp, cadence: cadence, already: sprinting)
      recentPower = recent + (power - recent) * (1 - exp(-dt / Self.recentS))
    } else {
      sprinting = false
    }
    let climbing = Self.wantsToStand(grade: grade, cadence: cadence, clock: clock)
    let target = sprinting || climbing ? 1.0 : 0.0
    let step = dt / (sprinting ? Self.sprintRiseS : Self.riseS)
    standing = target > standing ? min(target, standing + step) : max(target, standing - step)
    let sprintTarget = sprinting ? 1.0 : 0.0
    sprint = sprintTarget > sprint ? min(sprintTarget, sprint + step) : max(sprintTarget, sprint - dt / Self.riseS)
  }
}
