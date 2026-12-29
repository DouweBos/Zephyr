import Foundation
import Testing
@testable import ZephyrKit

/// What readiness suggests and how it holds nudges back, plus the nudge rules for less-trained riders and VO2max.
struct ReadinessAdviceTests {
  init() { TestCatalog.load() }

  let calendar = Calendar.training
  var monday: Date { calendar.startOfWeek(for: Date(timeIntervalSince1970: 1_767_000_000)) }

  func buildWeek(_ profile: AthleteProfile = Fixtures.athlete, weekInCycle: Int = 3) -> TrainingWeek {
    let phase = Periodization.phases(forCycle: 1)[weekInCycle - 1]
    return WeekPlanner.plan(weekStart: monday, position: .init(cycle: 1, weekInCycle: weekInCycle, phase: phase), targetTSS: 500,
                            profile: profile)
  }

  @Test func lowReadinessSuggestsAMoveAndNeverMovesUnasked() throws {
    let week = buildWeek()
    let key = try #require(week.sessions.filter(\.isKey).min { $0.date < $1.date })
    let today = key.date.addingTimeInterval(7 * 3600)
    let move = try #require(ReadinessAdvice.move(week: week, today: today, readiness: .recover, profile: Fixtures.athlete))
    #expect(move.session.id == key.id)
    let target = try #require(move.day)
    #expect(target > key.date)
    #expect(move.message.contains(Weekday(date: target).title))
    #expect(ReadinessAdvice.move(week: week, today: today, readiness: .steady, profile: Fixtures.athlete) == nil)
    // Reading it changes nothing; accepting is the tired re-plan, which moves it to the day it named.
    let (accepted, _) = Replanner.replan(week: week, activities: [], today: today, profile: Fixtures.athlete, tired: true)
    #expect(accepted.sessions.contains { $0.isKey && $0.status == .planned && calendar.isDate($0.date, inSameDayAs: target) })
  }

