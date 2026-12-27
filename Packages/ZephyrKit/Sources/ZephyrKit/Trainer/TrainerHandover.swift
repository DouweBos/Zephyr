import Foundation

/// Eases the trainer from one mode to the other when the rider switches between riding the road (SIM) and a workout's
/// target (ERG), so neither lands on the legs at once: an ERG target climbs from the power being ridden, a road's grade
/// from flat.
public struct TrainerHandover: Hashable, Sendable {
  /// Seconds the handover takes.
  public static let seconds = 5

  /// The rider's power when the switch was made.
  public let fromWatts: Double
  public private(set) var elapsed = 0

  public init(fromWatts: Double) {
    self.fromWatts = max(0, fromWatts)
  }

  public var isDone: Bool { elapsed >= Self.seconds }
  /// 0 at the switch, 1 once the handover is over.
  public var progress: Double { min(1, Double(elapsed) / Double(Self.seconds)) }

  /// One second further on.
  public mutating func step() {
    elapsed = min(Self.seconds, elapsed + 1)
  }

  /// `control` as far as the handover has got: an ERG target part-way from the rider's power, a grade part-way from
  /// flat. Crr, draft and a released trainer go straight through: they never spike.
  public func shape(_ control: TrainerDirector.Control) -> TrainerDirector.Control {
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
