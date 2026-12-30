import Foundation
import Testing
@testable import ZephyrKit

/// What the device still does with the library: fitness tests' results and strength load. The workouts themselves are
/// the backend's (engine `library.test.ts`).
struct LibraryTests {
  init() { TestCatalog.load() }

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
