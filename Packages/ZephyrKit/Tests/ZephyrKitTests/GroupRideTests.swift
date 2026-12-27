import Foundation
import Testing
@testable import ZephyrKit

struct DraftingTests {
  @Test func savingFallsWithTheGapBehindOneRider() {
    // On the wheel (0.3 m gap) about 38%, at 1.4 m about 28%, little left past 5 m, nothing past reach.
    let close = Drafting.behind(ahead: Drafting.bikeLengthM + 0.3, offset: 0)
    let further = Drafting.behind(ahead: Drafting.bikeLengthM + 1.4, offset: 0)
    #expect(abs(close - 0.38) < 0.02)
    #expect(abs(further - 0.28) < 0.02)
    #expect(Drafting.behind(ahead: Drafting.bikeLengthM + 5, offset: 0) < 0.11)
    #expect(Drafting.behind(ahead: 13, offset: 0) == 0)
    #expect(Drafting.behind(ahead: -2, offset: 0) == 0)
  }

  @Test func ridingOffTheWheelLosesTheDraft() {
    let inline = Drafting.behind(ahead: 2, offset: 0)
    #expect(Drafting.behind(ahead: 2, offset: 0.3) < inline * 0.65)
    #expect(Drafting.behind(ahead: 2, offset: 0.7) < inline * 0.1)
  }

  @Test func aLineSavesMoreTheFurtherBackYouRide() {
    // A tight line of four: about 5, 45, 55 and 57% in a team pursuit; the front rider gets a little from the wheel behind.
    let line = (0..<4).map { PackSpot(distance: -Double($0) * (Drafting.bikeLengthM + 0.2), lane: 3) }
    let savings = line.indices.map { k in Drafting.saving(at: line[k], among: line.enumerated().filter { $0.offset != k }.map(\.element)) }
    #expect(savings[0] > 0.01 && savings[0] < 0.04)
    #expect(savings[1] > 0.35 && savings[1] < 0.48)
    #expect(savings[2] > savings[1] && savings[2] < 0.6)
    #expect(savings[3] > savings[2] && savings[3] < Drafting.maxSaving)
  }

  @Test func aDraftNeedsLessPowerForTheSameSpeed() {
    let physics = RidePhysics(riderKg: 75)
    let alone = physics.steadyPower(speed: 40 / 3.6, grade: 0)
    let sheltered = physics.steadyPower(speed: 40 / 3.6, grade: 0, draft: 0.38)
    #expect(sheltered < alone * 0.75)
    #expect(physics.steadySpeed(power: 200, grade: 0, draft: 0.38) > physics.steadySpeed(power: 200, grade: 0) + 1.5)
    // Up a steep climb drag matters little, so the draft does too.
    let climbing = physics.steadyPower(speed: 12 / 3.6, grade: 0.08)
    #expect(physics.steadyPower(speed: 12 / 3.6, grade: 0.08, draft: 0.38) > climbing * 0.95)
  }
}

struct GroupRideTests {
  init() { TestCatalog.load() }

  /// You ride `watts(time, grade)` through your own physics with the draft the group gives you.
  struct Rig {
    var group: GroupRide
    let route: Route
    var distance: Double
    var speed = 0.0
    let physics = RidePhysics(riderKg: 72)

    init(route: Route, at distance: Double = 0, seed: UInt64 = 7) {
      self.route = route
      self.distance = distance
      group = GroupRide(seed: seed, yourKg: 72, yourFTP: 260, at: distance, isLoop: route.isLoop)
    }

    mutating func ride(seconds: Double, dt: Double = 0.05, each: (GroupRide) -> Void = { _ in },
                       watts: (Double) -> Double) {
      for _ in 0..<Int(seconds / dt) {
        let grade = route.smoothedGrade(at: distance)
        let power = watts(grade)
        group.step(route: route, distance: distance, speed: speed, power: power, dt: dt)
        speed = physics.advance(speed: speed, power: power, grade: grade, draft: group.you.draft, dt: dt)
        distance += speed * dt
        each(group)
      }
    }

    /// The gaps to the riders of the group on the road (not the solo riders on their own ride).
    var gaps: [Double] { group.bots.filter { $0.role == .group && $0.isOnRoad }.map { $0.distance - distance } }
  }

  @Test func theSameSeedRidesTheSameRide() throws {
    let route = try #require(RouteLibrary.route(id: "col-du-vent"))
    var a = Rig(route: route), b = Rig(route: route)
    a.ride(seconds: 120) { 210 + $0 * 1500 }
    b.ride(seconds: 120) { 210 + $0 * 1500 }
    #expect(a.group == b.group)
    #expect(Rig(route: route, seed: 8).group.riders.map(\.name) != a.group.riders.map(\.name))
  }

  @Test func aSteadyRiderRidesInTheGroupAndDrafts() throws {
    let route = try #require(RouteLibrary.route(id: "polder-loop"))
    var rig = Rig(route: route)
    var drafted = 0.0, samples = 0.0, near = 0.0
    rig.ride(seconds: 600, each: { group in
      drafted += group.you.draft
      samples += 1
      // Those on the road riding with the group, not off up the road on a move.
      let riding = group.bots.filter { $0.role == .group && $0.isOnRoad && !$0.isAway }
      near += Double(riding.filter { abs($0.distance - group.you.distance) < 30 }.count) / Double(max(riding.count, 1))
    }) { _ in 200 }
    #expect(near / samples > 0.7)
    #expect(drafted / samples > 0.2)
  }

