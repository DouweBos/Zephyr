import Foundation
import Testing
@testable import ZephyrKit

/// The builder's set blocks, general ramps in the notation, and short reps named by their work-to-rest pattern.
struct WorkoutSetsAndRampsTests {
  init() { TestCatalog.load() }

  private func template(_ notation: String) throws -> WorkoutTemplate {
    try #require(CustomWorkout(name: "Mine", notation: notation).template)
  }

  @Test func aRepeatOfThreeOrMoreStepsOpensAsOneSetBlock() throws {
    let notation = "wu10@45-70 3x(2@95{Under}, 1@105r95{Over}, 2@95, 1@105, 4@50) cd8@65-40"
    let blocks = try WorkoutBlock.blocks(from: notation)
    #expect(blocks.map(\.kind) == [.warmup, .set, .cooldown])
    let set = blocks[1]
    #expect(set.repeats == 3 && set.steps.map(\.durationSec) == [120, 60, 120, 60, 240])
    #expect(set.steps.map(\.power) == [0.95, 1.05, 0.95, 1.05, 0.50] && set.steps[1].cadence == 95)
    #expect(set.steps.map(\.cue) == ["Under", "Over", "", "", ""] && set.totalSec == 3 * 600 && set.peakPower == 1.05)
    #expect(WorkoutBlock.notation(for: blocks) == notation)
    // On/off pairs stay intervals; a nested repeat or a free recovery opens step by step.
    #expect(try WorkoutBlock.blocks(from: "4x(4@105, 3@50)").map(\.kind) == [.intervals])
    #expect(try WorkoutBlock.blocks(from: "2x(3x(1@120, 1@50), 5@55)").count == 14)
    #expect(try WorkoutBlock.blocks(from: "3x(2@95, 1@105, 3@~50)").count == 9)
    // The builder's new set is over-unders, and every catalog workout keeps its length through the builder.
    #expect(WorkoutBlock.new(.set).notation == "3x(2@95, 1@105, 2@95, 1@105, 4@50)")
    for entry in WorkoutLibrary.catalog.workouts {
      let rebuilt = try WorkoutNotation.parse(WorkoutBlock.notation(for: WorkoutBlock.blocks(from: entry.notation)))
      let original = try WorkoutNotation.parse(entry.notation)
      #expect(rebuilt.reduce(0) { $0 + $1.durationSec } == original.reduce(0) { $0 + $1.durationSec }, "\(entry.id)")
    }
  }

  @Test func shortRepsAreNamedByTheirWorkToRestPattern() throws {
    // 13 × 30/30 at 125% sits in the anaerobic band but is the studied VO2max format.
    let thirties = try template("wu10 13x(30s@125, 30s@50) cd8")
    #expect(thirties.category == .vo2max && thirties.kindTitle == "VO2max · 30/30")
    #expect(try template("wu10 2x(13x(30s@118, 15s@50), 3@50) cd8").kindTitle == "VO2max · 30/15")
    #expect(try template("wu10 10x(40s@130, 20s@50) cd8").kindTitle == "VO2max · 40/20")
    // Too few reps for VO2max keeps the % band; rests longer than the work are anaerobic repeats.
    #expect(try template("wu10 6x(30s@125, 30s@50) cd8").category == .anaerobic)
    let longRests = try template("wu10 12x(30s@130, 90s@50) cd8")
    #expect(longRests.category == .anaerobic && longRests.kindTitle == "Anaerobic")
    // All-out reps stay sprints, and long reps keep their name.
    #expect(try template("wu10 8x(20s@!170, 10s@50) cd8").category == .sprint)
    #expect(try template("wu10 5x(3@115, 3@50) cd8").kindTitle == "VO2max")
    #expect(ShortReps.find(in: try WorkoutNotation.parse("13x(30s@125, 30s@50)")).first?.workSec == 390)
  }

  @Test func aRampMidWorkoutIsAGeneralRampCountedForTheCategory() throws {
    let steps = try WorkoutNotation.parse("wu10 ramp20@90-110 cd5")
    #expect(steps[1].kind == .ramp && steps[1].isRamp && !steps[1].isWarmupOrCooldown)
    #expect(steps[1].powerLow == 0.90 && steps[1].powerHigh == 1.10 && steps[1].durationSec == 1200)
    #expect(throws: WorkoutNotation.ParseError.self) { try WorkoutNotation.parse("ramp20") }
    // Counted where it passes: 20 min through 90–110% is threshold work; as a warm-up it wouldn't count.
    #expect(try template("wu10 ramp20@90-110 cd5").category == .threshold)
    #expect(try template("wu20@90-110 cd5").category != .threshold)
    // It rides second by second, is scored for compliance and shows as a ramp.
    let player = WorkoutPlayer(template: try template("ramp10@50-100"), ftp: 200)
    #expect(player.intervals[0].label == "Ramp" && player.intervals[0].target(at: 300) == 150)
    // Written back as notation, to Zwift as a Ramp, and read back from Zwift and course files.
    let built = WorkoutBlock.block(from: steps[1])
    #expect(built.kind == .ramp && built.notation == "ramp20@90-110")
    let custom = try template("wu10@45-70 ramp10@80-110 5@50 cd8@65-40")
    let xml = ZwoWriter.xml(for: custom, ftp: 250)
    #expect(xml.contains("<Ramp Duration=\"600\" PowerLow=\"0.800\" PowerHigh=\"1.100\"/>"))
    let back = try WorkoutImporter.read(Data(xml.utf8), fileName: "Ramp.zwo", context: WorkoutImportContext(ftp: 250))
    #expect(back.notation == "wu10@45-70 ramp10@80-110 5@50 cd8@65-40")
    let mrc = """
      [COURSE HEADER]
      MINUTES PERCENT
      [END COURSE HEADER]
      [COURSE DATA]
      0 50
      10 75
      10 80
      20 120
      20 50
      25 50
      [END COURSE DATA]
      """
    let course = try WorkoutImporter.read(Data(mrc.utf8), fileName: "Ramp test.mrc", context: WorkoutImportContext(ftp: 250))
    #expect(course.notation == "wu10@50-75 ramp10@80-120 5@50")
    // A ramp that opens a workout climbing hard is work, not a warm-up.
    let opening = try WorkoutImporter.read(Data(mrc.replacingOccurrences(of: "10 75\n10 80\n", with: "").utf8),
                                           fileName: "Hard.mrc", context: WorkoutImportContext(ftp: 250))
    #expect(opening.notation.hasPrefix("ramp20@50-120"))
  }

  @Test func onlyStepsGivenAnOpenLengthMarkTheImportAdjusted() throws {
    let folder = WorkoutImportTests.folder
    let context = WorkoutImportContext(ftp: 250)
    func read(_ name: String) throws -> WorkoutImport {
      try WorkoutImporter.read(Data(contentsOf: folder.appendingPathComponent(name)), fileName: name, context: context)
    }
    // intervals.fit has a step until lap; nested.fit is all timed, as Zwift and course files always are.
    #expect(try read("intervals.fit").adjustedOpenSteps)
    #expect(try !read("nested.fit").adjustedOpenSteps)
    #expect(try !read("every-block.zwo").adjustedOpenSteps && !read("ramp-and-fours.erg").adjustedOpenSteps)
  }
}
