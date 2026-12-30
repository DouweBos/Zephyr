import Foundation
import Testing
@testable import ZephyrKit

/// What a ride's checkpoint carries through the app closing: the workout at its step, the recording with a pause, the
/// free ride's road and the field rejoined round you.
struct RideResumeTests {
  init() { TestCatalog.load() }

  @Test func aFreeRideResumesOnTheRoadItHadTaken() {
    var ride = FreeRide(start: Traversal(road: WorldMap.aeolia.roads[0].id, forward: true))
    ride.turn = .left
    while ride.traversals.count < 4 { ride.extendIfNeeded(at: ride.route.lengthM - 10) }
    let resumed = FreeRide(traversals: ride.traversals)
    #expect(resumed.traversals == ride.traversals && abs(resumed.route.lengthM - ride.route.lengthM) < 0.01)
  }

}
