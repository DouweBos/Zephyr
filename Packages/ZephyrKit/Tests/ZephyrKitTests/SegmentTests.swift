import Foundation
import Testing
@testable import ZephyrKit

/// spec/engine/segments.md: Aeolia's sprints, climbs and sectors, where routes ride them, and how efforts are timed.
struct SegmentTests {
  private let world = WorldMap.aeolia

  @Test func everyPlannedSegmentIsOnItsRoad() {
    let planned = SegmentLayout.plans.reduce(0) { $0 + ($1.bothWays ? 2 : 1) } + world.islands.count
    #expect(world.segments.count == planned)
    #expect(Set(world.segments.map(\.id)).count == world.segments.count, "ids are unique")
    #expect(Set(world.segments.map(\.kind)) == Set(Segment.Kind.allCases))
  }

  @Test func sprintsAreShortFlatStraights() {
    for sprint in world.segments where sprint.kind == .sprint {
      #expect((300...600).contains(sprint.lengthM), "\(sprint.name) is \(Int(sprint.lengthM)) m")
      #expect(abs(sprint.averageGrade) < 0.015, "\(sprint.name) climbs \(sprint.averageGrade)")
      let road = world.roads[sprint.road]
      let a = road.samples[Int(sprint.startM / Route.spacing)], b = road.samples[Int(sprint.endM / Route.spacing)]
      #expect(hypot(b.x - a.x, b.y - a.y) > sprint.lengthM * 0.97, "\(sprint.name) bends")
    }
  }

  @Test func climbsGoUpFromFootToTop() throws {
    for climb in world.segments where climb.kind == .climb {
      #expect(climb.averageGrade >= RouteWorkout.climbGrade, "\(climb.name) at \(climb.averageGrade)")
    }
    let north = try #require(world.segments.first { $0.id == "col-du-vent-north" })
    #expect(!north.forward, "the north side climbs against its road, from North Bay")
    #expect(north.gainM > 900)
    for island in world.islands {
      let climb = try #require(world.segments.first { $0.id == island.id })
      guard island.id != "koppenberg" else { continue }
      #expect(abs(climb.gainM - island.climb.published.gainM) / island.climb.published.gainM < 0.05, "\(climb.name)")
    }
    let koppenberg = try #require(world.segments.first { $0.id == "koppenberg" })
    #expect(koppenberg.lengthM < 900 && koppenberg.surface == .cobbles && koppenberg.averageGrade > 0.08, "timed on its cobbles")
  }

