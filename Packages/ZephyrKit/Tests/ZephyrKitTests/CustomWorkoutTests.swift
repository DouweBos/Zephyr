import Foundation
import Testing
@testable import ZephyrKit

/// The rider's own workouts on the device: found by id once the backend expanded them, and played and scored like any
/// other. The backend parses, names and scores them (engine `workouts.test.ts`).
struct CustomWorkoutTests {
  init() { TestCatalog.load() }

  private func step(_ kind: StepKind, _ minutes: Int, _ power: Double, freeRide: Bool = false, cues: [WorkoutCue] = []) -> WorkoutStep {
    WorkoutStep(kind: kind, durationSec: minutes * 60, powerLow: power, freeRide: freeRide, cues: cues)
  }

  @Test func aCustomWorkoutRidesAsWrittenAndFollowsFTP() throws {
    let template = WorkoutTemplate.testing("custom-mine", steps: [step(.warmup, 10, 0.5), step(.steady, 60, 0.65), step(.cooldown, 8, 0.5)])
    WorkoutLibrary.register([CustomWorkout(id: template.id, name: "Mine", notation: "wu10 60@65 cd8", template: template)])
    #expect(template.isCustom)
    #expect(WorkoutLibrary.template(id: template.id) == template)
    #expect(!WorkoutLibrary.all.contains { $0.id == template.id }, "the planner never picks it")
    let at200 = WorkoutPlayer(template: template, ftp: 200), at300 = WorkoutPlayer(template: template, ftp: 300)
    #expect(at200.intervals[1].lowWatts == 130 && at300.intervals[1].lowWatts == 195)
    WorkoutLibrary.unregister(id: template.id)
    #expect(WorkoutLibrary.template(id: template.id) == nil)
  }

  @Test func freeRidesReleaseTheTrainerAndShowCues() throws {
    let template = WorkoutTemplate.testing(steps: [
      step(.steady, 5, 0.6, freeRide: true, cues: [WorkoutCue(text: "Spin easy")]),
      step(.steady, 5, 0.9, cues: [WorkoutCue(text: "Settle in"), WorkoutCue(offsetSec: 60, text: "Halfway")]),
    ])
    let player = WorkoutPlayer(template: template, ftp: 250)
    #expect(player.targetWatts == nil && player.ergWatts == nil && player.ergStatus == .freeRide && player.askedWatts == nil)
    #expect(player.cue == "Spin easy")
    #expect(player.previewing(interval: 0, seconds: WorkoutPlayer.cueSeconds).cue == nil)
    let settling = player.previewing(interval: 1)
    #expect(settling.targetWatts == 225 && settling.cue == "Settle in")
    #expect(player.previewing(interval: 1, seconds: 60).cue == "Halfway")
  }

  @Test func freeRidingIsNotScoredForCompliance() throws {
    let template = WorkoutTemplate.testing(steps: [step(.steady, 5, 0.6, freeRide: true), step(.steady, 5, 0.9)])
    let start = WorkoutPlayer(template: template, ftp: 200)
    var tracker = ComplianceTracker()
    for second in 0..<600 {
      let player = start.previewing(interval: 0, seconds: second)
      tracker.record(power: 150, interval: player.current, target: player.askedWatts)
    }
    let compliance = tracker.compliance(actualTSS: nil, plannedTSS: nil)
    #expect(compliance.intervals.count == 1 && compliance.intervals[0].index == 1)
  }
}
