import Foundation
import Testing
@testable import ZephyrKit

struct LibraryTests {
  @Test func notationParsesRepeatsRampsAndCadence() throws {
    let steps = try WorkoutNotation.parse("wu10 3x(12@88-93, 5@55) 30s@150r100 cd8")
    #expect(steps.count == 1 + 6 + 1 + 1)
    #expect(steps[0].kind == .warmup && steps[0].durationSec == 600)
    #expect(steps[1].kind == .interval && steps[1].powerLow == 0.88 && steps[1].powerHigh == 0.93)
    #expect(steps[2].kind == .recovery)
    #expect(steps[7].durationSec == 30 && steps[7].cadence == 100)
    #expect(steps.last?.kind == .cooldown)
  }

  @Test func notationRejectsGarbage() {
    #expect(throws: WorkoutNotation.ParseError.self) { try WorkoutNotation.parse("3x(12@88") }
    #expect(throws: WorkoutNotation.ParseError.self) { try WorkoutNotation.parse("hello") }
  }

  @Test func libraryHasAboutOneHundredFiftySessionsAcrossEveryCategory() {
    #expect(WorkoutLibrary.all.count == WorkoutLibrary.entries.count)
    #expect(WorkoutLibrary.all.count >= 145)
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
    let fullLoad = StrengthLoad.estimate(log: full, template: template, bodyWeightKg: 70)
    #expect(fullLoad > 35 && fullLoad < 70)
    #expect(StrengthLoad.estimate(log: half, template: template, bodyWeightKg: 70) < fullLoad)
  }
}
