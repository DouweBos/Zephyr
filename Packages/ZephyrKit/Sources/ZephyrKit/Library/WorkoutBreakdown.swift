import Foundation

/// A workout as the rider reads it before riding: blocks of steps, repeats folded into "4 ×", each step with its zone,
/// how hard it should feel and, when the rider's numbers are known, its watts and heart rate.
public struct WorkoutBreakdown: Hashable, Sendable {
  public struct Step: Hashable, Sendable {
    public let kind: StepKind
    public let durationSec: Int
    public let powerLow: Double
    public let powerHigh: Double
    public let cadence: Int?
    public let allOut: Bool
    public let freeRide: Bool
    public let cues: [WorkoutCue]
    public let zone: Zone
    /// Borg CR10.
    public let rpe: ClosedRange<Int>
    /// Fraction of threshold heart rate; nil where heart rate lags too much to steer by (short, very hard efforts).
    public let heartRate: ClosedRange<Double>?

    public func watts(ftp: Double) -> ClosedRange<Int>? {
      guard !allOut, !freeRide else { return nil }
      let low = Int((min(powerLow, powerHigh) * ftp).rounded())
      let high = Int((max(powerLow, powerHigh) * ftp).rounded())
      return low...high
    }

    public func beats(threshold: Double) -> ClosedRange<Int>? {
      heartRate.map { Int(($0.lowerBound * threshold).rounded())...Int(($0.upperBound * threshold).rounded()) }
    }
  }

  public struct Block: Hashable, Sendable {
    public let repeats: Int
    public let steps: [Step]
    public var durationSec: Int { repeats * steps.reduce(0) { $0 + $1.durationSec } }
  }

  public let blocks: [Block]

  public init(steps: [WorkoutStep]) {
    blocks = Self.fold(steps.map(Self.describe))
  }

  public init(template: WorkoutTemplate, variant: RideVariant = .indoor) {
    self.init(steps: template.steps(for: variant))
  }

  /// RPE per Coggan power zone, Z1 to Z7 (convention: Coggan's zone descriptions mapped onto Borg CR10).
  public static let rpeByZone: [ClosedRange<Int>] = [1...2, 3...4, 5...6, 7...7, 8...9, 9...10, 10...10]

  /// Heart rate per power zone as Friel's threshold-HR bands; none above VO2max, where efforts end before HR settles.
  public static let heartRateByZone: [ClosedRange<Double>?] = [
    0.65...0.81, 0.81...0.89, 0.90...0.93, 0.94...0.99, 1.00...1.06, nil, nil,
  ]

  static func describe(_ step: WorkoutStep) -> Step {
    // Ramps read by where they end up; all-out steps are maximal whatever their written target.
    let fraction = step.allOut ? 2.0 : step.isRamp ? max(step.powerLow, step.powerHigh) : step.target
    let zone = PowerZones.zone(forFraction: fraction)
    return Step(kind: step.kind, durationSec: step.durationSec, powerLow: step.powerLow, powerHigh: step.powerHigh,
                cadence: step.cadence, allOut: step.allOut, freeRide: step.freeRide, cues: step.cues, zone: zone, rpe: rpeByZone[zone.index - 1],
                heartRate: heartRateByZone[zone.index - 1])
  }

  /// Folds back-to-back repeats of a 1–3 step pattern into one block, so "on, off, on, off, on, off" reads "3 ×".
  static func fold(_ steps: [Step]) -> [Block] {
    var blocks: [Block] = []
    var i = 0
    while i < steps.count {
      var best = (length: 1, repeats: 1)
      for length in 1...3 where i + length * 2 <= steps.count {
        let pattern = Array(steps[i..<i + length])
        var repeats = 1
        while i + (repeats + 1) * length <= steps.count,
              Array(steps[i + repeats * length..<i + (repeats + 1) * length]) == pattern {
          repeats += 1
        }
        if repeats > 1, repeats * length > best.length * best.repeats { best = (length, repeats) }
      }
      blocks.append(Block(repeats: best.repeats, steps: Array(steps[i..<i + best.length])))
      i += best.length * best.repeats
    }
    return blocks
  }
}
