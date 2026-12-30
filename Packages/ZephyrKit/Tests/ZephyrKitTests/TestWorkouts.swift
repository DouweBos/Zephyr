import Foundation
@testable import ZephyrKit

extension WorkoutTemplate {
  /// A workout built from steps for a test of what plays or scores them; its numbers are the backend's to work out.
  static func testing(_ id: String = "custom-test", category: WorkoutCategory = .endurance, steps: [WorkoutStep]) -> WorkoutTemplate {
    let expansion = Expansion(steps: steps, durationSec: steps.reduce(0) { $0 + $1.durationSec }, intensityFactor: 0, tss: 0,
                              zoneSeconds: Array(repeating: 0, count: 7))
    return WorkoutTemplate(id: id, name: "Mine", category: category, summary: "", indoor: expansion, outdoor: expansion)
  }
}
