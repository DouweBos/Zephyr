import Foundation
import Testing
@testable import ZephyrKit

struct StrengthRestTests {
  private let template = StrengthSessionTemplate(
    id: "t", name: "T", phase: .foundation, summary: "",
    exercises: [StrengthPrescription(exerciseID: "squat", sets: 2, reps: 8, rpe: 7, restSec: 90),
                StrengthPrescription(exerciseID: "plank", sets: 1, reps: 30, isTimed: true, rpe: 6, restSec: 0)])

  private func logs(done: Set<Int>) -> [ExerciseLog] {
    let sets = (0..<3).map { SetLog(reps: 8, weightKg: 20, rpe: nil, completed: done.contains($0)) }
    return [ExerciseLog(exerciseID: "squat", sets: Array(sets[0..<2])), ExerciseLog(exerciseID: "plank", sets: [sets[2]])]
  }

  @Test func aDoneSetStartsTheExercisesRestUntilTheLastSet() throws {
    let now = Date(timeIntervalSince1970: 0)
    let first = logs(done: [0])
    var rest = try #require(StrengthRest.after(completing: first[0].sets[0].id, in: first, template: template, at: now))
    #expect(rest.seconds == 90 && rest.remaining(at: now.addingTimeInterval(30)) == 60)
    rest.extend(by: 15)
    #expect(rest.remaining(at: now.addingTimeInterval(100)) == 5 && !rest.isOver(at: now.addingTimeInterval(100)))
    #expect(rest.isOver(at: now.addingTimeInterval(105)))
    let notDone = logs(done: [])
    #expect(StrengthRest.after(completing: notDone[0].sets[0].id, in: notDone, template: template, at: now) == nil)
    let last = logs(done: [0, 1, 2])
    #expect(StrengthRest.after(completing: last[0].sets[1].id, in: last, template: template, at: now) == nil)
  }
}
