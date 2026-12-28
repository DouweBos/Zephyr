import Foundation
import Testing
@testable import ZephyrKit

/// Achievements, the plan streak and route badges: earned by training well, read from activities and the plan.
struct AchievementTests {
  init() { TestCatalog.load() }

  let base = ProgressionTests()
  var calendar: Calendar { base.calendar }
  let world = ProgressionWorld(
    routes: [.init(id: "polder-ring", name: "Polder Ring", lengthM: 10_000, isClassicClimb: false),
             .init(id: "ventoux-bedoin", name: "Mont Ventoux", lengthM: 40_000, isClassicClimb: true)],
    climbs: [.init(segmentID: "ventoux-bedoin", name: "Mont Ventoux")], segmentIDs: ["ventoux-bedoin", "harbour-sprint"])

  func week(_ offset: Int, _ sessions: [PlannedSession], cycle: Int = 1, weekInCycle: Int = 1) -> TrainingWeek {
    let start = calendar.date(byAdding: .day, value: 7 * offset, to: base.monday)!
    return TrainingWeek(start: start, phase: .base, cycle: cycle, weekInCycle: weekInCycle, targetTSS: 300, sessions: sessions)
  }

  func compute(_ activities: [Activity], _ weeks: [TrainingWeek], now: Date) -> Progression {
    Progression.compute(activities: activities, plan: TrainingPlan(anchor: base.monday, weeks: weeks), now: now, world: world)
  }

  func achievement(_ id: String, in progression: Progression) -> Achievement? { progression.achievements.first { $0.id == id } }

  @Test func aRestDayRestedKeepsTheStreakAndAHardRideBreaksIt() {
    // Rides planned Tuesday and Thursday, both done; every other day is rest.
    let rides = [base.ride("t", on: base.day(1), minutes: 60, tss: 50), base.ride("th", on: base.day(3), minutes: 60, tss: 50)]
    let sessions = [base.session("rec-60", on: 1, tss: 50, done: "t"), base.session("rec-60", on: 3, tss: 50, done: "th")]
    let rested = compute(rides, [week(0, sessions)], now: base.day(7, hour: 9))
    #expect(rested.streak == 7, "a whole week kept, rest days included")
    let easySpin = base.ride("spin", on: base.day(5), minutes: 40, tss: 20)
    #expect(compute(rides + [easySpin], [week(0, sessions)], now: base.day(7, hour: 9)).streak == 7, "an easy spin still rests")
    let hard = base.ride("hard", on: base.day(5), minutes: 120, tss: 140)
    #expect(compute(rides + [hard], [week(0, sessions)], now: base.day(7, hour: 9)).streak == 1, "Saturday's hard ride broke it")
  }

  @Test func aMissedSessionBreaksTheStreakAndRidingEveryDayDoesNotBuildOne() {
    var missed = base.session("rec-60", on: 2, tss: 50)
    missed.status = .missed
    let progression = compute([], [week(0, [missed])], now: base.day(7, hour: 9))
    #expect(progression.streak == 4)
    // Hard rides every day with nothing planned: every rest day is broken.
    let daily = (0..<7).map { base.ride("d\($0)", on: base.day($0), minutes: 120, tss: 140) }
    #expect(compute(daily, [week(0, [])], now: base.day(7, hour: 9)).bestStreak == 0)
  }

  @Test func aStreakMilestoneIsEarnedOnTheDayItsReached() {
    let weeks = [week(0, []), week(1, [])]
    let progression = compute([], weeks, now: base.day(14, hour: 9))
    let streak = achievement("streak", in: progression)
    #expect(streak?.earned.first.map { calendar.isDate($0, inSameDayAs: base.day(6)) } == true)
    #expect(streak?.count == 2, "the 7 and 14 day tiers")
    #expect(streak?.title == "14 days on plan")
    #expect(streak?.progressLabel == "Best 14, next tier 30")
  }

  @Test func aPerfectWeekNeedsEverySessionDoneAndNoneOverdone() {
    let ride = base.ride("a", on: base.day(1), minutes: 60, tss: 52)
    let done = [base.session("rec-60", on: 1, tss: 50, done: "a")]
    #expect(achievement("perfect-week", in: compute([ride], [week(0, done)], now: base.day(8)))?.count == 1)
    #expect(achievement("perfect-week", in: compute([ride], [week(0, done)], now: base.day(5)))?.count == 0, "not until it's over")
    let hammered = base.ride("a", on: base.day(1), minutes: 60, tss: 95)
    #expect(achievement("perfect-week", in: compute([hammered], [week(0, done)], now: base.day(8)))?.count == 0)
    let open = done + [base.session("rec-60", on: 4, tss: 50)]
    #expect(achievement("perfect-week", in: compute([ride], [week(0, open)], now: base.day(8)))?.count == 0)
  }

