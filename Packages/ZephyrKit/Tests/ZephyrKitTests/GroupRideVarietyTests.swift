import Foundation
import Testing
@testable import ZephyrKit

/// The group scaled to you, varied by seed, coming and going, attacking in free rides, and its pace partner.
struct GroupRideVarietyTests {
  init() { TestCatalog.load() }

  /// You ride `watts(grade)` through your own physics with the draft the group gives you.
  struct Rig {
    var group: GroupRide
    let route: Route
    var distance: Double
    var speed = 0.0
    let physics: RidePhysics

    init(route: Route, at distance: Double = 0, seed: UInt64 = 7, kg: Double = 72, ftp: Double = 260, partner: PacePartner? = nil) {
      self.route = route
      self.distance = distance
      physics = RidePhysics(riderKg: kg)
      group = GroupRide(seed: seed, yourKg: kg, yourFTP: ftp, at: distance, isLoop: route.isLoop, partner: partner)
    }

    mutating func ride(seconds: Double, dt: Double = 0.05, each: (GroupRide) -> Void = { _ in }, watts: (Double) -> Double) {
      for _ in 0..<Int(seconds / dt) {
        let grade = route.smoothedGrade(at: distance)
        let power = watts(grade)
        group.step(route: route, distance: distance, speed: speed, power: power, dt: dt)
        speed = physics.advance(speed: speed, power: power, grade: grade, draft: group.you.draft, dt: dt)
        distance += speed * dt
        each(group)
      }
    }

    var onRoad: [GroupRider] { group.bots.filter(\.isOnRoad) }
  }

  @Test func theGroupIsDrawnRoundYourStrength() {
    for (kg, ftp) in [(70.0, 400.0), (78.0, 150.0), (60.0, 240.0)] {
      let group = GroupRide(seed: 3, yourKg: kg, yourFTP: ftp, at: 0)
      let yours = ftp / kg
      let shares = group.bots.filter { $0.role == .group }.map { $0.ftp / $0.kg / yours }.sorted()
      #expect(shares.contains { $0 > 1.05 } && shares.contains { $0 < 0.95 })
      #expect(abs(shares[shares.count / 2] - 1) < 0.15)
    }
  }

  @Test func groupsVaryBySeed() {
    let groups = (1...20).map { GroupRide(seed: UInt64($0), yourKg: 72, yourFTP: 260, at: 0) }
    let sizes = Set(groups.map { $0.bots.filter { $0.role == .group && $0.isOnRoad }.count })
    #expect(sizes.count >= 3)
    #expect(groups.allSatisfy { $0.bots.count <= GroupRide.maxBots })
    #expect(groups.allSatisfy { $0.bots.contains { $0.role == .solo } })
    #expect(Set(groups.map { $0.bots.map(\.name) }).count == groups.count)
  }

  @Test func ridersJoinAndLeaveAtJunctions() throws {
    let route = try #require(RouteLibrary.route(id: "polder-loop"))
    #expect(!route.junctionsM.isEmpty)
    var joined = 0, left = 0
    for seed in UInt64(1)...6 {
      var rig = Rig(route: route, seed: seed)
      var was = rig.group.bots.map(\.isOnRoad)
      rig.ride(seconds: 2000, dt: 0.1, each: { group in
        let now = group.bots.map(\.isOnRoad)
        for (k, bot) in group.bots.enumerated() where now[k] != was[k] {
          if now[k] { joined += 1 } else { left += 1 }
          // At a junction either way.
          let into = bot.distance.truncatingRemainder(dividingBy: route.lengthM)
          #expect(route.junctionsM.contains { abs($0 - into) < 25 } || abs(into - route.lengthM) < 25 || into < 25)
        }
        was = now
      }) { _ in 210 }
    }
    #expect(joined >= 3)
    #expect(left >= 1)
  }

  @Test func soloRidersPassAndGetPassed() throws {
    let route = try #require(RouteLibrary.route(id: "polder-loop"))
    var rig = Rig(route: route)
    let solos = rig.group.bots.filter { $0.role == .solo }
    let before = Dictionary(uniqueKeysWithValues: solos.map { ($0.id, $0.distance - rig.distance) })
    rig.ride(seconds: 1500, dt: 0.1) { _ in 200 }
    let swapped = rig.group.bots.filter { $0.role == .solo }.filter { (before[$0.id] ?? 0).sign != ($0.distance - rig.distance).sign }
    #expect(!swapped.isEmpty)
  }

  @Test func strongRidersAttackClimbsInFreeRidesButNotInWorkouts() throws {
    let route = try #require(RouteLibrary.route(id: "col-du-vent"))
    let climb = try #require(route.climbs.max { $0.lengthM < $1.lengthM })
    func attacks(workout: Bool) -> Int {
      var count = 0
      for seed in UInt64(1)...6 {
        var rig = Rig(route: route, at: climb.startM, seed: seed, ftp: 230)
        rig.group.ridesYourWorkout = workout
        rig.ride(seconds: 900, dt: 0.1, each: { group in
          count += group.bots.filter { if case .attack = $0.move { true } else { false } }.isEmpty ? 0 : 1
        }) { _ in 210 }
      }
      return count
    }
    #expect(attacks(workout: false) > 0)
    #expect(attacks(workout: true) == 0)
  }

