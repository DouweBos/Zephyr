import Foundation
import Testing
@testable import ZephyrKit

/// Sick, injured or travelling: the plan pauses, readiness leaves those days out, and the rider eases back in.
struct PlanBreakTests {
  init() { TestCatalog.load() }

  let calendar = Calendar.training
  var monday: Date { calendar.startOfWeek(for: Date(timeIntervalSince1970: 1_767_000_000)) }
  func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: monday)! }

  func buildWeek(_ profile: AthleteProfile = Fixtures.athlete, start: Date? = nil) -> TrainingWeek {
    WeekPlanner.plan(weekStart: start ?? monday, position: .init(cycle: 1, weekInCycle: 3, phase: .build), targetTSS: 500,
                     profile: profile)
  }

  @Test func aSickCheckInPausesThePlanAsSkippedNotMissed() {
    var profile = Fixtures.athlete
    profile.startBreak(.sick, on: day(2).addingTimeInterval(9 * 3600))
    let week = buildWeek()
    let (paused, changes) = Replanner.replan(week: week, activities: [], today: day(4).addingTimeInterval(9 * 3600), profile: profile)
    for session in paused.sessions where session.date >= day(2) {
      #expect(session.status == .skipped, "\(session.date)")
      #expect(session.note == "Paused while you're sick")
    }
    #expect(!paused.sessions.contains { $0.status == .missed && $0.date >= day(2) })
    #expect(!paused.sessions.contains { $0.status == .planned && $0.date >= day(2) }, "nothing moves into the break")
    #expect(changes.contains { $0.message == "Your plan is paused while you're sick." })
    // Before the break, a missed session is still missed.
    #expect(paused.sessions.filter { $0.date < day(2) && $0.kind.isRide }.allSatisfy { $0.status == .missed })
  }

  @Test func breaksStartEndAndForgetTheirDays() {
    var profile = Fixtures.athlete
    profile.startBreak(.injured, on: day(1))
    profile.startBreak(.travelling, on: day(2))
    #expect(profile.breaks?.count == 1 && profile.ongoingBreak?.reason == .travelling, "one break, its reason updated")
    #expect(profile.breakDays(through: day(3)) == Set([1, 2, 3].map { ISO8601.day(day($0)) }))
    profile.endBreak(on: day(5))
    #expect(profile.ongoingBreak == nil)
    #expect(profile.breakDays(through: day(10)).count == 4)
    #expect(profile.activeBreak(on: day(4)) != nil && profile.activeBreak(on: day(5)) == nil)
    // A break ended the day it started was a slip: it's gone.
    profile.startBreak(.sick, on: day(6))
    profile.endBreak(on: day(6).addingTimeInterval(3600))
    #expect(profile.breaks?.count == 1)
    // Ended breaks are forgotten after six weeks.
    profile.startBreak(.sick, on: day(60))
    #expect(profile.breaks?.count == 1 && profile.ongoingBreak != nil)
  }

  @Test func theReturnRampStartsLowerAndGrowsWithTheTimeOff() throws {
    let short = ReturnRamp(start: monday, daysOff: 4), long = ReturnRamp(start: monday, daysOff: 20)
    #expect(try #require(short.share(on: monday)) > (try #require(long.share(on: monday))))
    #expect(short.length == 4 && long.length == 20)
    #expect(ReturnRamp(start: monday, daysOff: 40).length == ReturnRamp.maximumDays)
    #expect(short.share(on: day(4)) == nil, "back to normal once the ramp ends")
    #expect(try #require(long.share(on: day(10))) > (try #require(long.share(on: day(1)))), "it climbs")
    #expect(long.isEasy(day(9)) && !long.isEasy(day(10)), "the first half stays easy")
    // Two days off come back as planned.
    var profile = Fixtures.athlete
    profile.breaks = [PlanBreak(reason: .sick, start: day(-2), end: monday)]
    #expect(profile.returnRamp() == nil)
    profile.breaks = [PlanBreak(reason: .sick, start: day(-10), end: monday)]
    #expect(profile.returnRamp()?.daysOff == 10)
  }

  @Test func theWeekBackIsLighterWithNoHardDayEarlyAndNoTest() {
    var profile = Fixtures.athlete
    profile.breaks = [PlanBreak(reason: .sick, start: day(-10), end: monday)]
    let normal = buildWeek()
    let back = buildWeek(profile)
    #expect(back.targetTSS < normal.targetTSS * 0.9)
    #expect(back.sessions.filter(\.isKey).count <= 1)
    let ramp = profile.returnRamp()!
    #expect(!back.sessions.contains { $0.isKey && ramp.isEasy($0.date) })
    #expect(back.sessions.filter { ramp.share(on: $0.date) != nil }.allSatisfy { $0.note != nil })
    let tested = WeekPlanner.plan(weekStart: monday, position: .init(cycle: 3, weekInCycle: 1, phase: .base), targetTSS: 450,
                                  profile: profile, test: .ramp)
    #expect(!tested.sessions.contains { $0.note == "Fitness test" })
    // Once the ramp is over the week plans as usual.
    #expect(buildWeek(profile, start: day(21)).targetTSS == 500)
  }

  @Test func readinessLeavesMarkedDaysOutOfItsBaseline() throws {
    let now = monday.addingTimeInterval(8 * 3600)
    // A steady 60 ms baseline, except ten sick days in it at 30 ms.
    let sick = Set((10..<20).map { ISO8601.day(day(-$0)) })
    let samples = (0..<35).map { back -> HealthSample in
      let date = calendar.date(byAdding: .day, value: -back, to: now)!
      return HealthSample(date: date, value: (10..<20).contains(back) ? 30 : 60 + Double(back % 3))
    }
    let readings = HealthReadings(hrv: samples, restingHeartRate: [], sleep: [])
    let counted = try #require(HealthBaseline.assess(readings, on: now)[.hrv]?.marker)
    let excluded = try #require(HealthBaseline.assess(readings, on: now, excluding: sick)[.hrv]?.marker)
    #expect(excluded.normalLow > counted.normalLow, "the sick days no longer drag the normal range down")
    #expect(excluded.normalLow > 55)
  }

  @Test func aLongFreeRideAfterAPlannedSessionEasesTomorrowToo() throws {
    let week = buildWeek()
    let rides = week.sessions.filter { $0.kind.isRide && !$0.isKey }.sorted { $0.date < $1.date }
    let easy = try #require(rides.first { day in
      week.sessions.contains { $0.kind.isRide && calendar.isDate($0.date, inSameDayAs: day.date.addingTimeInterval(86_400)) }
    })
    // The planned ride as planned, then two more hours of free riding: 120 TSS of it.
    var activity = Activity(id: "z", source: .zephyr, name: "Zephyr Ride", sport: .virtualRide,
                            startDate: easy.date.addingTimeInterval(9 * 3600), durationSec: (easy.durationMinutes + 120) * 60,
                            tss: easy.plannedTSS + 120, plannedSessionID: easy.id)
    activity.sessionTSS = easy.plannedTSS
    let (replanned, changes) = Replanner.replan(week: week, activities: [activity], today: easy.date.addingTimeInterval(20 * 3600),
                                                profile: Fixtures.athlete)
    #expect(replanned.sessions.first { $0.id == easy.id }?.status == .completed)
    #expect(changes.contains { $0.message == "Tomorrow is easier after your long ride." })
    // A short easy spin after it doesn't.
    activity.durationSec = (easy.durationMinutes + 20) * 60
    activity.tss = easy.plannedTSS + 12
    let (_, none) = Replanner.replan(week: week, activities: [activity], today: easy.date.addingTimeInterval(20 * 3600),
                                     profile: Fixtures.athlete)
    #expect(!none.contains { $0.message.contains("long ride") })
  }
}