  @Test func routesRideTheirSegmentsTheRightWay() throws {
    let crit = try #require(RouteLibrary.route(id: "harbour-crit"))
    #expect(crit.segments.map(\.id).contains("havenmouth-sprint"))
    #expect(crit.segments.map(\.id).contains("fort-street"))
    #expect(try #require(RouteLibrary.route(id: "beacon-loop")).segments.contains { $0.id == "beacon-hill" })
    for route in RouteLibrary.all {
      for placed in route.segments {
        // Where the route says the segment starts and ends is where it is on its road.
        let road = world.roads[placed.segment.road]
        for (routeM, roadM) in [(placed.startM, placed.segment.startM), (placed.endM, placed.segment.endM)] {
          let p = route.position(at: routeM), s = road.samples[min(road.samples.count - 1, Int(roadM / Route.spacing))]
          #expect(hypot(p.x - s.x, p.y - s.y) < 40, "\(placed.segment.name) on \(route.name)")
        }
        let rise = route.elevation(at: placed.endM - 1) - route.elevation(at: placed.startM)
        if placed.segment.kind == .climb { #expect(rise > 0, "\(placed.segment.name) climbs on \(route.name)") }
      }
    }
    for island in world.islands {
      let route = try #require(RouteLibrary.route(id: island.id))
      #expect(route.segments.map(\.id) == [island.id], "up the climb, not back down it")
    }
  }

  @Test func aSteadyRiderIsTimedOverTheSegment() throws {
    let route = try #require(RouteLibrary.route(id: "harbour-crit"))
    let sprint = try #require(route.segments.first { $0.id == "havenmouth-sprint" })
    var timer = SegmentTimer()
    let speed = 10.0, dt = 0.05
    var d = 0.0
    var finished: [SegmentEffort] = []
    while d < route.lengthM * 2 + 10 {
      d += speed * dt
      finished += timer.step(route: route, riders: [.init(id: 0, name: "You", distance: d, power: 250)], dt: dt)
    }
    let efforts = finished.filter { $0.segmentID == sprint.id }
    #expect(efforts.count == 2, "once a lap")
    let effort = try #require(efforts.first)
    #expect(abs(effort.seconds - sprint.lengthM / speed) < 0.06)
    #expect(abs((effort.avgPower ?? 0) - 250) < 5)
    #expect(effort.splits.count == 11 && effort.splits == effort.splits.sorted())
    #expect(abs(effort.splits[5] - effort.seconds / 2) < 0.1)
  }

  @Test func aPassStartedBeforeTheRideIsntTimed() throws {
    let route = try #require(RouteLibrary.route(id: "harbour-crit"))
    let sprint = try #require(route.segments.first { $0.id == "havenmouth-sprint" })
    var timer = SegmentTimer()
    var d = (sprint.startM + sprint.endM) / 2
    var finished: [SegmentEffort] = []
    for _ in 0..<400 {
      d += 1
      finished += timer.step(route: route, riders: [.init(id: 0, name: "You", distance: d, power: 200)], dt: 0.1)
    }
    #expect(!finished.contains { $0.segmentID == sprint.id })
  }

  @Test func theGroupIsRankedAgainstYouAndErgIsFlagged() throws {
    let route = try #require(RouteLibrary.route(id: "harbour-crit"))
    let sprint = try #require(route.segments.first { $0.id == "havenmouth-sprint" })
    var timer = SegmentTimer()
    // A faster rider ahead finishes first; a slower one behind finishes after you and still joins your field.
    var you = sprint.startM - 20, fast = sprint.startM - 10, slow = sprint.startM - 30
    var live: SegmentTimer.Live?
    for _ in 0..<2000 {
      you += 0.5; fast += 0.6; slow += 0.4
      timer.step(route: route, riders: [.init(id: 0, name: "You", distance: you, power: 300),
                                        .init(id: 1, name: "Mara", distance: fast, power: 300),
                                        .init(id: 2, name: "Joost", distance: slow, power: 300)], dt: 0.05, erg: true)
      if live == nil, let now = timer.live(distance: you), now.fraction > 0.5 { live = now }
    }
    let effort = try #require(timer.efforts.first { $0.segmentID == sprint.id })
    #expect(effort.field.map(\.name) == ["Mara", "Joost"])
    #expect(effort.rank == 2 && effort.fieldSize == 3)
    #expect(effort.erg)
    #expect(live?.segment.id == sprint.id && live?.metresToGo ?? 0 > 0)
  }

  @Test func theGhostSaysHowFarAheadYouAre() {
    let splits = (0...10).map { Double($0) * 6 }
    #expect(SegmentEffort.ghostDelta(elapsed: 27, fraction: 0.5, splits: splits) == -3)
    #expect(SegmentEffort.ghostDelta(elapsed: 33, fraction: 0.5, splits: splits) == 3)
  }

  @Test func personalRecordsComeFromSavedRides() throws {
    func effort(_ seconds: Double) -> SegmentEffort {
      SegmentEffort(segmentID: "beacon-hill", name: "Beacon Hill", kind: .climb, lengthM: 1600, seconds: seconds,
                    startSec: 600, avgPower: 280, erg: false, splits: [])
    }
    var older = Activity(id: "a", source: .zephyr, name: "Beacon Loop", sport: .ride, startDate: .distantPast, durationSec: 3600)
    older.segmentEfforts = [effort(410)]
    var newer = older
    newer.id = "b"
    newer.startDate = .now
    newer.segmentEfforts = [effort(398), effort(420)]
    let history = SegmentHistory(activities: [older, newer])
    let record = try #require(history.personalRecord(on: "beacon-hill"))
    #expect(record.effort.seconds == 398 && record.activityID == "b")
    #expect(history.efforts(on: "beacon-hill").count == 3)
    #expect(history.rank(of: 405, on: "beacon-hill") == 2)
    // They travel with the activity.
    let data = try JSONEncoder.zephyr.encode(newer)
    #expect(try JSONDecoder.zephyr.decode(Activity.self, from: data).segmentEfforts == newer.segmentEfforts)
  }
}
