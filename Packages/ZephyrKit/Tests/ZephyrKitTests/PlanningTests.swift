import Foundation
import Testing
@testable import ZephyrKit

struct PlanningTests {
  init() { TestCatalog.load() }

  let calendar = Calendar.training
  /// A Monday.
  var monday: Date { calendar.startOfWeek(for: Date(timeIntervalSince1970: 1_767_000_000)) }

  @Test func cyclesRollBaseBuildRecovery() {
    #expect(Periodization.phases(forCycle: 1) == [.base, .base, .build, .recovery])
    #expect(Periodization.phases(forCycle: 2) == [.base, .build, .build, .recovery])
    let anchor = monday
    let week5 = calendar.date(byAdding: .day, value: 28, to: anchor)!
    let position = Periodization.position(of: week5, anchor: anchor)
    #expect(position.cycle == 2 && position.weekInCycle == 1 && position.phase == .base)
  }

  @Test func aCompletedCycleRaisesFitnessAndRecoveryCutsLoad() {
    let profile = AthleteProfile(weeklyHours: 14)
    let phases: [TrainingPhase] = [.base, .base, .build, .recovery]
    var fitness = 50.0
    var loads: [Double] = []
    for (index, phase) in phases.enumerated() {
      let load = Periodization.targetTSS(position: .init(cycle: 1, weekInCycle: index + 1, phase: phase), fitness: fitness, profile: profile)
      loads.append(load)
      fitness += (load / 7 - fitness) * Periodization.weeklyFitnessResponse
    }
    #expect(fitness > 53, "a cycle followed as planned climbs about 3 points or more")
    #expect(loads[3] < loads[2] * 0.6 && loads[3] > loads[2] * 0.4, "recovery cuts 40–60% like a taper")
    let capped = Periodization.targetTSS(position: .init(cycle: 6, weekInCycle: 3, phase: .build), fitness: 120, profile: AthleteProfile(weeklyHours: 5))
    #expect(capped <= 5 * 60)
  }

