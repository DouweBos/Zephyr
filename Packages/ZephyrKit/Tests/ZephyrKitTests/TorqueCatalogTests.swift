import Foundation
import Testing
@testable import ZephyrKit

struct TorqueCatalogTests {
  init() { TestCatalog.load() }

  @Test func torqueIsAtSixtyRpmNearThresholdWithNoSeventyRpmTempo() {
    let steps = WorkoutLibrary.all.filter { $0.category == .torque }.flatMap { $0.steps(for: .indoor) }
    let grinding = steps.filter { ($0.cadence ?? 999) <= 70 && !$0.allOut }
    #expect(!grinding.isEmpty)
    #expect(grinding.allSatisfy { $0.cadence == 60 && $0.powerLow >= 0.85 })
    #expect(!WorkoutLibrary.all.contains { $0.id.hasPrefix("torque-tempo-lowcad") })
  }
}
