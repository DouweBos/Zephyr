import Foundation

/// One block of the workout builder, as Zwift's editor offers them. Blocks write themselves as notation, and notation
/// reads back into blocks, so a custom workout is stored exactly like a catalog one.
public struct WorkoutBlock: Hashable, Sendable, Identifiable {
  public enum Kind: String, CaseIterable, Sendable {
    case warmup, steady, intervals, set, ramp, freeRide, cooldown

    public var title: String {
      switch self {
      case .warmup: "Warm-up"
      case .steady: "Steady"
      case .intervals: "Intervals"
      case .set: "Set"
      case .ramp: "Ramp"
      case .freeRide: "Free ride"
      case .cooldown: "Cool-down"
      }
    }

    public var symbol: String {
      switch self {
      case .warmup: "arrow.up.right"
      case .steady: "minus"
      case .intervals: "repeat"
      case .set: "square.stack.3d.up"
      case .ramp: "chart.line.uptrend.xyaxis"
      case .freeRide: "bicycle"
      case .cooldown: "arrow.down.right"
      }
    }
  }

  /// One step of a multi-step set, such as an over-under's under, over and recovery.
  public struct Step: Hashable, Sendable, Identifiable {
    public var id = UUID()
    public var durationSec: Int
    public var power: Double
    public var cadence: Int?
    public var allOut = false
    public var cue = ""

    public init(durationSec: Int, power: Double, cadence: Int? = nil, allOut: Bool = false, cue: String = "") {
      self.durationSec = durationSec
      self.power = power
      self.cadence = cadence
      self.allOut = allOut
      self.cue = cue
    }
  }

  public var id = UUID()
  public var kind: Kind
  /// The block's length; for intervals, one on-rep.
  public var durationSec: Int
  /// Share of FTP: the steady target, where a ramp starts, a free ride's expected effort, or an on-rep's target.
  public var power: Double
  /// Where a ramp ends.
  public var powerEnd: Double
  public var cadence: Int?
  /// Ridden all out with the trainer released (steady blocks and on-reps).
  public var allOut = false
  public var repeats = 1
  public var offDurationSec = 0
  public var offPower = 0.5
  public var offCadence: Int?
  /// Shown at the block's start (each on-rep's for intervals).
  public var cue = ""
  /// A set's steps, ridden in order `repeats` times.
  public var steps: [Step] = []

  public init(
    kind: Kind, durationSec: Int, power: Double, powerEnd: Double? = nil, cadence: Int? = nil, allOut: Bool = false,
    repeats: Int = 1, offDurationSec: Int = 0, offPower: Double = 0.5, offCadence: Int? = nil, cue: String = "",
    steps: [Step] = []
  ) {
    self.kind = kind
    self.durationSec = durationSec
    self.power = power
    self.powerEnd = powerEnd ?? power
    self.cadence = cadence
    self.allOut = allOut
    self.repeats = repeats
    self.offDurationSec = offDurationSec
    self.offPower = offPower
    self.offCadence = offCadence
    self.cue = cue
    self.steps = steps
  }

  /// A new block with sensible defaults, as the builder adds it.
  public static func new(_ kind: Kind) -> WorkoutBlock {
    switch kind {
    case .warmup: WorkoutBlock(kind: .warmup, durationSec: 600, power: 0.45, powerEnd: 0.70)
    case .steady: WorkoutBlock(kind: .steady, durationSec: 600, power: 0.65)
    case .intervals: WorkoutBlock(kind: .intervals, durationSec: 240, power: 1.05, repeats: 4, offDurationSec: 180, offPower: 0.50)
    case .freeRide: WorkoutBlock(kind: .freeRide, durationSec: 600, power: 0.60)
    case .cooldown: WorkoutBlock(kind: .cooldown, durationSec: 480, power: 0.65, powerEnd: 0.40)
    case .ramp: WorkoutBlock(kind: .ramp, durationSec: 300, power: 0.70, powerEnd: 1.00)
    // Over-unders, as the catalog rides them: two minutes under threshold, one over, twice, then recover.
    case .set:
      WorkoutBlock(kind: .set, durationSec: 0, power: 1.05, repeats: 3, steps: [
        Step(durationSec: 120, power: 0.95), Step(durationSec: 60, power: 1.05), Step(durationSec: 120, power: 0.95),
        Step(durationSec: 60, power: 1.05), Step(durationSec: 240, power: 0.50),
      ])
    }
  }

  public var totalSec: Int {
    switch kind {
    case .intervals: repeats * (durationSec + offDurationSec)
    case .set: repeats * steps.reduce(0) { $0 + $1.durationSec }
    default: durationSec
    }
  }

  /// The hardest target in the block, for its colour.
  public var peakPower: Double {
    kind == .set ? steps.map(\.power).max() ?? power : max(power, powerEnd)
  }

  // MARK: - Notation

  public static func notation(for blocks: [WorkoutBlock]) -> String {
    blocks.map(\.notation).joined(separator: " ")
  }

