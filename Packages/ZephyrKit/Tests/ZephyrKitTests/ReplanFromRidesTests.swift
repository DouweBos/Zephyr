import Foundation
import Testing
@testable import ZephyrKit

/// How a ride that carries its planned session moves the week: the session it was ridden for, and what happens when it
/// strays from the plan.
struct ReplanFromRidesTests {
  init() { TestCatalog.load() }

  let calendar = Calendar.training
  var monday: Date { calendar.startOfWeek(for: Date(timeIntervalSince1970: 1_767_000_000)) }

  private func buildWeek() -> TrainingWeek {
    WeekPlanner.plan(weekStart: monday, position: .init(cycle: 1, weekInCycle: 3, phase: .build), targetTSS: 500, profile: Fixtures.athlete)
  }

  private func ride(for session: PlannedSession, on day: Date, minutes: Int, tss: Double) -> Activity {
    Activity(id: "z", source: .zephyr, name: "Zephyr Ride", sport: .virtualRide, startDate: day.addingTimeInterval(18 * 3600),
             durationSec: minutes * 60, tss: tss, plannedSessionID: session.id)
  }

  @Test func aRideCompletesTheSessionItWasRiddenForOnAnyDay() throws {
    let week = buildWeek()
    let rides = week.sessions.filter { $0.kind.isRide }.sorted { $0.date < $1.date }
    let today = try #require(rides.first), later = try #require(rides.last { !calendar.isDate($0.date, inSameDayAs: today.date) })
    let activity = ride(for: later, on: today.date, minutes: later.durationMinutes, tss: later.plannedTSS)
    let (replanned, _) = Replanner.replan(week: week, activities: [activity], today: today.date.addingTimeInterval(20 * 3600),
                                          profile: Fixtures.athlete)
    #expect(replanned.sessions.first { $0.id == later.id }?.activityID == "z")
    #expect(replanned.sessions.first { $0.id == today.id }?.status != .completed)
  }

  @Test func aPlannedRideRiddenMuchHarderEasesTomorrow() throws {
    let week = buildWeek()
    // A quality session with an easy ride the day before it.
    let pairs = week.sessions.filter(\.isKey).compactMap { key -> (PlannedSession, PlannedSession)? in
      let before = calendar.date(byAdding: .day, value: -1, to: key.date)!
      return week.sessions.first { $0.kind.isRide && !$0.isKey && calendar.isDate($0.date, inSameDayAs: before) }.map { (key, $0) }
    }
    let (key, easy) = try #require(pairs.first)
    let dayBefore = easy.date
    // An easy hour ridden as a hard 90 minutes.
    let activity = ride(for: easy, on: dayBefore, minutes: 90, tss: max(110, easy.plannedTSS * 2))
    let (replanned, changes) = Replanner.replan(week: week, activities: [activity], today: dayBefore.addingTimeInterval(20 * 3600),
                                                profile: Fixtures.athlete)
    #expect(replanned.sessions.first { $0.id == easy.id }?.status == .completed)
    #expect(replanned.sessions.first { $0.id == key.id }?.isKey == false)
    #expect(changes.contains { $0.message.contains("hard ride") })
  }

  @Test func aRideAsPlannedChangesNothingElse() throws {
    let week = buildWeek()
    let key = try #require(week.sessions.filter(\.isKey).min { $0.date < $1.date })
    let activity = ride(for: key, on: key.date, minutes: key.durationMinutes, tss: key.plannedTSS)
    let (replanned, changes) = Replanner.replan(week: week, activities: [activity], today: key.date.addingTimeInterval(20 * 3600),
                                                profile: Fixtures.athlete)
    #expect(changes.isEmpty)
    #expect(replanned.sessions.count == week.sessions.count)
  }

  @Test func aQualitySessionCutShortIsRiddenAgainLaterOnce() throws {
    let week = buildWeek()
    let key = try #require(week.sessions.filter(\.isKey).min { $0.date < $1.date })
    let activity = ride(for: key, on: key.date, minutes: 15, tss: key.plannedTSS * 0.25)
    let today = key.date.addingTimeInterval(20 * 3600)
    let (replanned, changes) = Replanner.replan(week: week, activities: [activity], today: today, profile: Fixtures.athlete)
    #expect(replanned.sessions.first { $0.id == key.id }?.status == .completed)
    let again = replanned.sessions.filter { $0.kind == key.kind && $0.status == .planned && $0.date > key.date }
    #expect(again.count == 1)
    #expect(changes.contains { $0.message.contains("cut short") })
    // Replanning again doesn't move it twice.
    let (twice, more) = Replanner.replan(week: replanned, activities: [activity], today: today, profile: Fixtures.athlete)
    #expect(twice.sessions.count == replanned.sessions.count)
    #expect(!more.contains { $0.message.contains("cut short") })
  }

  @Test func aWorkoutRiddenInsideALongerRideIsJudgedOnItsOwnPart() throws {
    let week = buildWeek()
    let key = try #require(week.sessions.filter(\.isKey).min { $0.date < $1.date })
    let today = key.date.addingTimeInterval(20 * 3600)
    // A full load overall, but the workout itself, started late in a free ride, was a quarter of the plan.
    var cut = ride(for: key, on: key.date, minutes: key.durationMinutes, tss: key.plannedTSS)
    cut.sessionTSS = key.plannedTSS * 0.25
    let (replanned, changes) = Replanner.replan(week: week, activities: [cut], today: today, profile: Fixtures.athlete)
    #expect(replanned.sessions.first { $0.id == key.id }?.status == .completed)
    #expect(changes.contains { $0.message.contains("cut short") })
    // Twice the load overall from a long free ride round a workout ridden as planned: the session is as planned.
    var asPlanned = ride(for: key, on: key.date, minutes: 150, tss: max(110, key.plannedTSS * 2))
    asPlanned.sessionTSS = key.plannedTSS
    let (_, none) = Replanner.replan(week: week, activities: [asPlanned], today: today, profile: Fixtures.athlete)
    #expect(!none.contains { $0.message.contains("hard ride") || $0.message.contains("cut short") })
  }

  @Test func theVerdictOnARideMatchesWhatTheWeekDoes() throws {
    let week = buildWeek()
    let key = try #require(week.sessions.filter(\.isKey).min { $0.date < $1.date })
    let easy = try #require(week.sessions.first { $0.kind.isRide && !$0.isKey })
    #expect(Replanner.verdict(ride(for: key, on: key.date, minutes: key.durationMinutes, tss: key.plannedTSS), for: key) == .asPlanned)
    #expect(Replanner.verdict(ride(for: key, on: key.date, minutes: 20, tss: key.plannedTSS * 0.3), for: key) == .cutShort)
    // An easy ride ridden short is just counted: only quality sessions come back.
    #expect(Replanner.verdict(ride(for: easy, on: easy.date, minutes: 20, tss: easy.plannedTSS * 0.3), for: easy) == .asPlanned)
    let hard = ride(for: easy, on: easy.date, minutes: 90, tss: max(110, easy.plannedTSS * 2))
    #expect(Replanner.verdict(hard, for: easy) == .overdone)
  }
}