  @Test(arguments: TrainingPhase.allCases)
  func weekPlanKeepsHardDaysApartAndFitsAvailability(phase: TrainingPhase) {
    let profile = Fixtures.athlete
    let position = CyclePosition(cycle: 1, weekInCycle: phase == .recovery ? 4 : phase == .build ? 3 : 1, phase: phase)
    let week = WeekPlanner.plan(weekStart: monday, position: position, targetTSS: 450, profile: profile)
    let keyDays = week.sessions.filter(\.isKey).map { calendar.days(from: monday, to: $0.date) }.sorted()
    #expect(keyDays.count == Periodization.keySessionCount(for: phase, focus: Fixtures.athlete.focus, availableDays: 6))
    for (a, b) in zip(keyDays, keyDays.dropFirst()) { #expect(b - a > 1) }
    for day in week.days {
      let used = week.sessions(on: day).reduce(0) { $0 + $1.durationMinutes }
      #expect(used <= profile.minutes(on: Weekday(date: day)) + 5, "\(Weekday(date: day))")
    }
    let strength = week.sessions.filter { $0.kind.isStrength }.count
    #expect(strength == Periodization.strengthCount(for: phase, profile: profile))
    #expect(week.sessions(on: monday).isEmpty, "Monday is a rest day in the fixture")
    for session in week.sessions where session.kind.isStrength {
      let day = calendar.days(from: monday, to: session.date)
      #expect(!keyDays.contains(day + 1), "strength the day before intervals")
      if keyDays.contains(day) { #expect(session.note == "After your ride, at least 3 hours apart") }
    }
    if phase == .recovery { #expect(week.sessions.filter(\.isKey).allSatisfy { $0.durationMinutes <= 50 }) }
  }

  @Test(arguments: TrainingFocus.allCases)
  func samplePlanIsOneCycleForATemplateRider(focus: TrainingFocus) {
    let plan = PlanGenerator.sample(focus: focus, weeklyHours: 8, start: monday)
    #expect(plan.weeks.map(\.phase) == [.base, .base, .build, .recovery])
    for week in plan.weeks {
      #expect(week.sessions.contains { $0.isKey })
      #expect(week.sessions.reduce(0) { $0 + $1.durationMinutes } <= 8 * 60 + 30)
    }
    #expect(plan.weeks.flatMap(\.sessions).contains { $0.kind.isStrength })
    let longer = PlanGenerator.sample(focus: focus, weeklyHours: 12, start: monday)
    #expect(longer.weeks[0].targetTSS > plan.weeks[0].targetTSS)
  }

  @Test func rotationMemoryReadsTheWeeksBefore() {
    let plan = PlanGenerator.extend(nil, profile: Fixtures.athlete, fitness: 55, today: monday)
    let third = plan.weeks[2].start
    let recent = PlanGenerator.recentTemplates(before: third, in: plan, calendar: calendar)
    let expected = Set(plan.weeks[0...1].flatMap { $0.sessions.map(\.kind.templateID) })
    #expect(recent == expected)
  }

  @Test func onRampsPlanFewerGentlerSessionsFromALowerLoad() {
    let start = PlanGenerator.sample(focus: .gettingStarted, weeklyHours: 5, start: monday)
    let back = PlanGenerator.sample(focus: .comeback, weeklyHours: 5, start: monday)
    let trained = PlanGenerator.sample(focus: .allRound, weeklyHours: 5, start: monday)
    #expect(start.weeks[0].targetTSS < back.weeks[0].targetTSS)
    #expect(back.weeks[0].targetTSS < trained.weeks[0].targetTSS)
    let keys = { (plan: TrainingPlan) in plan.weeks.map { $0.sessions.filter(\.isKey).count } }
    #expect(keys(start) == [1, 1, 1, 1])
    #expect(keys(back) == [1, 1, 2, 1])
    // No threshold or harder until build, and no plyometric strength at all.
    let hard: Set<WorkoutCategory> = [.threshold, .vo2max, .anaerobic, .sprint]
    for plan in [start, back] {
      for week in plan.weeks where week.phase == .base {
        #expect(!week.sessions.contains { $0.isKey && $0.kind.isRide
          && hard.contains(WorkoutLibrary.template(id: $0.kind.templateID)?.category ?? .endurance) })
      }
      #expect(!plan.weeks.flatMap(\.sessions).contains { $0.kind.templateID == "str-power" })
    }
  }

  @Test(arguments: TrainingFocus.allCases)
  func shortDaysFallBackToTheNextCategoryInTheRotation(focus: TrainingFocus) {
    // 5 h a week leaves 45-minute weekdays (six riding days), too short for some categories' sessions.
    let plan = PlanGenerator.sample(focus: focus, weeklyHours: 5, start: monday)
    for week in plan.weeks {
      #expect(week.sessions.filter(\.isKey).count == Periodization.keySessionCount(for: week.phase, focus: focus, availableDays: 6))
    }
  }

  @Test func enduranceBuildIncludesVO2max() {
    #expect(Periodization.keyCategories(focus: .endurance, phase: .build).contains(.vo2max))
  }

  @Test func baseWeekUsesFoundationStrengthAndBuildUsesMaintenance() {
    let base = WeekPlanner.plan(weekStart: monday, position: .init(cycle: 1, weekInCycle: 1, phase: .base), targetTSS: 450, profile: Fixtures.athlete)
    let build = WeekPlanner.plan(weekStart: monday, position: .init(cycle: 1, weekInCycle: 3, phase: .build), targetTSS: 500, profile: Fixtures.athlete)
    #expect(base.sessions.filter(\.kind.isStrength).allSatisfy { StrengthLibrary.session(id: $0.kind.templateID)?.phase == .foundation })
    #expect(build.sessions.filter(\.kind.isStrength).allSatisfy { StrengthLibrary.session(id: $0.kind.templateID)?.phase == .maintenance })
  }

  @Test func focusChangesTheQualitySessions() {
    var sprinter = Fixtures.athlete
    sprinter.focus = .sprint
    let week = WeekPlanner.plan(weekStart: monday, position: .init(cycle: 2, weekInCycle: 2, phase: .build), targetTSS: 500, profile: sprinter)
    let categories = week.sessions.filter(\.isKey).compactMap { WorkoutLibrary.template(id: $0.kind.templateID)?.category }
    #expect(!categories.isEmpty)
    #expect(categories.allSatisfy { [.anaerobic, .sprint, .vo2max].contains($0) })
  }

  @Test func planExtendsAheadAndKeepsCurrentWeek() {
    let plan = PlanGenerator.extend(nil, profile: Fixtures.athlete, fitness: 55, today: monday)
    #expect(plan.weeks.count == PlanGenerator.weeksAhead + 1)
    let again = PlanGenerator.extend(plan, profile: Fixtures.athlete, fitness: 55, today: monday.addingTimeInterval(86_400))
    #expect(again.weeks.first == plan.weeks.first)
  }

  @Test func pastWeeksAreKeptAsThePlanRollsOn() {
    let plan = PlanGenerator.extend(nil, profile: Fixtures.athlete, fitness: 55, today: monday)
    let later = PlanGenerator.extend(plan, profile: Fixtures.athlete, fitness: 55, today: monday.addingTimeInterval(20 * 7 * 86_400))
    #expect(later.weeks.first == plan.weeks.first)
  }

  @Test func missedKeySessionMovesLaterInTheWeek() throws {
    let week = WeekPlanner.plan(weekStart: monday, position: .init(cycle: 1, weekInCycle: 3, phase: .build), targetTSS: 500, profile: Fixtures.athlete)
    let firstKey = try #require(week.sessions.filter(\.isKey).min { $0.date < $1.date })
    let today = calendar.date(byAdding: .day, value: 1, to: firstKey.date)!
    let (replanned, changes) = Replanner.replan(week: week, activities: [], today: today, profile: Fixtures.athlete)
    #expect(replanned.sessions.first { $0.id == firstKey.id }?.status == .missed)
    #expect(changes.contains { $0.message.contains("missed") })
    #expect(replanned.sessions.contains { $0.kind == firstKey.kind && $0.date > firstKey.date && $0.status == .planned })
  }

  @Test func completedActivityMarksSessionDone() throws {
    let week = WeekPlanner.plan(weekStart: monday, position: .init(cycle: 1, weekInCycle: 1, phase: .base), targetTSS: 450, profile: Fixtures.athlete)
    let ride = try #require(week.sessions.first { $0.kind.isRide })
    let activity = Activity(id: "x", source: .strava, name: "Ride", sport: .ride, startDate: ride.date.addingTimeInterval(3600 * 18),
                            durationSec: 3600, tss: 60)
    let (replanned, _) = Replanner.replan(week: week, activities: [activity], today: ride.date.addingTimeInterval(86_400 * 2), profile: Fixtures.athlete)
    #expect(replanned.sessions.first { $0.id == ride.id }?.status == .completed)
    #expect(replanned.sessions.first { $0.id == ride.id }?.activityID == "x")
  }

  @Test func bigExtraRideMakesTomorrowEasy() throws {
    let week = WeekPlanner.plan(weekStart: monday, position: .init(cycle: 1, weekInCycle: 3, phase: .build), targetTSS: 500, profile: Fixtures.athlete)
    let firstKey = try #require(week.sessions.filter(\.isKey).min { $0.date < $1.date })
    let dayBefore = calendar.date(byAdding: .day, value: -1, to: firstKey.date)!
    let extra = Activity(id: "extra", source: .strava, name: "Group ride", sport: .ride, startDate: dayBefore.addingTimeInterval(8 * 3600),
                         durationSec: 7200, tss: 120)
    let (replanned, changes) = Replanner.replan(week: week, activities: [extra], today: dayBefore.addingTimeInterval(20 * 3600), profile: Fixtures.athlete)
    #expect(replanned.sessions.first { $0.id == firstKey.id }?.isKey == false)
    #expect(!changes.isEmpty)
  }

  @Test func onlyHardOrLongExtraRidesEaseTomorrow() {
    func ride(minutes: Int, tss: Double) -> Activity {
      Activity(id: "x", source: .strava, name: "Ride", sport: .ride, startDate: monday, durationSec: minutes * 60, tss: tss)
    }
    #expect(!Replanner.needsRecovery(ride(minutes: 75, tss: 53)), "an easy 75 minutes at IF 0.65")
    #expect(Replanner.needsRecovery(ride(minutes: 30, tss: 45)), "a hard half hour at IF 0.95")
    #expect(Replanner.needsRecovery(ride(minutes: 210, tss: 150)), "a long ride")
    #expect(!Replanner.needsRecovery(ride(minutes: 10, tss: 18)), "a short burst")
  }

  @Test func tiredTurnsTodaysKeyIntoRecovery() throws {
    let week = WeekPlanner.plan(weekStart: monday, position: .init(cycle: 1, weekInCycle: 3, phase: .build), targetTSS: 500, profile: Fixtures.athlete)
    let key = try #require(week.sessions.filter(\.isKey).min { $0.date < $1.date })
    let (replanned, changes) = Replanner.replan(week: week, activities: [], today: key.date.addingTimeInterval(3600), profile: Fixtures.athlete, tired: true)
    let today = try #require(replanned.sessions.first { $0.id == key.id })
    #expect(!today.isKey)
    #expect(WorkoutLibrary.template(id: today.kind.templateID)?.category == .recovery)
    #expect(changes.count == 1)
  }
}
