import Foundation

/// Eases the trainer from one mode to the other when the rider switches between riding the road (SIM) and a workout's
/// target (ERG), so neither lands on the legs at once: an ERG target climbs from the power being ridden, a road's grade
/// from flat.
public struct TrainerHandover: Hashable, Sendable {
  /// Seconds the handover takes onto the road or into a target near the power being ridden.
  public static let seconds = 5
  /// A big jump into a target takes a second longer per this many watts, up to `longestSeconds`.
  public static let wattsPerExtraSecond = 50.0
  public static let longestSeconds = 10

  /// The rider's power when the switch was made.
  public let fromWatts: Double
  public private(set) var elapsed = 0
  /// Fixed by the first ERG target shaped: a recovery spin into a VO2max target eases in over longer.
  public private(set) var length = TrainerHandover.seconds

  public init(fromWatts: Double) {
    self.fromWatts = max(0, fromWatts)
  }

  /// The handover's length into `target` watts from `fromWatts`.
  public static func seconds(from fromWatts: Double, to target: Double) -> Int {
    min(longestSeconds, seconds + Int(abs(target - fromWatts) / wattsPerExtraSecond))
  }

  public var isDone: Bool { elapsed >= length }
  /// 0 at the switch, 1 once the handover is over.
  public var progress: Double { min(1, Double(elapsed) / Double(length)) }

  /// One second further on.
  public mutating func step() {
    elapsed = min(length, elapsed + 1)
  }

  /// `control` as far as the handover has got: an ERG target part-way from the rider's power, a grade part-way from
  /// flat. Crr, draft and a released trainer go straight through: they never spike.
  public mutating func shape(_ control: TrainerDirector.Control) -> TrainerDirector.Control {
    if case .erg(let watts) = control, elapsed == 0 { length = Self.seconds(from: fromWatts, to: Double(watts)) }
    let share = progress
    switch control {
    case .erg(let watts):
      return .erg(Int((fromWatts + (Double(watts) - fromWatts) * share).rounded()))
    case .road(let grade, let crr, let draft):
      return .road(grade: (grade * share * 1000).rounded() / 1000, crr: crr, draft: draft)
    case .released:
      return .released
    }
  }
}
