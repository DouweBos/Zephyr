import Foundation
import Testing
@testable import ZephyrKit

struct RidePhysicsTests {
  @Test func theDraftSavesTheAirDragItTakesOffInWatts() {
    let physics = RidePhysics(riderKg: 75)
    let fast = 40 / 3.6
    let saved = physics.draftSaving(speed: fast, draft: 0.34)
    let difference = physics.steadyPower(speed: fast, grade: 0) - physics.steadyPower(speed: fast, grade: 0, draft: 0.34)
    #expect(abs(saved - difference) < 0.01)
    #expect(saved > 90 && saved < 100, "about 95 W at 40 km/h on a 34% wheel")
    #expect(physics.draftSaving(speed: 12 / 3.6, draft: 0.34) < 3, "little at climbing speed")
    #expect(physics.draftSaving(speed: 0, draft: 0.5) == 0 && physics.draftSaving(speed: fast, draft: 0) == 0)
  }
}
