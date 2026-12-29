import Foundation

/// The kind of quality session each slot of the rotation gets under the rider's nudges. A slot keeps its un-nudged kind
/// unless the nudge moves it, so more of a kind never plans fewer of it in a week and leaves the other kinds' slots be.
struct NudgedRotation {
  let base: [WorkoutCategory]
  /// The share of a kind's slots that move to the kinds the nudges grow.
  let release: [WorkoutCategory: Double]
  /// The kinds the nudges grow, each with its share of the moved slots, cumulative.
  let gains: [(category: WorkoutCategory, upTo: Double)]

  init(base: [WorkoutCategory], nudged: [WorkoutCategory]) {
    self.base = base
    func shares(_ rotation: [WorkoutCategory]) -> [WorkoutCategory: Double] {
      rotation.reduce(into: [:]) { $0[$1, default: 0] += 1 / Double(rotation.count) }
    }
    let before = shares(base), after = nudged.isEmpty ? before : shares(nudged)
    var release: [WorkoutCategory: Double] = [:]
    for (category, share) in before { release[category] = max(0, (share - after[category, default: 0]) / share) }
    self.release = release
    let grown = Self.order(base).compactMap { category -> (WorkoutCategory, Double)? in
      let gain = after[category, default: 0] - before[category, default: 0]
      return gain > 1e-9 ? (category, gain) : nil
    }
    let total = grown.reduce(0) { $0 + $1.1 }
    var running = 0.0
    gains = grown.map { category, gain in
      running += gain / total
      return (category, running)
    }
  }

  /// The kind of the rotation's `slot`. `turn` counts quality sessions in time order (two a week); which turns move
  /// follows a golden-ratio sequence over it, so moves spread evenly through the weeks and the moved share grows
  /// with the step.
  func category(at slot: Int, turn: Int) -> WorkoutCategory {
    let kind = base[abs(slot) % base.count]
    let share = release[kind, default: 0]
    let u = (Double(abs(turn)) * 0.618_033_988_749_895).truncatingRemainder(dividingBy: 1)
    guard share > 0, u < share, !gains.isEmpty else { return kind }
    let pick = u / share
    return gains.first { pick < $0.upTo }?.category ?? gains[gains.count - 1].category
  }

  private static func order(_ rotation: [WorkoutCategory]) -> [WorkoutCategory] {
    var seen = Set<WorkoutCategory>()
    return rotation.filter { seen.insert($0).inserted }
  }
}
