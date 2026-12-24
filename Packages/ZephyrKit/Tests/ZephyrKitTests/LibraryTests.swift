import Foundation
import Testing
@testable import ZephyrKit

struct LibraryTests {
  init() { TestCatalog.load() }

  @Test func notationParsesRepeatsRampsAndCadence() throws {
    let steps = try WorkoutNotation.parse("wu10 3x(12@88-93, 5@55) 30s@150r100 cd8")
    #expect(steps.count == 1 + 6 + 1 + 1)
    #expect(steps[0].kind == .warmup && steps[0].durationSec == 600)
    #expect(steps[1].kind == .interval && steps[1].powerLow == 0.88 && steps[1].powerHigh == 0.93)
    #expect(steps[2].kind == .recovery)
    #expect(steps[7].durationSec == 30 && steps[7].cadence == 100)
    #expect(steps.last?.kind == .cooldown)
  }

  @Test func catalogRoundTripsAndReplacesTheLibrary() throws {
    let catalog = WorkoutLibrary.catalog
    #expect(try WorkoutCatalog.decode(catalog.encoded()) == catalog)
    let one = WorkoutCatalog(version: "t", workouts: [catalog.workouts[0]], exercises: [], strengthSessions: [])
    #expect(one.workouts[0].derivesLengths == false, "recovery keeps its written length")
    #expect(!catalog.strengthSessions.isEmpty && catalog.exercises.count >= 10)
  }

  @Test func notationRejectsGarbage() {
    #expect(throws: WorkoutNotation.ParseError.self) { try WorkoutNotation.parse("3x(12@88") }
    #expect(throws: WorkoutNotation.ParseError.self) { try WorkoutNotation.parse("hello") }
  }

  @Test func libraryHasAboutOneHundredFiftySessionsAcrossEveryCategory() {
    #expect(WorkoutLibrary.catalog.workouts.allSatisfy { (try? WorkoutNotation.parse($0.notation)) != nil })
    #expect(WorkoutLibrary.families.count >= 250)
    #expect(Set(WorkoutLibrary.all.map(\.id)).count == WorkoutLibrary.all.count)
    for category in WorkoutCategory.allCases {
      #expect(WorkoutLibrary.templates(in: category).count >= 5, "\(category)")
    }
  }

  @Test func everySessionHasSaneIndoorAndOutdoorVariants() {
    for template in WorkoutLibrary.all {
      #expect(template.durationMinutes(for: .outdoor) >= 25, "\(template.id)")
      #expect(template.durationMinutes(for: .indoor) <= template.durationMinutes(for: .outdoor), "\(template.id)")
      #expect(template.tss() > 10 && template.tss() < 400, "\(template.id)")
      #expect(template.intensityFactor() < 1.1, "\(template.id)")
    }
  }

  @Test func hardWorkoutsComeInSeveralLengthsWithTheSameCore() throws {
    let lengths = WorkoutLibrary.lengths(of: "thr-2x20")
    #expect(lengths.count >= 5)
    #expect(Set(lengths.map(\.family)) == ["thr-2x20"])
    let short = try #require(lengths.first)
    let long = try #require(lengths.last)
    #expect(short.id == "thr-2x20" && long.durationMinutes() >= 120)
    let intervals = { (template: WorkoutTemplate) in template.steps.filter { $0.kind == .interval } }
    #expect(intervals(short) == intervals(long))
    #expect(WorkoutLibrary.lengths(of: "test-ftp20").count == 1)
    #expect(WorkoutLibrary.lengths(of: "end").count == 12)
  }

  @Test func allOutStepsParseAsIntervalsWithoutATarget() throws {
    let steps = try WorkoutNotation.parse("wu10 20@!100 12s@!190r100 cd5")
    #expect(steps[1].allOut && steps[1].kind == .interval && steps[1].powerLow == 1.0)
    #expect(steps[2].allOut && steps[2].cadence == 100)
    #expect(!steps[0].allOut && !steps[3].allOut)
  }