  public var notation: String {
    let cueText = Self.cueNotation(cue)
    switch kind {
    case .warmup: return "wu\(Self.duration(durationSec))@\(Self.percent(power))-\(Self.percent(powerEnd))\(cueText)"
    case .cooldown: return "cd\(Self.duration(durationSec))@\(Self.percent(power))-\(Self.percent(powerEnd))\(cueText)"
    case .ramp: return "ramp\(Self.duration(durationSec))@\(Self.percent(power))-\(Self.percent(powerEnd))\(cueText)"
    case .set:
      let parts = steps.map { Self.step($0.durationSec, $0.power, $0.cadence, allOut: $0.allOut) + Self.cueNotation($0.cue) }
      return repeats > 1 ? "\(repeats)x(\(parts.joined(separator: ", ")))" : parts.joined(separator: " ")
    case .freeRide: return "\(Self.duration(durationSec))@~\(Self.percent(power))\(Self.cadence(cadence))\(cueText)"
    case .steady: return Self.step(durationSec, power, cadence, allOut: allOut) + cueText
    case .intervals:
      let on = Self.step(durationSec, power, cadence, allOut: allOut) + cueText
      let off = offDurationSec > 0 ? Self.step(offDurationSec, offPower, offCadence, allOut: false) : nil
      let pair = [on, off].compactMap(\.self)
      return repeats > 1 ? "\(repeats)x(\(pair.joined(separator: ", ")))" : pair.joined(separator: " ")
    }
  }

  private static func step(_ seconds: Int, _ power: Double, _ cadence: Int?, allOut: Bool) -> String {
    "\(duration(seconds))@\(allOut ? "!" : "")\(percent(power))\(self.cadence(cadence))"
  }

  private static func duration(_ seconds: Int) -> String {
    seconds % 60 == 0 ? "\(seconds / 60)" : "\(seconds)s"
  }

  private static func percent(_ fraction: Double) -> String { "\(Int((fraction * 100).rounded()))" }
  private static func cadence(_ rpm: Int?) -> String { rpm.map { "r\($0)" } ?? "" }

  /// Braces end a cue in the notation, so they're dropped from the text.
  private static func cueNotation(_ text: String) -> String {
    let clean = text.filter { $0 != "{" && $0 != "}" }.trimmingCharacters(in: .whitespacesAndNewlines)
    return clean.isEmpty ? "" : "{\(clean)}"
  }

  /// Reads notation back into blocks: an `Nx(on, off)` pair is one intervals block, a repeat of three or more steps one
  /// set block, anything else block by block.
  public static func blocks(from notation: String) throws -> [WorkoutBlock] {
    try WorkoutNotation.tokenize(notation).flatMap { token -> [WorkoutBlock] in
      let steps = try WorkoutNotation.parse(token)
      guard let open = token.firstIndex(of: "("), token.hasSuffix(")"), let repeats = Int(token[..<open].dropLast()) else {
        return steps.map(block(from:))
      }
      let parts = WorkoutNotation.splitTopLevel(String(token[token.index(after: open)..<token.index(before: token.endIndex)]))
      let perRep = steps.count / repeats
      // A nested repeat, a ramp or a free ride inside doesn't fit a set; it opens step by step.
      guard perRep == parts.count, steps.allSatisfy({ !$0.isRamp && !$0.freeRide }) else { return steps.map(block(from:)) }
      let rep = Array(steps.prefix(perRep))
      if perRep >= 3 {
        return [WorkoutBlock(kind: .set, durationSec: 0, power: rep.map(\.target).max() ?? 1, repeats: repeats, steps: rep.map {
          Step(durationSec: $0.durationSec, power: $0.target, cadence: $0.cadence, allOut: $0.allOut, cue: $0.cues.first?.text ?? "")
        })]
      }
      let first = rep[0]
      let off = perRep == 2 ? rep[1] : nil
      guard off?.allOut != true else { return steps.map(block(from:)) }
      return [WorkoutBlock(kind: .intervals, durationSec: first.durationSec, power: first.target, cadence: first.cadence,
                           allOut: first.allOut, repeats: repeats, offDurationSec: off?.durationSec ?? 0,
                           offPower: off?.target ?? 0.5, offCadence: off?.cadence, cue: first.cues.first?.text ?? "")]
    }
  }

  public static func block(from step: WorkoutStep) -> WorkoutBlock {
    let cue = step.cues.first?.text ?? ""
    switch step.kind {
    case .warmup: return WorkoutBlock(kind: .warmup, durationSec: step.durationSec, power: step.powerLow, powerEnd: step.powerHigh, cue: cue)
    case .cooldown:
      return WorkoutBlock(kind: .cooldown, durationSec: step.durationSec, power: step.powerLow, powerEnd: step.powerHigh, cue: cue)
    case .ramp: return WorkoutBlock(kind: .ramp, durationSec: step.durationSec, power: step.powerLow, powerEnd: step.powerHigh, cue: cue)
    default:
      return WorkoutBlock(kind: step.freeRide ? .freeRide : .steady, durationSec: step.durationSec, power: step.target,
                          cadence: step.cadence, allOut: step.allOut, cue: cue)
    }
  }
}
