import Foundation
import Testing
@testable import ZephyrKit

/// What a ride earns as it goes, said once each as a ride announcement.
struct RideProgressWatchTests {
  init() { TestCatalog.load() }

  let base = ProgressionTests()
  let world = AchievementTests().world

  func progression(minutes: Int, elevationM: Double = 0) -> Progression {
    var ride = base.ride("h", on: base.day(0), minutes: minutes, tss: 50)
    ride.elevationM = elevationM
    return Progression.compute(activities: [ride], plan: TrainingPlan(anchor: base.monday, weeks: []), now: base.day(1), world: world)
  }

  @Test func aLevelIsSaidOnceTheTimeRiddenReachesIt() {
    var watch = RideProgressWatch(progression: progression(minutes: 99), minutesToday: 0, routeID: nil, world: world)
    #expect(watch.update(seconds: 30, riddenM: 200, climbedM: 0, segmentIDs: []).isEmpty)
    let lines = watch.update(seconds: 61, riddenM: 400, climbedM: 0, segmentIDs: [])
    #expect(lines == [RideAnnouncement(kind: .levelUp, message: "Level 2: Sash kit unlocked", level: 2, unlock: "Sash kit")])
    #expect(watch.update(seconds: 62, riddenM: 410, climbedM: 0, segmentIDs: []).isEmpty, "said once")
  }

  @Test func aRiderSetMinutesShortOfALevelReachesItAfterThatLongRiding() {
    let near = progression(minutes: 400).minutesShortOfNextLevel(3)
    #expect(near.level.xpToNext == 30)
    var watch = RideProgressWatch(progression: near, minutesToday: 0, routeID: nil, world: world)
    #expect(watch.update(seconds: 150, riddenM: 1000, climbedM: 0, segmentIDs: []).isEmpty)
    #expect(watch.update(seconds: 180, riddenM: 1200, climbedM: 0, segmentIDs: []).map(\.kind) == [.levelUp])
  }

  @Test func theDailyCapHoldsDuringTheRide() {
    var watch = RideProgressWatch(progression: progression(minutes: 99), minutesToday: XPRules.dailyMinutesCap, routeID: nil, world: world)
    #expect(watch.update(seconds: 3600, riddenM: 30_000, climbedM: 0, segmentIDs: []).isEmpty)
  }

  @Test func aRouteBadgeSummitAndEverestAreSaidWhenEarned() {
    var watch = RideProgressWatch(progression: progression(minutes: 10, elevationM: 8800), minutesToday: 0, routeID: "polder-ring",
                                  world: world)
    #expect(watch.update(seconds: 60, riddenM: 5000, climbedM: 20, segmentIDs: []).isEmpty)
    let lines = watch.update(seconds: 120, riddenM: 9950, climbedM: 60, segmentIDs: ["ventoux-bedoin"])
    #expect(lines.map(\.message) == ["Route badge: Polder Ring", "Summit: Mont Ventoux", "Everest climbed"])
    #expect(lines.allSatisfy { $0.kind == .badge })
    #expect(watch.update(seconds: 180, riddenM: 20_000, climbedM: 90, segmentIDs: ["ventoux-bedoin"]).isEmpty)
  }

  @Test func progressLinesQueueBehindTheRaceAndNeverStack() {
    var announcer = RideAnnouncer()
    announcer.post(.init(kind: .badge, message: "Route badge: Polder Ring"), time: 0)
    announcer.post(.init(kind: .levelUp, message: "Level 2"), time: 0)
    announcer.advance(time: 0)
    #expect(announcer.current?.message == "Route badge: Polder Ring")
    announcer.advance(time: 3)
    #expect(announcer.current?.message == "Route badge: Polder Ring")
    announcer.advance(time: RideAnnouncer.showSeconds)
    #expect(announcer.current?.message == "Level 2")
  }

  @Test func aWorkoutDropsRaceLinesButKeepsProgress() {
    var announcer = RideAnnouncer()
    announcer.post(.init(kind: .kom, message: "KOM line in 400 m: Beacon Hill"), time: 0)
    announcer.post(.init(kind: .levelUp, message: "Level 2"), time: 0)
    announcer.advance(time: 0)
    #expect(announcer.current?.kind == .kom)
    announcer.quietRace(time: 1)
    #expect(announcer.current?.message == "Level 2")
  }

  @Test func aLevelUpHoldsLongerAndIsNeverDroppedWhileItWaits() {
    var announcer = RideAnnouncer()
    announcer.post(.init(kind: .attack, message: "Mara Kessel attacks"), time: 0)
    announcer.advance(time: 0)
    announcer.post(.init(kind: .levelUp, message: "Level 2", level: 2), time: 0)
    announcer.post(.init(kind: .caught, message: "The break is caught"), time: 0)
    // Long past the stale limit (a paused queue, say): the race line goes, the level-up still shows.
    announcer.advance(time: RideAnnouncer.staleSeconds + 1)
    #expect(announcer.current?.kind == .levelUp)
    announcer.advance(time: RideAnnouncer.staleSeconds + 1 + RideAnnouncer.showSeconds)
    #expect(announcer.current?.kind == .levelUp, "a level-up holds longer than a line")
    announcer.advance(time: RideAnnouncer.staleSeconds + 1 + RideAnnouncer.levelUpSeconds)
    #expect(announcer.current == nil)
  }
}
