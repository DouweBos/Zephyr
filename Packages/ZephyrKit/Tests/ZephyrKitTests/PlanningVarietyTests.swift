import Foundation
import Testing
@testable import ZephyrKit

struct PlanningVarietyTests {
  init() { TestCatalog.load() }

  let calendar = Calendar.training
  var monday: Date { calendar.startOfWeek(for: Date(timeIntervalSince1970: 1_767_000_000)) }

  func templates(_ week: TrainingWeek) -> [WorkoutTemplate] {
    week.sessions.compactMap { WorkoutLibrary.template(id: $0.kind.templateID) }
  }

  @Test func baseCyclesRotateTorqueIn() {
    let categories = (1...3).flatMap { cycle in
      [1, 2].flatMap { weekInCycle in
        let position = CyclePosition(cycle: cycle, weekInCycle: weekInCycle, phase: .base)
        let week = WeekPlanner.plan(weekStart: monday, position: position, targetTSS: 450, profile: Fixtures.athlete)
        return templates(week).filter { $0.category.isKey }.map(\.category)
      }
    }
    #expect(categories.contains(.torque))
  }

  @Test func shortDaysStillGetTheirQualitySession() {
    var rider = Fixtures.athlete
    rider.availability = [.monday: 0, .tuesday: 45, .wednesday: 30, .thursday: 45, .friday: 30, .saturday: 120, .sunday: 60]
    let week = WeekPlanner.plan(weekStart: monday, position: .init(cycle: 2, weekInCycle: 2, phase: .build), targetTSS: 300, profile: rider)
    let keys = week.sessions.filter(\.isKey)
    #expect(keys.count == 2)
    #expect(keys.allSatisfy { $0.durationMinutes <= 45 })
  }

  @Test func recoveryLongRideIsSteadyAndLateBuildLongRideCarriesEfforts() throws {
    let recovery = WeekPlanner.plan(weekStart: monday, position: .init(cycle: 1, weekInCycle: 4, phase: .recovery), targetTSS: 280,
                                    profile: Fixtures.athlete)
    let easy = try #require(recovery.sessions.first { $0.note == "Long ride" })
    #expect((WorkoutLibrary.template(id: easy.kind.templateID)?.intensityFactor() ?? 1) <= 0.70)
    let build = WeekPlanner.plan(weekStart: monday, position: .init(cycle: 1, weekInCycle: 3, phase: .build), targetTSS: 500,
                                 profile: Fixtures.athlete)
    let long = try #require(build.sessions.first { $0.note == "Long ride" })
    #expect(WorkoutLibrary.template(id: long.kind.templateID)?.isLongRide == true)
    #expect(!long.isKey)
  }

  @Test func testsAreScheduledAndCanBeTurnedOff() throws {
    let start = calendar.date(byAdding: .day, value: 56, to: monday)!
    var plan = TrainingPlan(anchor: monday, weeks: [])
    plan = PlanGenerator.extend(plan, profile: Fixtures.athlete, fitness: 55, today: start)
    let cycle3 = try #require(plan.week(containing: start))
    #expect(templates(cycle3).contains { $0.test == .ramp })

    var outdoor = Fixtures.athlete
    outdoor.hasSmartTrainer = false
    let fresh = PlanGenerator.extend(nil, profile: outdoor, fitness: 0, today: monday)
    #expect(templates(try #require(fresh.weeks.first)).contains { $0.test == .ftp20 })

    var noTests = Fixtures.athlete
    noTests.plansTests = false
    let none = PlanGenerator.extend(TrainingPlan(anchor: monday, weeks: []), profile: noTests, fitness: 55, today: start)
    #expect(none.weeks.flatMap(templates).allSatisfy { $0.test == nil })
  }

  @Test func durabilityTestTakesTheLongRideEveryFourthCycle() {
    let position = CyclePosition(cycle: 4, weekInCycle: 3, phase: .build)
    let test = PlanGenerator.testWeek(position: position, fitness: 60, profile: Fixtures.athlete,
                                      plan: TrainingPlan(anchor: monday, weeks: []), start: monday.addingTimeInterval(86_400 * 98),
                                      calendar: calendar)
    #expect(test == .aerobicDurability)
    let week = WeekPlanner.plan(weekStart: monday, position: position, targetTSS: 520, profile: Fixtures.athlete, test: test)
    #expect(week.sessions.contains { $0.note == "Fitness test" && WorkoutLibrary.template(id: $0.kind.templateID)?.test == .aerobicDurability })
  }

  @Test func consecutiveWeeksDontRepeatAQualityWorkout() {
    let plan = PlanGenerator.extend(nil, profile: Fixtures.athlete, fitness: 55, today: monday)
    let families = plan.weeks.map { Set(templates($0).filter { $0.category.isKey && $0.test == nil }.map(\.family)) }
    for (a, b) in zip(families, families.dropFirst()) { #expect(a.isDisjoint(with: b)) }
  }
}
