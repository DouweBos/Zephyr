import Foundation

/// One block of the workout builder, as Zwift's editor offers them. Blocks write themselves as notation, and notation
/// reads back into blocks, so a custom workout is stored exactly like a catalog one.
public struct WorkoutBlock: Hashable, Sendable, Identifiable {
  public enum Kind: String, CaseIterable, Sendable {
    case warmup, steady, intervals, freeRide, cooldown

    public var title: String {
      switch self {
      case .warmup: "Warm-up"
      case .steady: "Steady"
      case .intervals: "Intervals"
      case .freeRide: "Free ride"
      case .cooldown: "Cool-down"
      }
    }

    public var symbol: String {
      switch self {
      case .warmup: "arrow.up.right"
      case .steady: "minus"
      case .intervals: "repeat"
      case .freeRide: "bicycle"
      case .cooldown: "arrow.down.right"
      }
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

  public init(
    kind: Kind, durationSec: Int, power: Double, powerEnd: Double? = nil, cadence: Int? = nil, allOut: Bool = false,
    repeats: Int = 1, offDurationSec: Int = 0, offPower: Double = 0.5, offCadence: Int? = nil, cue: String = ""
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
  }

  /// A new block with sensible defaults, as the builder adds it.
  public static func new(_ kind: Kind) -> WorkoutBlock {
    switch kind {
    case .warmup: WorkoutBlock(kind: .warmup, durationSec: 600, power: 0.45, powerEnd: 0.70)
    case .steady: WorkoutBlock(kind: .steady, durationSec: 600, power: 0.65)
    case .intervals: WorkoutBlock(kind: .intervals, durationSec: 240, power: 1.05, repeats: 4, offDurationSec: 180, offPower: 0.50)
    case .freeRide: WorkoutBlock(kind: .freeRide, durationSec: 600, power: 0.60)
    case .cooldown: WorkoutBlock(kind: .cooldown, durationSec: 480, power: 0.65, powerEnd: 0.40)
    }
  }

  public var totalSec: Int { kind == .intervals ? repeats * (durationSec + offDurationSec) : durationSec }

  // MARK: - Notation

  public static func notation(for blocks: [WorkoutBlock]) -> String {
    blocks.map(\.notation).joined(separator: " ")
  }

  public var notation: String {
    let cueText = Self.cueNotation(cue)
    switch kind {
    case .warmup: return "wu\(Self.duration(durationSec))@\(Self.percent(power))-\(Self.percent(powerEnd))\(cueText)"
    case .cooldown: return "cd\(Self.duration(durationSec))@\(Self.percent(power))-\(Self.percent(powerEnd))\(cueText)"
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

  /// Reads notation back into blocks: an `Nx(on, off)` pair is one intervals block, anything else block by block.
  public static func blocks(from notation: String) throws -> [WorkoutBlock] {
    try WorkoutNotation.tokenize(notation).flatMap { token -> [WorkoutBlock] in
      let steps = try WorkoutNotation.parse(token)
      if let open = token.firstIndex(of: "("), token.hasSuffix(")"), let repeats = Int(token[..<open].dropLast()),
         WorkoutNotation.splitTopLevel(String(token[token.index(after: open)..<token.index(before: token.endIndex)])).count <= 2,
         let first = steps.first, !first.isRamp, !first.freeRide {
        let perRep = steps.count / repeats
        let off = perRep == 2 ? steps[1] : nil
        guard perRep == 1 || (perRep == 2 && off?.isRamp == false && off?.allOut == false && off?.freeRide == false) else {
          return steps.map(block(from:))
        }
        return [WorkoutBlock(kind: .intervals, durationSec: first.durationSec, power: first.target, cadence: first.cadence,
                             allOut: first.allOut, repeats: repeats, offDurationSec: off?.durationSec ?? 0,
                             offPower: off?.target ?? 0.5, offCadence: off?.cadence, cue: first.cues.first?.text ?? "")]
      }
      return steps.map(block(from:))
    }
  }

  public static func block(from step: WorkoutStep) -> WorkoutBlock {
    let cue = step.cues.first?.text ?? ""
    switch step.kind {
    case .warmup: return WorkoutBlock(kind: .warmup, durationSec: step.durationSec, power: step.powerLow, powerEnd: step.powerHigh, cue: cue)
    case .cooldown:
      return WorkoutBlock(kind: .cooldown, durationSec: step.durationSec, power: step.powerLow, powerEnd: step.powerHigh, cue: cue)
    default:
      return WorkoutBlock(kind: step.freeRide ? .freeRide : .steady, durationSec: step.durationSec, power: step.target,
                          cadence: step.cadence, allOut: step.allOut, cue: cue)
    }
  }
}