  @Test func sprintsReleaseTheTrainerAndRecoverFully() {
    for template in WorkoutLibrary.all where template.category == .sprint {
      let steps = template.steps(for: .indoor)
      for (index, step) in steps.enumerated() where step.target >= 1.7 {
        #expect(step.allOut, "\(template.id)")
        if step.durationSec >= 30, index + 1 < steps.count { #expect(steps[index + 1].durationSec >= 8 * 60, "\(template.id)") }
      }
    }
  }

  @Test func libraryCoversTorqueAndEveryTest() {
    #expect(WorkoutLibrary.families.filter { $0.category == .torque }.count >= 20)
    for test in FitnessTest.allCases { #expect(WorkoutLibrary.all.contains { $0.test == test }, "\(test)") }
    #expect(WorkoutLibrary.all.filter(\.isLongRide).count >= 10)
  }

  @Test func testsTurnPowerIntoResults() {
    let twenty = Array(repeating: 150.0, count: 600) + Array(repeating: 300.0, count: 1200) + Array(repeating: 100.0, count: 300)
    #expect(FitnessTest.ftp20.ftp(from: twenty) == 279)
    let ramp = (0..<600).map { Double(150 + $0 / 60 * 20) }
    #expect(FitnessTest.ramp.ftp(from: ramp) == 248)
    let durability = Array(repeating: 320.0, count: 720) + Array(repeating: 180.0, count: 3600)
      + Array(repeating: 288.0, count: 720)
    let results = FitnessTest.aerobicDurability.results(from: durability)
    #expect(results.first { $0.label == "Durability" }?.percent == 90)
    #expect(results.first { $0.label == "Durability" }?.note == nil)
    let flat = Array(repeating: 300.0, count: 720) + Array(repeating: 180.0, count: 3600) + Array(repeating: 296.0, count: 720)
    let steady = FitnessTest.aerobicDurability.results(from: flat, weightKg: 70)
    #expect(steady.first { $0.label == "Durability" }?.note != nil, "a 1% drop is noise")
    let kilojoules = (300.0 * 720 + 180 * 3600) / 1000
    let perKilo = Int((kilojoules / 70).rounded())
    #expect(steady.first { $0.label == "Work before" }?.value == "\(perKilo) kJ/kg")
    #expect(FitnessTest.warmup.results(from: twenty).isEmpty)
    #expect(FitnessTest.ftp20.results(from: twenty).first?.formatted == "279 W ± 14")
    // 3 min at 360 W and 12 min at 300 W: CP = (300·720 − 360·180) / 540 = 280.
    let cp = Array(repeating: 360.0, count: 180) + Array(repeating: 100.0, count: 1200) + Array(repeating: 300.0, count: 720)
    #expect(FitnessTest.criticalPower.ftp(from: cp) == (280 * 0.95).rounded())
    #expect(!FitnessTest.isRealChange(250, from: 245) && FitnessTest.isRealChange(260, from: 245))
  }

  @Test func shortVO2EffortsAreRiddenHarder() throws {
    let two = try #require(WorkoutLibrary.template(id: "vo2-6x2")?.steps.first { $0.kind == .interval })
    let six = try #require(WorkoutLibrary.template(id: "vo2-3x6")?.steps.first { $0.kind == .interval })
    #expect(two.target > six.target + 0.1)
  }

  @Test func indoorEnduranceIsShorterAndOutdoorGetsABand() throws {
    let long = try #require(WorkoutLibrary.template(id: "end-180"))
    #expect(long.durationMinutes(for: .indoor) < long.durationMinutes(for: .outdoor))
    let steady = try #require(long.steps(for: .outdoor).first { $0.kind == .steady })
    #expect(steady.powerHigh - steady.powerLow > 0.05)
    #expect(long.steps(for: .indoor).first { $0.kind == .steady }?.powerLow == 0.68)
  }

  @Test func strengthSessionsCoverEveryEquipmentAndHaveLoad() {
    for session in StrengthLibrary.sessions {
      #expect(session.durationMinutes >= 20 && session.durationMinutes <= 75, "\(session.id)")
      #expect(session.estimatedTSS > 5 && session.estimatedTSS < 80, "\(session.id)")
      for item in session.exercises {
        let exercise = StrengthLibrary.exercise(id: item.exerciseID)
        #expect(exercise != nil, "\(item.exerciseID)")
        for equipment in Equipment.allCases { #expect(exercise?.variants[equipment] != nil) }
      }
    }
    let patterns = Set(StrengthLibrary.exercises.map(\.pattern))
    for pattern in [MovementPattern.squat, .hinge, .lunge, .stepUp, .core, .plyometric] { #expect(patterns.contains(pattern)) }
  }

  @Test func strengthLogLoadCountsCompletedSetsAndRPE() {
    let template = StrengthLibrary.session(id: "str-foundation-a")!
    let full = StrengthLog(templateID: template.id, performedAt: .now, durationMinutes: 50, exercises: template.exercises.map {
      ExerciseLog(exerciseID: $0.exerciseID, sets: (0..<$0.sets).map { _ in SetLog(reps: 6, weightKg: 60, rpe: 8) })
    })
    var half = full
    half.exercises = half.exercises.map { ExerciseLog(exerciseID: $0.exerciseID, sets: Array($0.sets.prefix(1))) }
    let fullLoad = StrengthLoad.estimate(log: full, template: template)
    #expect(fullLoad > 35 && fullLoad < 70)
    #expect(StrengthLoad.estimate(log: half, template: template) < fullLoad)
  }

  @Test func sessionRPEWinsAndHeavyWeightsAddNothing() {
    let template = StrengthLibrary.session(id: "str-foundation-a")!
    var log = StrengthLog(templateID: template.id, performedAt: .now, durationMinutes: 60, exercises: template.exercises.map {
      ExerciseLog(exerciseID: $0.exerciseID, sets: (0..<$0.sets).map { _ in SetLog(reps: 6, weightKg: 40, rpe: 6) })
    })
    var heavy = log
    heavy.exercises = heavy.exercises.map { ExerciseLog(exerciseID: $0.exerciseID, sets: $0.sets.map { _ in SetLog(reps: 6, weightKg: 140, rpe: 6) }) }
    #expect(StrengthLoad.estimate(log: heavy, template: template) == StrengthLoad.estimate(log: log, template: template))
    log.sessionRPE = 8
    #expect(abs(StrengthLoad.estimate(log: log, template: template) - 64) < 0.01)
  }
}
