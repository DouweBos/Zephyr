import Foundation
import Testing
@testable import ZephyrKit

/// Goldens for the workout library: notation, every template at every length and variant, blocks and breakdowns.
struct LibraryGoldenTests {
  init() { TestCatalog.load() }

  struct VariantFacts: Encodable {
    let steps: [WorkoutStep]?
    let durationSec: Int
    let durationMinutes: Int
    let intensityFactor: Double
    let tss: Double

    init(_ template: WorkoutTemplate, _ variant: RideVariant, steps withSteps: Bool) {
      steps = withSteps ? template.steps(for: variant) : nil
      durationSec = template.durationSec(for: variant)
      durationMinutes = template.durationMinutes(for: variant)
      intensityFactor = template.intensityFactor(for: variant)
      tss = template.tss(for: variant)
    }
  }

  struct TemplateFacts: Encodable {
    let id: String
    let family: String
    /// Written for catalog workouts; a derived length's steps are its catalog workout's core, checked by its numbers.
    let template: WorkoutTemplate?
    let indoor: VariantFacts
    let outdoor: VariantFacts
    let peakTarget: Double
    let kindTitle: String
    let offersMaxSustainableEffort: Bool
    let atMaxSustainableEffort: [WorkoutStep]?
  }

  /// Every template the library holds, in library order, with its lengths and families.
  @Test func libraryTemplates() throws {
    let written = Set(WorkoutLibrary.catalog.workouts.map(\.id))
    let templates = WorkoutLibrary.all.map { template in
      let full = written.contains(template.id)
      return TemplateFacts(
        id: template.id, family: template.family, template: full ? template : nil,
        indoor: VariantFacts(template, .indoor, steps: full), outdoor: VariantFacts(template, .outdoor, steps: full),
        peakTarget: template.peakTarget, kindTitle: template.kindTitle,
        offersMaxSustainableEffort: template.offersMaxSustainableEffort,
        atMaxSustainableEffort: template.offersMaxSustainableEffort ? template.atMaxSustainableEffort().steps : nil)
    }
    let families = Dictionary(grouping: WorkoutLibrary.all, by: \.family).keys.sorted()
    let index = goldenObject([
      "all": WorkoutLibrary.all.map(\.id),
      "families": WorkoutLibrary.families.map(\.id),
      "lengths": Dictionary(uniqueKeysWithValues: families.map { ($0, WorkoutLibrary.lengths(of: $0).map(\.id)) }),
      "byCategory": Dictionary(uniqueKeysWithValues: WorkoutCategory.allCases.map {
        ($0.rawValue, WorkoutLibrary.templates(in: $0).map(\.id))
      }),
    ])
    try Golden.check("library/templates", [
      Golden.Case("index", input: goldenObject(["catalog": WorkoutLibrary.version]), output: index),
    ] + templates.map { Golden.Case($0.id, input: goldenObject(["id": $0.id]), output: $0) })
  }

