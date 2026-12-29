import Foundation
import Testing
@testable import ZephyrKit

struct FitnessForecastTests {
  static let calendar = Calendar.training
  static let start = calendar.startOfWeek(for: Date(timeIntervalSince1970: 1_750_000_000))
  static let today = calendar.date(byAdding: .day, value: 30, to: start)!

  static func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: today)! }

  static func ride(_ offset: Int, tss: Double) -> Activity {
    Activity(id: "a\(offset)", source: .zephyr, name: "R", sport: .ride, startDate: day(offset).addingTimeInterval(3600),
             durationSec: 3600, tss: tss)
  }

  /// A month of history ending today, varied so fatigue and fitness differ.
  static let history = (-30...0).map { ride($0, tss: Double(40 + ($0 % 3 + 2) * 25)) }

  static func session(_ offset: Int, tss: Double, strength: Bool = false, status: SessionStatus = .planned) -> PlannedSession {
    PlannedSession(id: "s\(offset)\(strength)", date: day(offset),
                   kind: strength ? .strength(templateID: "core") : .ride(templateID: "endurance", variant: .indoor),
                   plannedTSS: tss, durationMinutes: 60, status: status, isKey: false)
  }

  static func plan(_ sessions: [PlannedSession]) -> TrainingPlan {
    let monday = calendar.startOfWeek(for: today)
    let weeks = (0...2).map { offset in
      let start = calendar.date(byAdding: .day, value: 7 * offset, to: monday)!
      return TrainingWeek(start: start, phase: .base, cycle: 1, weekInCycle: offset + 1, targetTSS: 0,
                          sessions: sessions.filter { $0.date >= start && $0.date < start.addingTimeInterval(7 * 86_400) })
    }
    return TrainingPlan(anchor: monday, weeks: weeks)
  }

  static func actuals(through end: Date, with extra: [Activity] = [], fatigueDays: Double = 7) -> [FitnessPoint] {
    FitnessModel.series(activities: history + extra, from: start, through: end, fatigueDays: fatigueDays)
  }

  static let sessions = [session(2, tss: 90), session(3, tss: 30, strength: true), session(5, tss: 120), session(9, tss: 70)]

  @Test func forecastStartsAtTodaysPoint() throws {
    let today = try #require(Self.actuals(through: Self.today).last)
    let forecast = FitnessForecast.project(from: today, plan: Self.plan(Self.sessions))
    #expect(forecast.first == today)
    #expect(Self.calendar.isDate(try #require(forecast.last).date, inSameDayAs: Self.calendar.date(byAdding: .day, value: 20,
                                                                                                    to: Self.calendar.startOfWeek(for: Self.today))!))
  }

  @Test func forecastMatchesTheSeriesOnceThePlanIsRidden() throws {
    for fatigueDays in [7.0, 4.0] {
      let today = try #require(Self.actuals(through: Self.today, fatigueDays: fatigueDays).last)
      // Today's own planned ride is still to do, on top of this morning's.
      let planned = Self.sessions + [Self.session(0, tss: 50)]
      let forecast = FitnessForecast.project(from: today, plan: Self.plan(planned), fatigueDays: fatigueDays)
      #expect(forecast.first?.form == today.form)
      let ridden = planned.map { session in
        Activity(id: session.id, source: .zephyr, name: "R", sport: session.kind.isRide ? .ride : .strength,
                 startDate: session.date.addingTimeInterval(7200), durationSec: 3600, tss: session.plannedTSS)
      }
      let actual = Self.actuals(through: try #require(forecast.last).date, with: ridden, fatigueDays: fatigueDays).suffix(forecast.count)
      for (projected, real) in zip(forecast, actual) {
        #expect(Self.calendar.isDate(projected.date, inSameDayAs: real.date))
        #expect(abs(projected.fitness - real.fitness) < 1e-9)
        #expect(abs(projected.fatigue - real.fatigue) < 1e-9)
        #expect(abs(projected.form - real.form) < 1e-9)
      }
    }
  }

  @Test func forecastFollowsThePlanWhenItChanges() throws {
    let today = try #require(Self.actuals(through: Self.today).last)
    let full = try #require(FitnessForecast.project(from: today, plan: Self.plan(Self.sessions)).last)
    var skipped = Self.sessions
    skipped[2].status = .skipped
    let lighter = try #require(FitnessForecast.project(from: today, plan: Self.plan(skipped)).last)
    let rest = FitnessForecast.project(from: today, plan: Self.plan([]))
    #expect(lighter.fitness < full.fitness)
    #expect(zip(rest, rest.dropFirst()).allSatisfy { $1.fitness < $0.fitness && $1.tss == 0 })
  }

  @Test func strengthCountsAndSkippedOrPastSessionsDont() {
    let load = FitnessForecast.plannedLoad(
      Self.plan([Self.session(3, tss: 30, strength: true), Self.session(4, tss: 80, status: .skipped), Self.session(-1, tss: 60)]),
      from: Self.today, calendar: Self.calendar)
    #expect(load == [Self.day(3): 30])
  }

  @Test func noPlanAheadMeansNoForecast() throws {
    let today = try #require(Self.actuals(through: Self.today).last)
    #expect(FitnessForecast.project(from: today, plan: TrainingPlan(anchor: Self.start, weeks: [])).isEmpty)
  }
}