  @Test func aGreatDaySuggestsAddingLoadAndNeverAddsItUnasked() throws {
    var profile = Fixtures.athlete
    profile.availability = profile.availability.mapValues { $0 == 0 ? 0 : max($0, 150) }
    var week = buildWeek(profile, weekInCycle: 1)
    // An easy 75-minute endurance ride on a day not followed by a quality one.
    let index = try #require(week.sessions.firstIndex { session in
      session.kind.isRide && !session.isKey
        && !week.sessions.contains { $0.isKey && calendar.isDate($0.date, inSameDayAs: session.date.addingTimeInterval(86_400)) }
    })
    let base = try #require(WorkoutLibrary.template(id: "end-75"))
    week.sessions[index].kind = .ride(templateID: base.id, variant: .outdoor)
    week.sessions[index].durationMinutes = base.durationMinutes()
    week.sessions[index].plannedTSS = base.tss(for: .outdoor)
    let easy = week.sessions[index]
    let today = easy.date.addingTimeInterval(7 * 3600)
    let added = try #require(ReadinessAdvice.addedLoad(week: week, today: today, feeling: .great, readiness: .ready, profile: profile))
    #expect(added.extraMinutes > 0 && added.extraMinutes <= ReadinessAdvice.addedMinutesCap)
    #expect(Double(added.extraMinutes) <= Double(easy.durationMinutes) * ReadinessAdvice.addedShareCap)
    #expect(ReadinessAdvice.addedLoad(week: week, today: today, feeling: .good, readiness: .ready, profile: profile) == nil)
    #expect(ReadinessAdvice.addedLoad(week: week, today: today, feeling: .great, readiness: .steady, profile: profile) == nil)
    let applied = ReadinessAdvice.apply(added, to: week)
    #expect(applied.sessions.first { $0.id == easy.id }?.durationMinutes == easy.durationMinutes + added.extraMinutes)
    #expect(applied.sessions.first { $0.id == easy.id }?.plannedTSS ?? 0 > easy.plannedTSS)
    let recovery = buildWeek(profile, weekInCycle: 4)
    #expect(recovery.sessions.allSatisfy {
      ReadinessAdvice.addedLoad(week: recovery, today: $0.date, feeling: .great, readiness: .ready, profile: profile) == nil
    })
  }

  @Test func aTiredDayPausesHarderNudgesForThreeDays() throws {
    var profile = Fixtures.athlete
    var bias = TrainingBias()
    bias.setIntensity(2, for: .vo2max)
    bias.setIntensity(2, for: .threshold)
    bias.setIntensity(2, for: .anaerobic)
    profile.trainingBias = bias
    let week = buildWeek(profile)
    let harder = week.sessions.filter { $0.nudgedHarder == true }.sorted { $0.date < $1.date }
    let first = try #require(harder.first)
    // Tired the day before the first harder session: it's within the pause, so it eases to the un-nudged pick.
    let dayBefore = first.date.addingTimeInterval(-86_400 + 8 * 3600)
    profile.checkIn(.tired, on: dayBefore)
    let (paused, changes) = Replanner.replan(week: week, activities: [], today: dayBefore, profile: profile)
    let eased = try #require(paused.sessions.first { $0.id == first.id })
    #expect(eased.nudgedHarder == nil && eased.note == "Harder sessions paused for a few days")
    #expect(eased.isKey, "still the quality session, just not the harder pick")
    #expect(changes.contains { $0.sessionID == first.id })
    // Three days on, harder nudges are back.
    #expect(ReadinessAdvice.harderNudgesPaused(on: dayBefore.addingTimeInterval(2 * 86_400), profile: profile, lowReadiness: nil))
    #expect(!ReadinessAdvice.harderNudgesPaused(on: dayBefore.addingTimeInterval(3 * 86_400), profile: profile, lowReadiness: nil))
    // Low readiness does the same, with no check-in.
    #expect(ReadinessAdvice.harderNudgesPaused(on: monday.addingTimeInterval(86_400), profile: Fixtures.athlete, lowReadiness: monday))
    // Without a tired day nothing eases.
    let (kept, _) = Replanner.replan(week: week, activities: [], today: dayBefore, profile: { var p = profile; p.checkIns = nil; return p }())
    #expect(kept.sessions.first { $0.id == first.id }?.nudgedHarder == true)
  }

  @Test func muchMoreVO2maxIsCappedForLessTrainedRiders() {
    var profile = Fixtures.athlete
    var bias = TrainingBias()
    bias.setAmount(2, for: .vo2max)
    profile.trainingBias = bias
    let position = CyclePosition(cycle: 1, weekInCycle: 3, phase: .build)
    let less = WeekPlanner.plan(weekStart: monday, position: position, targetTSS: 450, profile: profile, status: .lessTrained)
    let trained = WeekPlanner.plan(weekStart: monday, position: position, targetTSS: 450, profile: profile, status: .trained)
    #expect(less.nudgeNotes?.contains { $0.hasPrefix("More VO2max, not much more") } == true)
    #expect(trained.nudgeNotes?.contains { $0.hasPrefix("More VO2max, not much more") } != true)
    var notes: [String] = []
    #expect(NudgePlanner.capped(bias, status: .lessTrained, notes: &notes).amount(.vo2max) == 1)
    #expect(NudgePlanner.capped(bias, status: .trained, notes: &notes).amount(.vo2max) == 2)
  }

  @Test(arguments: TrainingFocus.allCases)
  func vo2maxToNoneKeepsOneSessionABlock(focus: TrainingFocus) {
    var profile = Fixtures.athlete
    profile.focus = focus
    var bias = TrainingBias()
    bias.setAmount(-2, for: .vo2max)
    profile.trainingBias = bias
    var plain = profile
    plain.trainingBias = nil
    for cycle in 1...4 {
      let count = { (rider: AthleteProfile) in
        (1...4).map { weekInCycle in
          WeekPlanner.plan(weekStart: monday, position: .init(cycle: cycle, weekInCycle: weekInCycle,
                                                              phase: Periodization.phases(forCycle: cycle)[weekInCycle - 1]),
                           targetTSS: 450, profile: rider)
        }.flatMap(\.sessions).filter { WorkoutLibrary.template(id: $0.kind.templateID)?.category == .vo2max }.count
      }
      let planned = count(plain), none = count(profile)
      // At least one where the block had any, never more than it had (the keep-two-kinds rule may keep a second).
      #expect(none >= min(1, planned) && none <= planned, "cycle \(cycle): \(none) of \(planned)")
    }
  }

  @Test func theBiasReadsAsOneLine() {
    var bias = TrainingBias()
    #expect(bias.summary == nil)
    bias.setAmount(1, for: .threshold)
    bias.setIntensity(2, for: .vo2max)
    bias.setAmount(-2, for: .strength)
    #expect(bias.summary == "More threshold and sweet spot, much harder VO2max, no strength")
  }

  @Test func aChangedDayOpensItsSession() throws {
    let plan = PlanGenerator.sample(focus: .allRound, weeklyHours: 8, start: monday)
    var nudged = Fixtures.athlete
    var bias = TrainingBias()
    bias.setAmount(2, for: .endurance)
    nudged.trainingBias = bias
    let after = PlanGenerator.regenerateCurrentWeek(plan, profile: nudged, fitness: 50, today: monday)
    let changes = PlanDayChange.changes(from: plan, to: after, from: monday)
    let change = try #require(changes.first { !$0.after.isEmpty })
    let id = try #require(change.sessionID)
    #expect(after.week(containing: change.date)?.sessions.contains { $0.id == id && calendar.isDate($0.date, inSameDayAs: change.date) } == true)
  }
}
