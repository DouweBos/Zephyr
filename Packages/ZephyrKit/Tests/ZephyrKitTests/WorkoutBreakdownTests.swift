import Foundation
import Testing
@testable import ZephyrKit

struct WorkoutBreakdownTests {
  init() { TestCatalog.load() }

  private func step(_ kind: StepKind, _ sec: Int, _ low: Double, _ high: Double? = nil, allOut: Bool = false) -> WorkoutStep {
    WorkoutStep(kind: kind, durationSec: sec, powerLow: low, powerHigh: high ?? low, allOut: allOut)
  }

  @Test func repeatsFoldIntoOneBlock() {
    let steps = [step(.warmup, 600, 0.5, 0.75)]
      + Array(repeating: [step(.interval, 180, 1.12), step(.recovery, 120, 0.5)], count: 4).flatMap { $0 }
      + [step(.cooldown, 300, 0.6, 0.4)]
    let blocks = WorkoutBreakdown(steps: steps).blocks
    #expect(blocks.map(\.repeats) == [1, 4, 1])
    #expect(blocks[1].steps.map(\.zone.name) == ["VO2max", "Recovery"])
    #expect(blocks.reduce(0) { $0 + $1.durationSec } == steps.reduce(0) { $0 + $1.durationSec })
  }

  @Test func stepsCarryEffortWattsAndHeartRate() throws {
    let blocks = WorkoutBreakdown(steps: [step(.interval, 600, 0.95), step(.interval, 20, 1.7, allOut: true)]).blocks
    let threshold = try #require(blocks.first?.steps.first)
    #expect(threshold.rpe == 7...7)
    #expect(threshold.watts(ftp: 250) == 238...238)
    #expect(threshold.beats(threshold: 170) == 160...168)
    let sprint = try #require(blocks.last?.steps.first)
    #expect(sprint.watts(ftp: 250) == nil)
    #expect(sprint.heartRate == nil)
    #expect(sprint.rpe == 10...10)
  }

  @Test func everyCatalogWorkoutBreaksDownToItsFullLength() {
    for template in WorkoutLibrary.all {
      let breakdown = WorkoutBreakdown(template: template)
      #expect(breakdown.blocks.reduce(0) { $0 + $1.durationSec } == template.steps(for: .indoor).reduce(0) { $0 + $1.durationSec })
    }
  }
}
