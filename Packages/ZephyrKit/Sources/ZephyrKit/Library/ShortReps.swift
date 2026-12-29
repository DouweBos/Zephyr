import Foundation

/// A set of short hard reps with rests no longer than the work (30/30, 40/20, 30/15): studied as VO2max sessions, and
/// named by their work-to-rest pattern rather than their % band.
public struct ShortReps: Hashable, Sendable {
  public var work: [WorkoutStep]
  public var restSec: Int

  public var workSec: Int { work.reduce(0) { $0 + $1.durationSec } }
  /// The work-to-rest pattern in seconds, as riders say it: "30/30".
  public var pattern: String { "\(work.first?.durationSec ?? 0)/\(restSec)" }

  /// Longest rep that counts as short.
  public static let maxWorkSec = 60
  /// Reps from VO2max up to, not including, sprint targets.
  public static let workBand = 1.06..<1.50
  /// Rests are easy and no longer than the work.
  public static let maxRestTarget = 0.76
  /// Fewest reps in a run.
  public static let minReps = 3

  /// Every run of short reps in riding order: work steps alternating with rests, the last rep's rest optional.
  public static func find(in steps: [WorkoutStep]) -> [ShortReps] {
    var runs: [ShortReps] = []
    var index = 0
    while index < steps.count {
      var work: [WorkoutStep] = []
      var rest = 0
      var cursor = index
      while cursor < steps.count, isWork(steps[cursor]) {
        let next = cursor + 1 < steps.count ? steps[cursor + 1] : nil
        work.append(steps[cursor])
        guard let next, isRest(next, after: steps[cursor]) else {
          cursor += 1
          break
        }
        rest = max(rest, next.durationSec)
        cursor += 2
      }
      if work.count >= minReps {
        runs.append(ShortReps(work: work, restSec: rest))
        index = cursor
      } else {
        index += 1
      }
    }
    return runs
  }

  /// The pattern of the set with the most work, when the workout is named VO2max for its short reps.
  public static func pattern(of steps: [WorkoutStep]) -> String? {
    let runs = find(in: steps)
    guard runs.reduce(0, { $0 + $1.workSec }) >= WorkoutCategory.classifyMinimumSec.first(where: { $0.0 == .vo2max })!.1,
          WorkoutCategory.classify(steps) == .vo2max else { return nil }
    return runs.max { $0.workSec < $1.workSec }?.pattern
  }

  private static func isWork(_ step: WorkoutStep) -> Bool {
    !step.isRamp && !step.allOut && !step.freeRide && step.durationSec <= maxWorkSec && workBand.contains(step.target)
  }

  private static func isRest(_ step: WorkoutStep, after work: WorkoutStep) -> Bool {
    !step.isRamp && !step.allOut && step.durationSec <= work.durationSec && step.target < maxRestTarget
  }
}

extension WorkoutTemplate {
  /// The kind as the builder and import show it: the category, with a short-rep set's work-to-rest pattern.
  public var kindTitle: String {
    ShortReps.pattern(of: steps).map { "\(category.title) · \($0)" } ?? category.title
  }
}
