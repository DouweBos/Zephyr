import Foundation
import Testing
@testable import ZephyrKit

/// A ride says what it reaches of the server's snapshot, once each; the snapshot holds every threshold, so nothing here
/// knows a level curve, an unlock or a badge distance.
struct RideProgressSnapshotTests {
  /// 990 XP, 10 short of level 2 (the Sash kit), with Polder Ring and Ventoux's summit unearned and 48 m to an Everest.
  func snapshot(minutesLeft: Int = 300, day: String = "2027-01-04") -> RideProgressSnapshot {
    RideProgressSnapshot(
      day: day, xp: 990, xpPerMinute: 10, dailyMinutesCap: 300, minutesLeftToday: minutesLeft,
      levels: [.init(number: 2, xp: 1000, unlock: EarnedItem(title: "Sash kit", symbol: "tshirt.fill")), .init(number: 3, xp: 2500)],
      routes: [.init(id: "polder-ring", name: "Polder Ring", badgeM: 9900, earned: false),
               .init(id: "dune-loop", name: "Dune Loop", badgeM: 23_760, earned: true)],
      climbs: [.init(segmentID: "ventoux-bedoin", name: "Mont Ventoux", earned: false)],
      everest: .init(count: 0, nextInM: 48, everyM: 8848))
  }

  @Test func aLevelIsSaidOnceTheTimeRiddenReachesIt() {
    var announcer = RideProgressAnnouncer(snapshot: snapshot(), routeID: nil, today: "2027-01-04")
    #expect(announcer.update(seconds: 30, riddenM: 200, climbedM: 0, segmentIDs: []).isEmpty)
    let lines = announcer.update(seconds: 61, riddenM: 400, climbedM: 0, segmentIDs: [])
    #expect(lines == [RideAnnouncement(kind: .levelUp, message: "Level 2: Sash kit unlocked", level: 2, unlock: "Sash kit")])
    #expect(announcer.update(seconds: 62, riddenM: 410, climbedM: 0, segmentIDs: []).isEmpty, "said once")
    #expect(announcer.update(seconds: 151 * 60, riddenM: 50_000, climbedM: 0, segmentIDs: []).map(\.message) == ["Level 3"])
  }

  @Test func aRiderSetMinutesShortOfALevelReachesItAfterThatLongRiding() {
    let near = snapshot().minutesShortOfNextLevel(3)
    #expect(near.xp == 970)
    var announcer = RideProgressAnnouncer(snapshot: near, routeID: nil, today: "2027-01-04")
    #expect(announcer.update(seconds: 150, riddenM: 1000, climbedM: 0, segmentIDs: []).isEmpty)
    #expect(announcer.update(seconds: 180, riddenM: 1200, climbedM: 0, segmentIDs: []).map(\.kind) == [.levelUp])
  }

  @Test func theDailyCapHoldsDuringTheRide() {
    var capped = RideProgressAnnouncer(snapshot: snapshot(minutesLeft: 0), routeID: nil, today: "2027-01-04")
    #expect(capped.update(seconds: 3600, riddenM: 30_000, climbedM: 0, segmentIDs: []).isEmpty)
    // A snapshot from yesterday leaves today's minutes whole.
    var fresh = RideProgressAnnouncer(snapshot: snapshot(minutesLeft: 0, day: "2027-01-03"), routeID: nil, today: "2027-01-04")
    #expect(fresh.update(seconds: 120, riddenM: 900, climbedM: 0, segmentIDs: []).map(\.kind) == [.levelUp])
  }

  @Test func aRouteBadgeSummitAndEverestAreSaidWhenEarned() {
    var announcer = RideProgressAnnouncer(snapshot: snapshot(minutesLeft: 0), routeID: "polder-ring", today: "2027-01-04")
    #expect(announcer.update(seconds: 60, riddenM: 5000, climbedM: 20, segmentIDs: []).isEmpty)
    let lines = announcer.update(seconds: 120, riddenM: 9950, climbedM: 60, segmentIDs: ["ventoux-bedoin"])
    #expect(lines.map(\.message) == ["Route badge: Polder Ring", "Summit: Mont Ventoux", "Everest climbed"])
    #expect(lines.allSatisfy { $0.kind == .badge })
    #expect(announcer.update(seconds: 180, riddenM: 20_000, climbedM: 90, segmentIDs: ["ventoux-bedoin"]).isEmpty)
    var earned = RideProgressAnnouncer(snapshot: snapshot(minutesLeft: 0), routeID: "dune-loop", today: "2027-01-04")
    #expect(earned.update(seconds: 60, riddenM: 30_000, climbedM: 0, segmentIDs: []).isEmpty, "a badge already earned isn't said")
  }

  @Test func theServersAnswerDecodes() throws {
    let json = """
      {"awards":[],"level":{"number":2,"xp":1590,"startXP":1000,"nextXP":2500},"achievements":[],"routeBadges":[],
       "streak":0,"bestStreak":0,
       "garage":{"unlocked":1,"total":19,"locked":[{"key":"paint.yellow","level":3},{"key":"tanWalls","level":10}],
                 "next":{"level":3,"title":"Yellow paint","symbol":"paintpalette.fill"}},
       "ride":{"day":"2027-01-04","xp":1590,"xpPerMinute":10,"dailyMinutesCap":300,"minutesLeftToday":240,
               "levels":[{"number":3,"xp":2500,"unlock":{"title":"Yellow paint","symbol":"paintpalette.fill"}},{"number":4,"xp":4500}],
               "routes":[],"climbs":[],"everest":{"count":0,"nextInM":848,"everyM":8848}}}
      """
    let progression = try JSONDecoder.zephyr.decode(Progression.self, from: Data(json.utf8))
    #expect(progression.garage.lockedUntil(.paint(.yellow)) == 3)
    #expect(progression.garage.lockedUntil(.tanWalls) == 10)
    #expect(progression.garage.isUnlocked(.paint(.white)))
    #expect(progression.ride.levels.map(\.number) == [3, 4])
    #expect(RideProgressSnapshot.day(of: Date(timeIntervalSince1970: 1_798_700_000), in: Calendar(identifier: .gregorian).utc) == "2026-12-31")
  }
}

private extension Calendar {
  var utc: Calendar {
    var c = self
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
  }
}
