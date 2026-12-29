import Foundation
import Testing
@testable import ZephyrKit

struct SprintLoadTests {
  init() { TestCatalog.load() }

  @Test func sprintHeavySessionsScoreWithAThirtySecondSmoothedIF() throws {
    let sprints = try WorkoutTemplate(id: "s", name: "Sprints", category: .sprint, summary: "",
                                      steps: WorkoutNotation.parse("8x(10s@!180, 5@50)"))
    let steps = sprints.steps(for: .indoor)
    let raw = pow(steps.reduce(0.0) { $0 + pow($1.target, 4) * Double($1.durationSec) } / Double(sprints.durationSec(for: .indoor)), 0.25)
    let smoothed = sprints.intensityFactor(for: .indoor)
    // Ten seconds at 180% spread over a 30 s window: well under the raw fourth-power mean.
    #expect(smoothed < raw * 0.85 && smoothed > 0.5)
    #expect(WorkoutTemplate.isSprintHeavy(steps))

    // Steady work has no sprint and keeps the plain target maths.
    let steady = try WorkoutTemplate(id: "t", name: "Threshold", category: .threshold, summary: "",
                                     steps: WorkoutNotation.parse("wu10 2x(10@100, 5@55) cd10"))
    #expect(!WorkoutTemplate.isSprintHeavy(steady.steps(for: .indoor)))
    let library = try #require(WorkoutLibrary.all.first { $0.category == .sprint })
    #expect(library.tss(for: .indoor) > 0)
  }
}
