import Foundation
import Testing
@testable import ZephyrKit

/// A group ride's etiquette: the fence off the front and leaving the event.
struct EventGroupRideTests {
  init() { TestCatalog.load() }

  /// You and an event's field on one road, ridden a second at a time.
  struct Ride {
    var group: GroupRide
    let route: Route
    var distance = 0.0
    var speed = 0.0
    let physics = RidePhysics(riderKg: 72)

    init(kind: RideEvent.Kind = .groupRide, routeID: String = "harbour-crit", laps: Int = 6, field: Int = 20, seed: UInt64 = 7) {
      route = RouteLibrary.route(id: routeID)!
      let event = RideEvent(id: "test", kind: kind, name: "Coastal Coffee Ride", start: .now, routeID: routeID, laps: laps,
                            band: kind == .groupRide ? 1.8...2.3 : nil, fieldSize: field)
      group = GroupRide(event: event, route: route, yourKg: 72, yourFTP: 240, at: 0, seed: seed)
    }

    /// `seconds` at `watts`, calling `each` once a second.
    mutating func ride(_ seconds: Int, watts: Double, each: (GroupRide) -> Void = { _ in }) {
      for tick in 1...(seconds * 10) {
        let grade = route.smoothedGrade(at: distance)
        group.step(route: route, distance: distance, speed: speed, power: watts, dt: 0.1)
        speed = physics.advance(speed: speed, power: watts, grade: grade, draft: group.you.draft, dt: 0.1)
        distance += speed * 0.1
        if tick % 10 == 0 { each(group) }
      }
    }
  }

  /// The leader's pace at your weight: 2.05 W/kg × 72 kg.
  static let sitIn = 150.0

  @Test func theFenceCountsDownClearsAndLetsYouLeave() throws {
    // Sitting in, there's no fence; off the front, past it, the countdown starts.
    var fresh = Ride()
    fresh.ride(120, watts: Self.sitIn)
    #expect(fresh.group.fenceStatus == nil)
    var first: FenceStatus?
    while first == nil, fresh.group.time < 400 {
      fresh.ride(1, watts: 420)
      first = fresh.group.fenceStatus
    }
    let fence = try #require(first)
    #expect(fence.secondsLeft == Int(GroupRide.fenceCountdownS) && !fence.isLastSeconds)
    #expect(fence.pastFenceM >= 0 && fence.aheadSeconds > 0)
    fresh.ride(5, watts: 420)
    #expect((fresh.group.fenceStatus?.secondsLeft ?? 0) < fence.secondsLeft)
    // Drop back behind the leader before it runs out, and it clears.
    fresh.ride(60, watts: 60)
    #expect(fresh.group.fenceStatus == nil && fresh.group.leftEventAt == nil)
    // Stay out past the countdown and you've left: no fence, no waiting leader, and the result says so.
    var gone = Ride()
    gone.ride(120, watts: Self.sitIn)
    var last: FenceStatus?
    gone.ride(200, watts: 420) { group in if let fence = group.fenceStatus { last = fence } }
    let left = try #require(gone.group.leftEventAt)
    #expect(last?.isLastSeconds == true)
    #expect(gone.group.fenceStatus == nil && gone.group.partnerStatus == nil)
    let result = try #require(gone.group.eventResult(eventID: "test"))
    #expect(result.leftAfterSeconds == left && result.seconds == nil)
    // Riding on to the line later doesn't finish an event you've left.
    gone.ride(1200, watts: 300)
    #expect(gone.group.run?.finishTimes[0] == nil)
  }

  @Test func onlyAGroupRideHasAFence() {
    var race = Ride(kind: .race, laps: 2)
    race.ride(200, watts: 420)
    #expect(race.group.fenceStatus == nil && race.group.leftEventAt == nil)
  }
}
