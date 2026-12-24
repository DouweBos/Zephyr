import Foundation

/// Every hard workout comes in several lengths: the same core set with endurance around it, or a shorter warm-up.
extension WorkoutTemplate {
  /// Lengths the library offers besides a workout's own, in minutes.
  public static let lengths = [30, 45, 60, 75, 90, 120, 150, 180, 240]

  /// The core set padded with endurance (a quarter before it, the rest after) or with a trimmed warm-up and cool-down.
  public func resized(to minutes: Int) -> WorkoutTemplate? {
    guard test == nil, !isLongRide, let first = steps.first, first.kind == .warmup,
          let last = steps.last, last.kind == .cooldown else { return nil }
    let core = steps.dropFirst().dropLast()
    let coreSec = core.reduce(0) { $0 + $1.durationSec }
    let short = minutes <= 45
    let warm = short ? min(first.durationSec, 600) : first.durationSec
    let cool = short ? min(last.durationSec, 300) : last.durationSec
    let filler = minutes * 60 - coreSec - warm - cool
    guard filler >= 0 else { return nil }
    let before = filler >= 20 * 60 ? min(20 * 60, filler / 4 / 60 * 60) : 0
    let after = filler - before
    var resized = [WorkoutStep(kind: .warmup, durationSec: warm, powerLow: first.powerLow, powerHigh: first.powerHigh)]
    if before > 0 { resized.append(WorkoutStep(kind: .steady, durationSec: before, powerLow: 0.65)) }
    resized += core
    if after > 0 { resized.append(WorkoutStep(kind: .steady, durationSec: after, powerLow: 0.65)) }
    resized.append(WorkoutStep(kind: .cooldown, durationSec: cool, powerLow: last.powerLow, powerHigh: last.powerHigh))
    return WorkoutTemplate(id: "\(family)-\(minutes)m", name: name, category: category, summary: summary, steps: resized,
                           family: family)
  }

  /// Every other length of this workout that fits its core set.
  func otherLengths() -> [WorkoutTemplate] {
    let own = durationMinutes()
    // A shortened warm-up can make a dense session too intense to ride; those keep their written lengths.
    return Self.lengths.filter { abs($0 - own) >= 10 }.compactMap { resized(to: $0) }.filter { $0.intensityFactor() < 1.1 }
  }
}