  @Test func aBreakawayGoesUpTheRoadAndSprintsGoForTheLine() throws {
    let route = try #require(RouteLibrary.route(id: "polder-loop"))
    var rig = Rig(route: route)
    var furthest = 0.0, sprinted = Set<Int>()
    rig.ride(seconds: 1200, dt: 0.1, each: { group in
      for bot in group.bots where bot.isOnRoad {
        if case .breakaway = bot.move { furthest = max(furthest, bot.distance - group.you.distance) }
        if case .sprint = bot.move { sprinted.insert(bot.id) }
      }
    }) { _ in 200 }
    #expect(furthest > 30)
    #expect(!sprinted.isEmpty || !route.segments.contains { $0.segment.kind == .sprint })
  }

  @Test func twoAbreastOnTheRoadSingleFileOnGravelAndBoardwalks() throws {
    let route = try #require(RouteLibrary.route(id: "pinewood-gravel"))
    let gravel = try #require(route.surfaces.first { $0.surface == .gravel && $0.lengthM > 800 })
    #expect(GroupRide.band(route: route, at: 100).abreast == 2)
    #expect(GroupRide.band(route: route, at: gravel.startM + 300).abreast == 1)
    // Lookahead: the band narrows before the track does.
    #expect(GroupRide.band(route: route, at: gravel.startM - 20, ahead: 30).abreast == 1)
    let polder = try #require(RouteLibrary.route(id: "polder-classic"))
    let boards = try #require(polder.surfaces.first { $0.surface == .boardwalk })
    var rig = Rig(route: polder, at: boards.startM - 1500)
    var abreast = (wide: 0, all: 0), file = (single: 0, all: 0)
    rig.ride(seconds: 260, dt: 0.05, each: { group in
      let near = group.riders.filter { $0.isOnRoad && $0.role == .group && abs($0.distance - group.you.distance) < 15 && !$0.isAway }
      let lanes = near.map { $0.lane - polder.laneShift(at: $0.distance) }
      let spread = (lanes.max() ?? 0) - (lanes.min() ?? 0)
      if group.you.distance > boards.startM - 900, group.you.distance < boards.startM - 300 {
        abreast.all += 1
        if spread > 0.7 { abreast.wide += 1 }
      }
      // A couple of hundred metres on, the group has filed in; only someone moving up the line rides out beside it.
      if group.you.distance > boards.startM + 250, group.you.distance < boards.endM - 60 {
        file.all += 1
        if spread < 0.45 { file.single += 1 }
      }
    }) { _ in 200 }
    #expect(abreast.all > 0 && Double(abreast.wide) > Double(abreast.all) * 0.6, "\(abreast)")
    #expect(file.all > 0 && Double(file.single) > Double(file.all) * 0.7, "\(file)")
  }

  @Test func laneChangesAreGentleAndThePackDoesntSurge() throws {
    let route = try #require(RouteLibrary.route(id: "polder-loop"))
    var rig = Rig(route: route)
    rig.ride(seconds: 60) { _ in 200 }
    var last = rig.group.riders, fastest = 0.0, surges = 0
    rig.ride(seconds: 120, dt: 0.05, each: { group in
      for (now, then) in zip(group.riders, last) where now.isOnRoad && then.isOnRoad && !now.isYou {
        fastest = max(fastest, abs(now.lane - then.lane) / 0.05)
        // Riding steadily in the group nobody's speed jumps by over 1 m/s² against yours.
        if now.role == .group, abs(now.distance - group.you.distance) < 20, !now.isAway,
           abs((now.speed - then.speed) - (group.you.speed - last[0].speed)) / 0.05 > 1.0 { surges += 1 }
      }
      last = group.riders
    }) { _ in 200 }
    #expect(fastest <= GroupRide.maxLaneSpeed * 1.5 + 0.01)
    #expect(surges < 20)
  }

  @Test func ridersCoastDownDescents() throws {
    let route = try #require(RouteLibrary.route(id: "col-du-vent"))
    let climb = try #require(route.climbs.max { $0.lengthM < $1.lengthM })
    var rig = Rig(route: route, at: climb.endM + 200)
    var coasting = 0, riding = 0
    rig.ride(seconds: 240, dt: 0.1, each: { group in
      guard route.smoothedGrade(at: group.you.distance) < -0.04 else { return }
      for bot in group.bots where bot.isOnRoad && bot.role == .group && abs(bot.distance - group.you.distance) < 30 {
        if bot.cadence == 0 { coasting += 1 } else { riding += 1 }
      }
    }) { $0 < -0.03 ? 0 : 200 }
    #expect(coasting > riding)
  }

  @Test func reserveComesBackFasterTheEasierTheyRide() {
    // Skiba's time constant: 862 s at FTP, 517 s 100 W under it.
    #expect(abs(GroupRide.recoveryTau(below: 0) - 862) < 1)
    #expect(abs(GroupRide.recoveryTau(below: 100) - 517) < 1)
    var easy = 6000.0, steady = 6000.0
    for _ in 0..<1200 {
      easy = GroupRide.reserve(easy, power: 120, ftp: 260, dt: 0.05)
      steady = GroupRide.reserve(steady, power: 230, ftp: 260, dt: 0.05)
    }
    #expect(easy > steady + 200)
    #expect(GroupRide.reserve(6000, power: 360, ftp: 260, dt: 1) == 5900)
  }
}