  /// Hand-written edge cases and seeded garbage, parsed to steps or the error they raise.
  @Test func notation() throws {
    var texts = [
      "wu10 3x(12@88-93, 5@55) 30s@150r100 cd8", "wu10 20@!100 12s@!190r100 cd5", "wu10@40-75 ramp5@70-100 10@~60 cd8@60-40",
      "10@60{Settle in}", "10@60{30s:Spin up}{90s:Hold it}", "2x(3x(1@120, 1@50), 5@55)", "1.5@95", "45s@110-115r95",
      "3x(12@88", "hello", "", "  ", "0@50", "5@", "@50", "5@50-60-70", "x(5@50)", "0x(5@50)", "-2x(5@50)", "+2x(5@50)",
      "5@50r", "5@50rabc", "ramp5@70", "ramp0@50-60", "wu", "wu@40-75", "wu10@40", "cd5@abc-def", "10@60}", "10@{60}",
      "10@60{a(b)c}", "3x(5@50,)", "3x( 5@50 , 2@100 )", "5s@50", "s@50", "5ss@50", "1e1@50", ".5@50", "5.@50", "5@+50",
      "5@-50", "5@50-abc", "2x(5@50) 3x(1@130, 1@50)", "10@60{}", "10@60{:x}", "10@60{s:x}", "10@60{-5s:x}", "1@200 1@50",
      "35@85", "25@85 5@50", "10@~120 10@50", "wu10 4x(30s@!170, 4@50) cd5", "4x(15s@180, 45s@50)",
    ]
    var rng = Golden.Seeded(state: 0x6E07_A7E0)
    let alphabet = Array("0123456789@x()-,!~r{}s: .wucdamp")
    while texts.count < 200 {
      let text = String((0..<rng.int(1...16)).map { _ in rng.pick(alphabet) })
      // Long digit runs would overflow Int(minutes * 60), which traps; huge repeats would bloat the file.
      if text.contains(#/\d{4,}/#) || ((try? WorkoutNotation.parse(text))?.count ?? 0) > 200 { continue }
      texts.append(text)
    }
    // Seeded valid workouts, so nesting, cues and cadence combine in ways nobody wrote by hand.
    for _ in 0..<80 { texts.append(Self.randomNotation(&rng)) }
    try Golden.check("library/notation", texts.enumerated().map { index, text in
      let output: AnyEncodable
      do {
        output = AnyEncodable(goldenObject(["steps": try WorkoutNotation.parse(text)]))
      } catch let error as WorkoutNotation.ParseError {
        output = AnyEncodable(goldenObject(["error": error == .unbalanced ? "unbalanced" : "badToken"]))
      }
      return Golden.Case("\(index)", input: goldenObject(["notation": text]), output: output)
    })
  }

  static func randomNotation(_ rng: inout Golden.Seeded) -> String {
    func step() -> String {
      let minutes = rng.chance(0.3) ? "\(rng.int(5...90))s" : "\(rng.int(1...30))"
      let power = rng.chance(0.3) ? "\(rng.int(40...130))-\(rng.int(40...130))" : "\(rng.int(40...220))"
      let mode = rng.pick(["", "", "", "!", "~"])
      let cadence = rng.chance(0.2) ? "r\(rng.int(50...120))" : ""
      let cue = rng.chance(0.15) ? (rng.chance(0.5) ? "{Go}" : "{\(rng.int(0...60))s:Now}") : ""
      return "\(minutes)@\(mode)\(power)\(cadence)\(cue)"
    }
    var parts: [String] = []
    if rng.chance(0.7) { parts.append(rng.chance(0.5) ? "wu\(rng.int(5...15))" : "wu\(rng.int(5...15))@\(rng.int(30...50))-\(rng.int(60...80))") }
    for _ in 0..<rng.int(1...4) {
      switch rng.int(0...3) {
      case 0: parts.append(step())
      case 1: parts.append("\(rng.int(2...6))x(\((0..<rng.int(1...3)).map { _ in step() }.joined(separator: ", ")))")
      case 2: parts.append("ramp\(rng.int(2...10))@\(rng.int(50...80))-\(rng.int(85...120))")
      default: parts.append("\(rng.int(2...3))x(\(rng.int(2...4))x(\(step()), \(step())), \(step()))")
      }
    }
    if rng.chance(0.7) { parts.append("cd\(rng.int(5...10))") }
    return parts.joined(separator: " ")
  }

  struct BlockFacts: Encodable {
    let kind: String
    let durationSec: Int
    let power: Double
    let powerEnd: Double
    let cadence: Int?
    let allOut: Bool
    let repeats: Int
    let offDurationSec: Int
    let offPower: Double
    let offCadence: Int?
    let cue: String
    let steps: [StepFacts]
    let totalSec: Int
    let peakPower: Double
    let notation: String

    struct StepFacts: Encodable {
      let durationSec: Int
      let power: Double
      let cadence: Int?
      let allOut: Bool
      let cue: String
    }

    init(_ block: WorkoutBlock) {
      kind = block.kind.rawValue
      durationSec = block.durationSec
      power = block.power
      powerEnd = block.powerEnd
      cadence = block.cadence
      allOut = block.allOut
      repeats = block.repeats
      offDurationSec = block.offDurationSec
      offPower = block.offPower
      offCadence = block.offCadence
      cue = block.cue
      steps = block.steps.map { StepFacts(durationSec: $0.durationSec, power: $0.power, cadence: $0.cadence, allOut: $0.allOut, cue: $0.cue) }
      totalSec = block.totalSec
      peakPower = block.peakPower
      notation = block.notation
    }
  }

  /// Notation read into builder blocks and written back, for every catalog workout and the seeded ones.
  @Test func blocksRoundTrip() throws {
    var rng = Golden.Seeded(state: 0xB10C)
    let texts = WorkoutLibrary.catalog.workouts.map(\.notation) + (0..<60).map { _ in Self.randomNotation(&rng) }
      + ["10@60{a{b}c}", "3x(2@95, 1@105, 2@95, 1@105, 4@50)", "4x(1@!150, 2@!50)", "2x(ramp3@50-90, 2@50)", "5@~70r85{Free}"]
    try Golden.check("library/blocks", texts.enumerated().map { index, text in
      let output: AnyEncodable
      if let blocks = try? WorkoutBlock.blocks(from: text) {
        let notation = WorkoutBlock.notation(for: blocks)
        output = AnyEncodable(goldenObject([
          "blocks": blocks.map(BlockFacts.init), "notation": notation,
          "reparsed": (try? WorkoutNotation.parse(notation)) ?? [],
        ]))
      } else {
        output = AnyEncodable(goldenObject(["error": true]))
      }
      return Golden.Case("\(index)", input: goldenObject(["notation": text]), output: output)
    } + WorkoutBlock.Kind.allCases.map { kind in
      Golden.Case("new-\(kind.rawValue)", input: goldenObject(["kind": kind.rawValue]), output: BlockFacts(WorkoutBlock.new(kind)))
    })
  }

  struct BreakdownStep: Encodable {
    let kind: StepKind
    let durationSec: Int
    let zone: Int
    let rpe: [Int]
    let heartRate: [Double]?
    let watts: [Int]?
    let beats: [Int]?
  }

  /// Every family's breakdown, with watts and beats for a rider.
  @Test func breakdowns() throws {
    try Golden.check("library/breakdowns", WorkoutLibrary.families.map { template in
      let breakdown = WorkoutBreakdown(template: template, variant: .indoor)
      let blocks = breakdown.blocks.map { block in
        goldenObject([
          "repeats": block.repeats, "durationSec": block.durationSec,
          "steps": block.steps.map { step in
            BreakdownStep(kind: step.kind, durationSec: step.durationSec, zone: step.zone.index,
                          rpe: [step.rpe.lowerBound, step.rpe.upperBound],
                          heartRate: step.heartRate.map { [$0.lowerBound, $0.upperBound] },
                          watts: step.watts(ftp: 263).map { [$0.lowerBound, $0.upperBound] },
                          beats: step.beats(threshold: 171).map { [$0.lowerBound, $0.upperBound] })
          },
        ])
      }
      return Golden.Case(template.id, input: goldenObject(["id": template.id, "variant": "indoor", "ftp": 263, "threshold": 171]),
                         output: blocks)
    })
  }

  /// Strength sessions' length and load, and logged sessions' load with and without ratings.
  @Test func strength() throws {
    var rng = Golden.Seeded(state: 0x57E6)
    var cases = StrengthLibrary.sessions.map { session in
      Golden.Case("session-\(session.id)", input: goldenObject(["id": session.id]), output: goldenObject([
        "durationMinutes": session.durationMinutes, "estimatedTSS": session.estimatedTSS, "averageRPE": session.averageRPE,
      ]))
    }
    let day = Calendar.golden.date(from: DateComponents(year: 2026, month: 5, day: 4, hour: 7))!
    for index in 0..<40 {
      let template = rng.pick(StrengthLibrary.sessions)
      let calibration = rng.chance(0.3)
        ? RPECalibration(scale: 0.5 + rng.unit(), exponent: 1 + 2 * rng.unit(), rides: 20) : RPECalibration.conventional
      var log = StrengthLog(
        id: "log-\(index)", templateID: template.id, performedAt: day, durationMinutes: rng.int(15...80),
        exercises: template.exercises.map { item in
          ExerciseLog(exerciseID: item.exerciseID, sets: (0..<rng.int(0...item.sets + 1)).map { set in
            SetLog(id: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", index * 100 + set))!,
                   reps: item.reps, weightKg: Double(rng.int(0...80)), rpe: rng.chance(0.5) ? Double(rng.int(4...10)) : nil,
                   completed: rng.chance(0.85))
          })
        }, updatedAt: day)
      if rng.chance(0.3) { log.sessionRPE = Double(rng.int(3...10)) }
      let known = rng.chance(0.85)
      cases.append(Golden.Case("log-\(index)", input: goldenObject([
        "log": log, "templateID": known ? template.id : nil, "calibration": calibration,
      ]), output: goldenObject([
        "tss": StrengthLoad.estimate(log: log, template: known ? template : nil, calibration: calibration),
      ])))
    }
    for (tss, phase) in [(10.0, StrengthPhase.foundation), (35, .maintenance), (60, .foundation), (0, .mobility), (200, .maintenance)] {
      cases.append(Golden.Case("closest-\(Int(tss))-\(phase.rawValue)", input: goldenObject(["tss": tss, "phase": phase]),
                               output: goldenObject(["id": StrengthLibrary.closest(toTSS: tss, preferring: phase)?.id])))
    }
    try Golden.check("library/strength", cases)
  }
}
