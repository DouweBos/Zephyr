import Foundation
import Testing
@testable import ZephyrKit

/// How the planner treats newer riders and focuses: the on-ramps' first cycles, less-trained spacing, sprint focus.
struct OnRampTests {
  init() { TestCatalog.load() }

  let calendar = Calendar.training
  var monday: Date { calendar.startOfWeek(for: Date(timeIntervalSince1970: 1_767_000_000)) }

  func week(_ profile: AthleteProfile, cycle: Int, weekInCycle: Int, status: TrainingStatus = .trained) -> TrainingWeek {
    let phase = Periodization.phases(forCycle: cycle)[weekInCycle - 1]
    return WeekPlanner.plan(weekStart: monday, position: .init(cycle: cycle, weekInCycle: weekInCycle, phase: phase),
                            targetTSS: 400, profile: profile, status: status)
  }

  @Test func getStartedMovesToTwoQualitySessionsAfterTwoCycles() {
    var profile = Fixtures.athlete
    profile.focus = .gettingStarted
    for cycle in 1...2 {
      #expect(week(profile, cycle: cycle, weekInCycle: 1).sessions.filter(\.isKey).count == 1)
    }
    #expect(week(profile, cycle: 3, weekInCycle: 1).sessions.filter(\.isKey).count == 2)
    #expect(week(profile, cycle: 3, weekInCycle: 3).sessions.filter(\.isKey).count == 2)
    #expect(week(profile, cycle: 3, weekInCycle: 4).sessions.filter(\.isKey).count == 1, "recovery weeks keep one")
  }

  @Test(arguments: [TrainingFocus.gettingStarted, .comeback])
  func onRampsLiftNoviceSessionsInTheirFirstCycles(focus: TrainingFocus) throws {
    var profile = Fixtures.athlete
    profile.focus = focus
    let strength = { (week: TrainingWeek) in week.sessions.compactMap { StrengthLibrary.session(id: $0.kind.templateID) } }
    for cycle in 1...2 {
      for weekInCycle in 1...3 {
        let sessions = strength(week(profile, cycle: cycle, weekInCycle: weekInCycle))
        #expect(!sessions.isEmpty && sessions.allSatisfy(\.isNovice))
      }
    }
    let later = strength(week(profile, cycle: 3, weekInCycle: 1))
    #expect(!later.isEmpty && later.allSatisfy { !$0.isNovice && $0.phase == .foundation })
    #expect(strength(week(Fixtures.athlete, cycle: 1, weekInCycle: 1)).allSatisfy { !$0.isNovice })
    // Novice sessions: 8–12 reps on every lift, no jumps.
    let jumps: Set<String> = ["box-jump", "skater", "pogo"]
    for session in StrengthLibrary.novice {
      for item in session.exercises where !item.isTimed {
        #expect((8...12).contains(item.reps), "\(session.id) \(item.exerciseID)")
        #expect(!jumps.contains(item.exerciseID))
      }
    }
    #expect(try #require(StrengthLibrary.novice.first).durationMinutes <= 45)
  }

  @Test func theLongerTheComebackBreakTheLowerItStarts() {
    let target = { (gap: ComebackBreak) in
      var profile = AthleteProfile(focus: .comeback, weeklyHours: 6)
      profile.comebackBreak = gap
      return Periodization.targetTSS(position: .init(cycle: 1, weekInCycle: 1, phase: .base), fitness: 0, profile: profile)
    }
    #expect(target(.underAMonth) > target(.oneToThreeMonths))
    #expect(target(.oneToThreeMonths) > target(.overThreeMonths))
    let starter = Periodization.targetTSS(position: .init(cycle: 1, weekInCycle: 1, phase: .base), fitness: 0,
                                          profile: AthleteProfile(focus: .gettingStarted, weeklyHours: 6))
    #expect(target(.overThreeMonths) == starter, "the longest breaks start where a new rider does")
    #expect(target(.underAMonth) < Periodization.targetTSS(position: .init(cycle: 1, weekInCycle: 1, phase: .base), fitness: 0,
                                                            profile: AthleteProfile(focus: .allRound, weeklyHours: 6)))
  }

  @Test func lessTrainedRidersGetQualitySessionsFurtherApart() {
    // Four even weekdays and a long Sunday: a trained rider gets Tuesday and Thursday, a less-trained one three days apart.
    var profile = Fixtures.athlete
    profile.availability = [.monday: 0, .tuesday: 60, .wednesday: 60, .thursday: 60, .friday: 60, .saturday: 60, .sunday: 180]
    let gap = { (status: TrainingStatus) -> Int in
      let days = self.week(profile, cycle: 1, weekInCycle: 3, status: status).sessions.filter(\.isKey)
        .map { self.calendar.days(from: self.monday, to: $0.date) }.sorted()
      return days.count == 2 ? days[1] - days[0] : 0
    }
    #expect(gap(.trained) == 2)
    #expect(gap(.lessTrained) == 3)
    #expect(TrainingStatus.of(fitness: 30, focus: .allRound) == .lessTrained)
    #expect(TrainingStatus.of(fitness: 70, focus: .comeback) == .lessTrained)
    #expect(TrainingStatus.of(fitness: 70, focus: .allRound) == .trained)
  }

  @Test(arguments: TrainingPhase.allCases)
  func lessTrainedSpacingNeverBreaksTheHardRules(phase: TrainingPhase) {
    let weekInCycle = phase == .recovery ? 4 : phase == .build ? 3 : 1
    let days = week(Fixtures.athlete, cycle: 1, weekInCycle: weekInCycle, status: .lessTrained).sessions.filter(\.isKey)
      .map { calendar.days(from: monday, to: $0.date) }.sorted()
    #expect(zip(days, days.dropFirst()).allSatisfy { $1 - $0 >= 2 })
  }

  @Test func sprintFocusCarriesShortSprintsInItsLongAndEnduranceRides() throws {
    var profile = Fixtures.athlete
    profile.focus = .sprint
    for weekInCycle in 1...2 {
      let sessions = week(profile, cycle: 1, weekInCycle: weekInCycle).sessions
      let sprinted = sessions.filter { $0.workout?.family == WeekPlanner.sprintFamily }
      #expect((1...WeekPlanner.sprintRidesPerWeek).contains(sprinted.count))
      #expect(sessions.contains { $0.note == "Long ride" && $0.workout?.family == WeekPlanner.sprintFamily })
      #expect(sprinted.allSatisfy { !$0.isKey })
    }
    let sprints = try #require(WorkoutLibrary.template(id: "end-sprints-120"))
    #expect(sprints.steps.filter { $0.durationSec == 30 }.count == 9, "three sets of 3×30 s")
    #expect(!week(profile, cycle: 1, weekInCycle: 4).sessions.contains { $0.workout?.family == WeekPlanner.sprintFamily })
    #expect(!week(Fixtures.athlete, cycle: 1, weekInCycle: 1).sessions.contains { $0.workout?.family == WeekPlanner.sprintFamily })
  }
}

private extension PlannedSession {
  var workout: WorkoutTemplate? { kind.isRide ? WorkoutLibrary.template(id: kind.templateID) : nil }
}