  @Test func aBlockCountsOnceItsOverWithEightyPercentDone() {
    var rides: [Activity] = []
    let weeks = (0..<4).map { index in
      let sessions = (0..<5).map { n -> PlannedSession in
        let id = "w\(index)s\(n)"
        let doneIt = !(index == 3 && n >= 1) // 16 of 20 done
        if doneIt { rides.append(base.ride(id, on: base.day(index * 7 + n), minutes: 60, tss: 50)) }
        return base.session("rec-60", on: index * 7 + n, tss: 50, done: doneIt ? id : nil)
      }
      return week(index, sessions, weekInCycle: index + 1)
    }
    #expect(achievement("block-complete", in: compute(rides, weeks, now: base.day(28, hour: 9)))?.count == 1)
    #expect(achievement("block-complete", in: compute(rides, weeks, now: base.day(26)))?.count == 0)
    #expect(achievement("block-complete", in: compute(Array(rides.dropLast()), Array(weeks.dropLast()) + [week(3, [], weekInCycle: 4)],
                                                      now: base.day(28, hour: 9)))?.count == 1)
  }

  @Test func aTestAboveTheEstimateRaisesFTP() throws {
    let test = try #require(WorkoutLibrary.templates(in: .test).first { $0.test == .ftp20 })
    var before = base.ride("before", on: base.day(0), minutes: 60, tss: 60)
    before.meanMax = [180: 320, 300: 300, 600: 280, 1200: 260]
    var ride = base.ride("test", on: base.day(2), minutes: 60, tss: 70)
    ride.meanMax = [1200: 300]
    let session = base.session(test.id, on: 2, tss: 70, done: "test")
    let raised = compute([before, ride], [week(0, [session])], now: base.day(3))
    #expect(achievement("ftp-up", in: raised)?.count == 1)
    ride.meanMax = [1200: 250]
    #expect(achievement("ftp-up", in: compute([before, ride], [week(0, [session])], now: base.day(3)))?.count == 0, "within noise")
  }

  @Test func aTestRiddenFromTheLibraryRaisesFTPToo() throws {
    let test = try #require(WorkoutLibrary.templates(in: .test).first { $0.test == .ftp20 })
    var before = base.ride("before", on: base.day(0), minutes: 60, tss: 60)
    before.meanMax = [180: 320, 300: 300, 600: 280, 1200: 260]
    var ride = base.ride("test", on: base.day(2), minutes: 60, tss: 70)
    ride.meanMax = [1200: 300]
    #expect(achievement("ftp-up", in: compute([before, ride], [], now: base.day(3)))?.count == 0, "not known as a test")
    ride.workoutID = test.id
    #expect(achievement("ftp-up", in: compute([before, ride], [], now: base.day(3)))?.count == 1)
    ride.workoutID = "vo2-5x4"
    #expect(achievement("ftp-up", in: compute([before, ride], [], now: base.day(3)))?.count == 0, "a hard ride isn't a test")
  }

  @Test func theFirstVO2SessionAtNinetyFivePercentEarnsItsBadge() {
    let good = base.ride("a", on: base.day(1), minutes: 60, tss: 80, compliance: 0.96)
    let vo2 = base.session("vo2-5x4", on: 1, tss: 80, done: "a", key: true)
    #expect(achievement("vo2-nailed", in: compute([good], [week(0, [vo2])], now: base.day(2)))?.isEarned == true)
    let poor = base.ride("a", on: base.day(1), minutes: 60, tss: 80, compliance: 0.9)
    #expect(achievement("vo2-nailed", in: compute([poor], [week(0, [vo2])], now: base.day(2)))?.isEarned == false)
  }

  @Test func recoveryRidesCountTowardEasyMeansEasyOnlyWhenEasy() {
    let rides = (0..<5).map { base.ride("r\($0)", on: base.day($0), minutes: 45, tss: $0 == 4 ? 60 : 30) }
    let sessions = (0..<5).map { base.session("rec-45", on: $0, tss: 30, done: "r\($0)") }
    let progression = compute(rides, [week(0, sessions)], now: base.day(6))
    #expect(achievement("easy-means-easy", in: progression)?.progressLabel == "4 of 5")
    #expect(achievement("easy-means-easy", in: progression)?.isEarned == false)
  }

  @Test func everestCountsEveryRidesClimbing() {
    let rides = (0..<10).map { index -> Activity in
      var ride = base.ride("c\(index)", on: base.day(index), minutes: 120, tss: 100)
      ride.elevationM = 1000
      return ride
    }
    let everest = achievement("everest", in: compute(rides, [], now: base.day(11)))
    #expect(everest?.count == 1)
    #expect(everest?.earned.first.map { calendar.isDate($0, inSameDayAs: base.day(8)) } == true)
    #expect(everest?.progressLabel == "\(1152.formatted()) of \(8848.formatted()) m")
  }

  @Test func aRouteBadgeNeedsAFullLapOfItsRoute() {
    var short = base.ride("a", on: base.day(0), minutes: 20, tss: 15)
    short.routeID = "polder-ring"
    short.distanceM = 6000
    var lap = base.ride("b", on: base.day(1), minutes: 25, tss: 20)
    lap.routeID = "polder-ring"
    lap.distanceM = 10_050
    #expect(compute([short], [], now: base.day(2)).badge(for: "polder-ring")?.isEarned == false)
    let progression = compute([short, lap], [], now: base.day(2))
    #expect(progression.badge(for: "polder-ring")?.completions.count == 1)
    #expect(achievement("all-of-aeolia", in: progression)?.isEarned == true, "the one loop in this world")
  }

  @Test func summitsAndSegmentsComeFromSegmentEfforts() {
    var ride = base.ride("a", on: base.day(0), minutes: 120, tss: 120)
    ride.segmentEfforts = [SegmentEffort(segmentID: "ventoux-bedoin", name: "Mont Ventoux", kind: .climb, lengthM: 21_000,
                                         seconds: 5400, startSec: 600, avgPower: 240, erg: false, splits: [])]
    let progression = compute([ride], [], now: base.day(1))
    #expect(achievement("summit-ventoux-bedoin", in: progression)?.isEarned == true)
    #expect(achievement("segment-hunter", in: progression)?.progressLabel == "1 of 2")
  }

  func event(_ id: String, on offset: Int, kind: RideEvent.Kind = .race, place: Int? = nil, categoryPlace: Int? = nil,
             jerseys: [EventResult.Jersey]? = nil) -> Activity {
    var ride = base.ride(id, on: base.day(offset), minutes: 40, tss: 50)
    ride.eventResult = EventResult(eventID: id, kind: kind, name: "Harbour Crit City", place: place, fieldSize: 25,
                                   category: categoryPlace == nil ? nil : .c, categoryPlace: categoryPlace, categorySize: 18,
                                   jerseys: jerseys)
    return ride
  }

  @Test func racesFinishedPlacedAndInAJerseyEarnTheirEventBadges() {
    let rides = [event("dnf", on: 0), event("12th", on: 1, place: 12), event("cat", on: 2, place: 5, categoryPlace: 2),
                 event("win", on: 3, place: 1, jerseys: [.kom]), event("group", on: 4, kind: .groupRide)]
    let progression = compute(rides, [], now: base.day(5))
    // A race you didn't finish isn't a race finished; a group ride isn't a race.
    #expect(achievement("first-race", in: progression)?.earned.map { calendar.isDate($0, inSameDayAs: base.day(1)) } == [true])
    // Second in your category is a podium, and an overall win counts for both.
    #expect(achievement("podium", in: progression)?.count == 2)
    #expect(achievement("race-win", in: progression)?.count == 1)
    #expect(achievement("points-jersey", in: progression)?.count == 1)
    #expect(achievement("regular", in: progression)?.progressLabel == "5 of 10")
    let regular = (0..<10).map { event("e\($0)", on: $0, kind: .groupWorkout) }
    let ten = achievement("regular", in: compute(regular, [], now: base.day(11)))
    #expect(ten?.earned.map { calendar.isDate($0, inSameDayAs: base.day(9)) } == [true])
  }

  @Test func aRideMomentShowsItsXPLevelUpUnlocksAndBadges() {
    var history = (0..<2).map { base.ride("h\($0)", on: base.day($0), minutes: 120, tss: 90) }
    history[0].elevationM = 0
    let before = compute(history, [], now: base.day(3))
    var ride = base.ride("new", on: base.day(3), minutes: 60, tss: 50)
    ride.routeID = "polder-ring"
    ride.distanceM = 10_000
    let after = compute(history + [ride], [], now: base.day(3, hour: 20))
    let moment = after.moment(since: before, activityID: "new")
    #expect(moment.xp == 600)
    #expect(moment.leveledUp && moment.level.number == 3)
    #expect(moment.unlocks.map(\.title) == ["Yellow paint"])
    #expect(moment.routeBadges.map(\.title) == ["Polder Ring"])
    #expect(moment.achievements.map(\.title).contains("All of Aeolia"))
  }
}