  @Test func botsDraftEachOther() throws {
    let route = try #require(RouteLibrary.route(id: "polder-loop"))
    var rig = Rig(route: route)
    rig.ride(seconds: 300) { _ in 200 }
    #expect(rig.group.bots.filter { $0.draft > 0.15 }.count >= 3)
  }

  @Test func anAttackOnAClimbDropsTheWeakerRiders() throws {
    let route = try #require(RouteLibrary.route(id: "col-du-vent"))
    let climb = try #require(route.climbs.max { $0.lengthM < $1.lengthM })
    var rig = Rig(route: route, at: climb.startM)
    rig.ride(seconds: 60) { _ in 230 }
    rig.ride(seconds: 240) { _ in 360 }
    let behind = rig.gaps.filter { $0 < -40 }
    #expect(behind.count >= 2)
    // Strung out, not riding as a block.
    #expect((rig.gaps.max() ?? 0) - (rig.gaps.min() ?? 0) > 80)
  }

  @Test func inAWorkoutTheGroupRidesYourIntervalsWithYou() throws {
    let route = try #require(RouteLibrary.route(id: "col-du-vent"))
    let climb = try #require(route.climbs.max { $0.lengthM < $1.lengthM })
    // VO2 intervals up the climb and easy recoveries: alone, the group would shed riders on the efforts.
    func intervals(_ rig: inout Rig) {
      rig.ride(seconds: 60) { _ in 200 }
      for _ in 0..<2 {
        rig.ride(seconds: 180) { _ in 360 }
        rig.ride(seconds: 120) { _ in 120 }
      }
      rig.ride(seconds: 180) { _ in 360 }
    }
    var racing = Rig(route: route, at: climb.startM)
    intervals(&racing)
    var workout = Rig(route: route, at: climb.startM)
    workout.group.ridesYourWorkout = true
    intervals(&workout)
    #expect(racing.gaps.filter { abs($0) > 40 }.count >= 2)
    #expect(workout.gaps.filter { abs($0) < 40 }.count >= workout.gaps.count - 1)
  }

  @Test func strongerRidersRideAwayFromAnEasyOne() throws {
    let route = try #require(RouteLibrary.route(id: "polder-loop"))
    var rig = Rig(route: route)
    rig.ride(seconds: 120) { _ in 200 }
    rig.ride(seconds: 600) { _ in 90 }
    #expect(rig.gaps.filter { $0 > 60 }.count >= 2)
  }

  @Test func droppedRidersRegroupWhenThePaceEases() throws {
    let route = try #require(RouteLibrary.route(id: "polder-loop"))
    var rig = Rig(route: route)
    rig.ride(seconds: 60) { _ in 200 }
    rig.ride(seconds: 150) { _ in 420 }
    let dropped = rig.gaps.filter { $0 < -25 }.count
    rig.ride(seconds: 240) { _ in 150 }
    #expect(dropped >= 1)
    #expect(rig.gaps.filter { $0 < -25 }.count < dropped)
  }

  @Test func ridersNeverRideThroughEachOther() throws {
    let route = try #require(RouteLibrary.route(id: "col-du-vent"))
    var rig = Rig(route: route)
    var overlaps = 0
    var lanesInRange = true
    rig.ride(seconds: 600, each: { group in
      let bots = group.bots.filter(\.isOnRoad)
      for i in bots.indices {
        lanesInRange = lanesInRange && GroupRide.laneRange.contains(bots[i].lane)
        for j in bots.indices where j > i {
          if abs(bots[i].distance - bots[j].distance) < Drafting.bikeLengthM - 0.2, abs(bots[i].lane - bots[j].lane) < 0.35 {
            overlaps += 1
          }
        }
      }
    }) { 220 + $0 * 1500 }
    #expect(overlaps == 0)
    #expect(lanesInRange)
  }

  @Test func theRiderListRunsFrontToBackWithYouInIt() throws {
    let route = try #require(RouteLibrary.route(id: "polder-loop"))
    var rig = Rig(route: route)
    rig.ride(seconds: 90) { _ in 220 }
    let list = rig.group.standings()
    #expect(list.count == 8)
    #expect(list.filter(\.isYou).count == 1)
    #expect(zip(list, list.dropFirst()).allSatisfy { $0.gapSeconds >= $1.gapSeconds })
    let you = try #require(list.first { $0.isYou })
    #expect(you.gapSeconds == 0)
    #expect(list.allSatisfy { $0.isYou || ($0.wattsPerKg > 0 && $0.wattsPerKg < 8) })
  }

  @Test func anOpenRoadStartsTheGroupOnTheRoad() {
    let group = GroupRide(yourKg: 70, yourFTP: 250, at: 0, isLoop: false)
    #expect(group.riders.allSatisfy { $0.distance >= 0 })
  }
}
