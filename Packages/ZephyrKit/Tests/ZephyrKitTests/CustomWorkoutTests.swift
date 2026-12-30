import Foundation
import Testing
@testable import ZephyrKit

/// The workout builder's engine: notation for every block, how a custom workout is named and judged, and swapping one
/// in for a planned session.
struct CustomWorkoutTests {
  init() { TestCatalog.load() }

  let calendar = Calendar.training
  var monday: Date { calendar.startOfWeek(for: Date(timeIntervalSince1970: 1_767_000_000)) }

  private func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: monday)! }

  private func ride(_ id: String, on offset: Int, key: Bool, tss: Double = 50, minutes: Int = 60) -> PlannedSession {
    let template = WorkoutLibrary.templates(in: key ? .threshold : .endurance)[0]
    return PlannedSession(id: id, date: day(offset), kind: .ride(templateID: template.id, variant: .indoor), plannedTSS: tss,
                          durationMinutes: minutes, isKey: key)
  }

  private func week(_ sessions: [PlannedSession], phase: TrainingPhase = .build) -> TrainingWeek {
    TrainingWeek(start: monday, phase: phase, cycle: 1, weekInCycle: 2, targetTSS: 450, sessions: sessions)
  }

  private func custom(_ notation: String, name: String = "Mine") throws -> WorkoutTemplate {
    let workout = CustomWorkout(name: name, notation: notation)
    WorkoutLibrary.register([workout])
    return try #require(workout.template)
  }

  @Test func notationCarriesRampsFreeRidesAndCues() throws {
    let steps = try WorkoutNotation.parse("wu12@40-75 10@~60r85{Ride as you like} 3x(4@110{Go, go (hard)}{30s:Hold it}, 3@50) cd6@70-45")
    #expect(steps[0].kind == .warmup && steps[0].powerLow == 0.40 && steps[0].powerHigh == 0.75 && steps[0].durationSec == 720)
    #expect(steps[1].freeRide && steps[1].releasesTrainer && steps[1].cadence == 85 && steps[1].kind == .steady)
    #expect(steps[1].cues == [WorkoutCue(text: "Ride as you like")])
    #expect(steps[2].kind == .interval && steps[2].cues == [WorkoutCue(text: "Go, go (hard)"), WorkoutCue(offsetSec: 30, text: "Hold it")])
    #expect(steps[3].kind == .recovery && steps.count == 2 + 6 + 1)
    #expect(steps.last?.powerLow == 0.70 && steps.last?.powerHigh == 0.45)
    #expect(throws: WorkoutNotation.ParseError.self) { try WorkoutNotation.parse("5@90{unclosed") }
  }

  @Test func blocksRoundTripThroughTheNotation() throws {
    let blocks: [WorkoutBlock] = [
      .new(.warmup), .new(.steady), WorkoutBlock(kind: .intervals, durationSec: 30, power: 1.2, cadence: 100, repeats: 8,
                                                 offDurationSec: 30, offPower: 0.5, cue: "Short and sharp"),
      .new(.freeRide), WorkoutBlock(kind: .steady, durationSec: 15, power: 2.0, allOut: true), .new(.cooldown),
    ]
    let notation = WorkoutBlock.notation(for: blocks)
    #expect(notation == "wu10@45-70 10@65 8x(30s@120r100{Short and sharp}, 30s@50) 10@~60 15s@!200 cd8@65-40")
    let back = try WorkoutBlock.blocks(from: notation)
    #expect(WorkoutBlock.notation(for: back) == notation)
    #expect(back.map(\.kind) == [.warmup, .steady, .intervals, .freeRide, .steady, .cooldown])
    #expect(back.reduce(0) { $0 + $1.totalSec } == (try WorkoutNotation.parse(notation)).reduce(0) { $0 + $1.durationSec })
  }

  @Test func aCatalogWorkoutOpensInTheBuilder() throws {
    for entry in WorkoutLibrary.catalog.workouts.prefix(60) {
      let blocks = try WorkoutBlock.blocks(from: entry.notation)
      let rebuilt = try WorkoutNotation.parse(WorkoutBlock.notation(for: blocks))
      let original = try WorkoutNotation.parse(entry.notation)
      #expect(rebuilt.reduce(0) { $0 + $1.durationSec } == original.reduce(0) { $0 + $1.durationSec }, "\(entry.id)")
    }
  }

  @Test func aCustomWorkoutIsNamedByItsHardestMeaningfulWork() throws {
    #expect(try custom("wu10 5x(3@115, 3@50) cd8").category == .vo2max)
    #expect(try custom("wu10 3x(10@98, 5@55) cd8").category == .threshold)
    #expect(try custom("wu10 2x(20@90, 5@55) cd8").category == .sweetSpot)
    #expect(try custom("wu10 8x(10s@!200, 5@55) cd8").category == .sprint)
    #expect(try custom("wu10 4x(8@88r60, 4@55) cd8").category == .torque)
    // Over-unders are threshold work, and a sprint at the end of it doesn't make it a sprint session.
    #expect(try custom("wu10 3x(8@95, 2@108, 4@55) cd8").category == .threshold)
    #expect(try custom("wu10 3x(10@98, 5@55) 30s@!180 cd8").category == .threshold)
    // One short effort in a long easy ride doesn't make it a VO2 session.
    #expect(try custom("wu10 60@65 3@115 30@65 cd8").category == .endurance)
    #expect(try custom("45@52").category == .recovery)
    // Warm-ups, cool-downs and free riding aren't the goal.
    #expect(try custom("wu20@50-110 40@~95 cd10").category == .endurance)
  }

  @Test func aCustomWorkoutRidesAsWrittenAndFollowsFTP() throws {
    let template = try custom("wu10 60@65 cd8")
    #expect(template.isCustom)
    #expect(template.durationMinutes(for: .indoor) == 78, "no indoor trim for the rider's own workout")
    #expect(WorkoutLibrary.template(id: template.id) == template)
    #expect(!WorkoutLibrary.all.contains { $0.id == template.id }, "the planner never picks it")
    let at200 = WorkoutPlayer(template: template, ftp: 200), at300 = WorkoutPlayer(template: template, ftp: 300)
    #expect(at200.intervals[1].lowWatts == 130 && at300.intervals[1].lowWatts == 195)
    WorkoutLibrary.unregister(id: template.id)
    #expect(WorkoutLibrary.template(id: template.id) == nil)
  }

  @Test func freeRidesReleaseTheTrainerAndShowCues() throws {
    let template = try custom("5@~60{Spin easy} 5@90{Settle in}{60s:Halfway}")
    let player = WorkoutPlayer(template: template, ftp: 250)
    #expect(player.targetWatts == nil && player.ergWatts == nil && player.ergStatus == .freeRide && player.askedWatts == nil)
    #expect(player.cue == "Spin easy")
    #expect(player.previewing(interval: 0, seconds: WorkoutPlayer.cueSeconds).cue == nil)
    let settling = player.previewing(interval: 1)
    #expect(settling.targetWatts == 225 && settling.cue == "Settle in")
    #expect(player.previewing(interval: 1, seconds: 60).cue == "Halfway")
    let xml = ZwoWriter.xml(for: template, ftp: 250)
    #expect(xml.contains("<FreeRide Duration=\"300\">") && xml.contains("<textevent timeoffset=\"60\" message=\"Halfway\"/>"))
    #expect(xml.contains("</SteadyState>"))
    let session = ride("s", on: 0, key: false)
    #expect(PlannedWorkout(session: session, template: template, ftp: 250).steps[0].targetWattsHigh == 0)
  }

  @Test func freeRidingIsNotScoredForCompliance() throws {
    let template = try custom("5@~60 5@90")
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
