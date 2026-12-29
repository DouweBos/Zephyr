import Foundation
import Testing
@testable import ZephyrKit

/// Skipping, moving and adding a session outside the weekly replan, within the week planner's rules.
struct PlanEditsTests {
  init() { TestCatalog.load() }

  let calendar = Calendar.training
  var monday: Date { calendar.startOfWeek(for: Date(timeIntervalSince1970: 1_767_000_000)) }

  private func week() -> TrainingWeek {
    WeekPlanner.plan(weekStart: monday, position: .init(cycle: 1, weekInCycle: 2, phase: .base), targetTSS: 450, profile: Fixtures.athlete)
  }

  private func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: monday)! }

  @Test func skippingKeepsTheSessionButTakesItsLoadOutOfTheWeek() throws {
    let week = week()
    let session = try #require(week.sessions.first { $0.kind.isRide })
    let skipped = try PlanEdits.skip(session.id, in: week, reason: "Away for work")
    #expect(skipped.sessions.first { $0.id == session.id }?.status == .skipped)
    #expect(skipped.sessions.first { $0.id == session.id }?.note == "Skipped: Away for work")
    #expect(abs(skipped.plannedTSS - (week.plannedTSS - session.plannedTSS)) < 0.01)
    #expect(throws: PlanEditError.self) { try PlanEdits.skip(session.id, in: skipped, reason: "") }
  }

  @Test func aMoveTradesPlacesAndRevertsLikeAWeatherMove() throws {
    let week = week()
    let easy = try #require(week.sessions.first { !$0.isKey && $0.kind.isRide && Weekday(date: $0.date) != .saturday })
    let target = try #require(week.days.first { day in
      !calendar.isDate(day, inSameDayAs: easy.date) && Fixtures.athlete.minutes(on: Weekday(date: day)) >= easy.durationMinutes
        && week.sessions(on: day).contains { $0.status == .planned }
    })
    let moved = try PlanEdits.move(easy.id, to: target, in: week, profile: Fixtures.athlete, today: monday, reason: "Asked")
    #expect(calendar.isDate(try #require(moved.sessions.first { $0.id == easy.id }).date, inSameDayAs: target))
    for other in week.sessions(on: target) where other.status == .planned {
      #expect(calendar.isDate(try #require(moved.sessions.first { $0.id == other.id }).date, inSameDayAs: easy.date))
    }
    #expect(SwapAdvisor.revert(easy.id, in: moved).sessions.sorted { $0.id < $1.id } == week.sessions.sorted { $0.id < $1.id })
  }

  @Test func aHardSessionNeverMovesNextToAnotherOne() throws {
    let week = week()
    let keys = week.sessions.filter(\.isKey).sorted { $0.date < $1.date }
    try #require(keys.count >= 2)
    let next = try #require(calendar.date(byAdding: .day, value: 1, to: keys[1].date))
    let besideSecond = week.contains(next) && !calendar.isDate(next, inSameDayAs: keys[0].date)
      ? next : try #require(calendar.date(byAdding: .day, value: -1, to: keys[1].date))
    #expect(throws: PlanEditError.hardDaysBackToBack(neighbour: Replanner.name(of: keys[1]))) {
      try PlanEdits.move(keys[0].id, to: besideSecond, in: week, profile: Fixtures.athlete, today: monday, reason: "")
    }
    #expect(throws: PlanEditError.notThisWeek) {
      try PlanEdits.move(keys[0].id, to: day(9), in: week, profile: Fixtures.athlete, today: monday, reason: "")
    }
    #expect(throws: PlanEditError.inThePast) {
      try PlanEdits.move(keys[0].id, to: day(0), in: week, profile: Fixtures.athlete, today: day(2), reason: "")
    }
  }

  @Test func schedulingSwapsTheDaysRideOrAddsOneWithThePlannersWarnings() throws {
    let week = week()
    let template = try #require(WorkoutLibrary.all.first { $0.category == .vo2max })
    let rideDay = try #require(week.sessions.first { $0.kind.isRide && $0.status == .planned })
    let swapped = try PlanEdits.schedule(template, on: rideDay.date, in: week, profile: Fixtures.athlete, today: monday)
    #expect(swapped.sessionID == rideDay.id)
    #expect(swapped.week.sessions.first { $0.id == rideDay.id }?.kind.templateID == template.id)
    #expect(swapped.week.sessions.first { $0.id == rideDay.id }?.swap?.kind == .custom)
    let empty = try #require(week.days.first { day in !week.sessions(on: day).contains { $0.kind.isRide } })
    let added = try PlanEdits.schedule(template, on: empty, in: week, profile: Fixtures.athlete, today: monday)
    #expect(added.week.sessions.count == week.sessions.count + 1)
    #expect(added.week.sessions.first { $0.id == added.sessionID }?.note == "Added by you")
  }
}
