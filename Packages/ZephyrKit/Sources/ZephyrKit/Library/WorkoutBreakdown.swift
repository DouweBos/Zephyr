import Foundation

/// A workout as the rider reads it before riding: blocks of steps, repeats folded into "4 ×", each step with its zone,
/// how hard it should feel and, when the rider's numbers are known, its watts and heart rate. The backend folds the
/// blocks and zones the steps; this only lays them out.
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
  /// The work the session is about, at most four, as the backend picked it.
  public let efforts: [Block]

  public init(template: WorkoutTemplate, variant: RideVariant = .indoor) {
    let expansion = template.expansion(for: variant)
    let steps = expansion.steps.map(Self.describe)
    var blocks: [Block] = []
    var index = 0
    for pair in expansion.blocks where pair.count == 2 {
      let (repeats, count) = (pair[0], pair[1])
      guard index + count <= steps.count else { break }
      blocks.append(Block(repeats: repeats, steps: Array(steps[index..<index + count])))
      index += repeats * count
    }
    self.blocks = blocks
    efforts = expansion.efforts.compactMap { pair in
      guard pair.count == 2, steps.indices.contains(pair[1]) else { return nil }
      return Block(repeats: pair[0], steps: [steps[pair[1]]])
    }
  }

  static func describe(_ step: WorkoutStep) -> Step {
    let zone = WorkoutLibrary.zone(step.zone ?? 1)
    return Step(kind: step.kind, durationSec: step.durationSec, powerLow: step.powerLow, powerHigh: step.powerHigh,
                cadence: step.cadence, allOut: step.allOut, freeRide: step.freeRide, cues: step.cues,
                zone: Zone(index: zone.index, name: zone.name, lower: zone.lower, upper: zone.upper),
                rpe: zone.rpe[0]...zone.rpe[1], heartRate: zone.heartRate.map { $0[0]...$0[1] })
  }
}
