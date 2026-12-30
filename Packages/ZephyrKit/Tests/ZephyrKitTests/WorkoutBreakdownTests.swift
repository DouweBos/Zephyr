import Foundation
import Testing
@testable import ZephyrKit

/// The breakdown lays out the backend's folded blocks and zoned steps, with effort, watts and heart rate.
struct WorkoutBreakdownTests {
  init() { TestCatalog.load() }

  @Test func repeatsFoldIntoOneBlock() throws {
    let template = try #require(WorkoutLibrary.template(id: "vo2-5x4"))
    let blocks = WorkoutBreakdown(template: template).blocks
    let reps = try #require(blocks.first { $0.repeats == 5 })
    #expect(reps.steps.first?.zone.name == "VO2max")
    #expect(blocks.reduce(0) { $0 + $1.durationSec } == template.durationSec(for: .indoor))
  }

  @Test func stepsCarryEffortWattsAndHeartRate() throws {
    let template = try #require(WorkoutLibrary.template(id: "vo2-5x4"))
    let rep = try #require(WorkoutBreakdown(template: template).efforts.first?.steps.first)
    #expect(rep.rpe == 8...9)
    #expect(rep.watts(ftp: 250) == Int((rep.powerLow * 250).rounded())...Int((rep.powerHigh * 250).rounded()))
    #expect(rep.beats(threshold: 170) == 170...180)
    let steps = WorkoutLibrary.templates(in: .sprint).flatMap { WorkoutBreakdown(template: $0).blocks.flatMap(\.steps) }
    let sprint = try #require(steps.first { $0.allOut })
    #expect(sprint.watts(ftp: 250) == nil)
    #expect(sprint.heartRate == nil)
  }

  @Test func everyCatalogWorkoutBreaksDownToItsFullLength() {
    for template in WorkoutLibrary.all {
      let breakdown = WorkoutBreakdown(template: template)
      #expect(breakdown.blocks.reduce(0) { $0 + $1.durationSec } == template.durationSec(for: .indoor))
    }
  }
}
