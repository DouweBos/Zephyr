import Foundation
import Testing
@testable import ZephyrKit

struct ZoneNudgeTests {
  init() { TestCatalog.load() }

  let calendar = Calendar.training
  var monday: Date { calendar.startOfWeek(for: Date(timeIntervalSince1970: 1_767_000_000)) }

  func profile(_ change: (inout TrainingBias) -> Void = { _ in }, focus: TrainingFocus = .allRound) -> AthleteProfile {
    var profile = Fixtures.athlete
    profile.focus = focus
    var bias = TrainingBias()
    change(&bias)
    profile.trainingBias = bias
    return profile
  }

  /// Twelve cycles of loading weeks, each planned on its own so rotation memory doesn't mask the bias.
  func keySessions(_ profile: AthleteProfile, phase: TrainingPhase = .build, cycles: Int = 12) -> [PlannedSession] {
    (1...cycles).flatMap { cycle in
      (1...3).compactMap { week -> TrainingWeek? in
        let position = Periodization.position(
          of: calendar.date(byAdding: .day, value: ((cycle - 1) * 4 + week - 1) * 7, to: monday)!, anchor: monday)
        guard position.phase == phase else { return nil }
        return WeekPlanner.plan(weekStart: monday, position: position, targetTSS: 450, profile: profile)
      }
    }.flatMap { $0.sessions.filter { $0.isKey && $0.workout?.test == nil } }
  }

  func share(of focus: NudgeFocus, in sessions: [PlannedSession]) -> Double {
    Double(sessions.filter { $0.workout.map { focus.categories.contains($0.category) } ?? false }.count) / Double(sessions.count)
  }

  @Test func moreOfAFocusRaisesItsShareAndLessLowersIt() {
    let plain = share(of: .threshold, in: keySessions(profile()))
    let more = share(of: .threshold, in: keySessions(profile { $0.setAmount(2, for: .threshold) }))
    let less = share(of: .threshold, in: keySessions(profile { $0.setAmount(-1, for: .threshold) }))
    #expect(more > plain && plain > less, "\(less) < \(plain) < \(more)")
    // "None" still keeps one VO2max session a block, never more than the plan has.
    let noVO2 = share(of: .vo2max, in: keySessions(profile { $0.setAmount(-2, for: .vo2max) }))
    let lessVO2 = share(of: .vo2max, in: keySessions(profile { $0.setAmount(-1, for: .vo2max) }))
    #expect(noVO2 > 0 && noVO2 <= share(of: .vo2max, in: keySessions(profile())))
    #expect(lessVO2 < share(of: .vo2max, in: keySessions(profile())))
  }

  /// Each week's quality sessions under a nudge, slot by slot against the un-nudged week: a slot that changes kind
  /// moves into what "more" asks for, or out of what "less" asks for, so no week gets fewer of what "more" asked for.
  @Test(arguments: [NudgeFocus.threshold, .vo2max, .anaerobic], [-2, 1, 2])
  func aNudgeOnlyMovesSessionsTowardsWhatItAsks(focus: NudgeFocus, step: Int) {
    for trainingFocus in TrainingFocus.allCases {
      for phase in [TrainingPhase.base, .build] {
        let plain = keySessions(profile(focus: trainingFocus), phase: phase, cycles: 4)
        let nudged = keySessions(profile({ $0.setAmount(step, for: focus) }, focus: trainingFocus), phase: phase, cycles: 4)
        #expect(plain.count == nudged.count)
        var moved = 0
        for (before, after) in zip(plain, nudged) {
          guard let was = before.workout?.category, let now = after.workout?.category, was != now else { continue }
          // "VO2max to none" keeps one VO2max session a block on purpose.
          if focus == .vo2max, step <= -2, now == .vo2max { continue }
          moved += 1
          if step > 0 {
            #expect(focus.categories.contains(now), "\(trainingFocus) \(phase): \(was) became \(now)")
          } else {
            #expect(focus.categories.contains(was), "\(trainingFocus) \(phase): \(was) became \(now)")
          }
        }
        let inPhase = Periodization.keyCategories(focus: trainingFocus, phase: phase).contains { focus.categories.contains($0) }
        // "VO2max to none" keeps one a block, which may be all the block had.
        let keepsAll = focus == .vo2max && step <= -2
        if inPhase && abs(step) == 2 && !keepsAll && Set(Periodization.keyCategories(focus: trainingFocus, phase: phase)).count > 1 {
          #expect(moved > 0, "\(trainingFocus) \(phase): much \(step > 0 ? "more" : "less") \(focus) moved nothing")
        }
      }
    }
  }

  @Test func trainMyLimiterIsOffByDefaultAndPlansLikeOneStepMore() {
    var limited = Fixtures.athlete
    limited.limiterFocus = .threshold
    #expect(keySessions(limited).map(\.kind) == keySessions(Fixtures.athlete).map(\.kind), "a known limiter does nothing until it's turned on")
    limited.trainsLimiter = true
    let oneMore = keySessions(profile { $0.setAmount(1, for: .threshold) })
    #expect(keySessions(limited).map(\.kind) == oneMore.map(\.kind), "the limiter goes through the nudge machinery")
    #expect(share(of: .threshold, in: keySessions(limited)) > share(of: .threshold, in: keySessions(Fixtures.athlete)))
  }

  @Test(arguments: TrainingPhase.allCases, [NudgeFocus.threshold, .vo2max, .anaerobic])
  func trainMyLimiterKeepsTheSafetyRules(phase: TrainingPhase, focus: NudgeFocus) {
    var limited = Fixtures.athlete
    limited.trainsLimiter = true
    limited.limiterFocus = focus
    let position = CyclePosition(cycle: 2, weekInCycle: phase == .recovery ? 4 : phase == .build ? 3 : 1, phase: phase)
    let plain = WeekPlanner.plan(weekStart: monday, position: position, targetTSS: 450, profile: Fixtures.athlete)
    let week = WeekPlanner.plan(weekStart: monday, position: position, targetTSS: 450, profile: limited)
    #expect(week.sessions.filter(\.isKey).count == plain.sessions.filter(\.isKey).count)
    #expect(week.targetTSS == plain.targetTSS)
    #expect(week.plannedTSS <= max(plain.plannedTSS, 450) * 1.1)
    if phase == .recovery { #expect(week.sessions.filter(\.isKey).allSatisfy { $0.durationMinutes <= 50 }) }
    if phase == .base && focus == .vo2max {
      #expect(week.nudgeNotes == ["No VO2max in base weeks: more starts with build."], "the rule says why")
    }
  }

  @Test func harderAndEasierPickWithinTheCategory() {
    func meanIF(_ step: Int) -> Double {
      let vo2 = keySessions(profile { $0.setIntensity(step, for: .vo2max) }).compactMap(\.workout).filter { $0.category == .vo2max }
      #expect(!vo2.isEmpty)
      return vo2.map { $0.intensityFactor(for: .indoor) }.reduce(0, +) / Double(vo2.count)
    }
    let easier = meanIF(-2), plain = meanIF(0), harder = meanIF(2)
    #expect(harder > plain && plain > easier, "\(easier) < \(plain) < \(harder)")
  }

  static let extremes: [TrainingBias] = [
    TrainingBias(nudges: [.threshold: .init(amount: 2, intensity: 2), .vo2max: .init(amount: 2, intensity: 2),
                          .anaerobic: .init(amount: 2, intensity: 2), .endurance: .init(amount: -2), .strength: .init(amount: 1)]),
    TrainingBias(nudges: [.threshold: .init(amount: -2, intensity: -2), .vo2max: .init(amount: -2, intensity: -2),
                          .anaerobic: .init(amount: -2, intensity: -2), .endurance: .init(amount: 2), .strength: .init(amount: -2)]),
  ]

  @Test(arguments: TrainingPhase.allCases, [0, 1])
  func safetyRulesHoldUnderExtremeNudges(phase: TrainingPhase, extreme: Int) {
    for focus in TrainingFocus.allCases {
      var nudged = Fixtures.athlete
      nudged.focus = focus
      let plain = nudged
      nudged.trainingBias = Self.extremes[extreme]
      let position = CyclePosition(cycle: 2, weekInCycle: phase == .recovery ? 4 : phase == .build ? 3 : 1, phase: phase)
      let before = WeekPlanner.plan(weekStart: monday, position: position, targetTSS: 450, profile: plain)
      let week = WeekPlanner.plan(weekStart: monday, position: position, targetTSS: 450, profile: nudged)
      let keyDays = week.sessions.filter(\.isKey).map { calendar.days(from: monday, to: $0.date) }.sorted()
      #expect(keyDays.count == before.sessions.filter(\.isKey).count, "nudges never add or drop a quality session")
      for (a, b) in zip(keyDays, keyDays.dropFirst()) { #expect(b - a > 1) }
      for day in week.days {
        let used = week.sessions(on: day).reduce(0) { $0 + $1.durationMinutes }
        #expect(used <= nudged.minutes(on: Weekday(date: day)) + 5)
      }
      for session in week.sessions where session.kind.isStrength {
        #expect(!keyDays.contains(calendar.days(from: monday, to: session.date) + 1))
      }
      #expect(week.targetTSS == 450)
      #expect(week.plannedTSS <= max(before.plannedTSS, 450) * 1.1, "\(focus) \(week.plannedTSS) vs \(before.plannedTSS)")
      if phase == .recovery {
        #expect(week.sessions.filter(\.isKey).allSatisfy { $0.durationMinutes <= 50 })
        #expect(week.sessions.filter(\.isKey).count == 1, "recovery keeps its one short session")
      }
    }
  }

  @Test func intensityTargetsStayTheCategorys() {
    for session in keySessions(profile { $0.setIntensity(2, for: .threshold); $0.setIntensity(2, for: .vo2max) }) {
      let template = try? #require(session.workout)
      #expect(template.map { WorkoutLibrary.template(id: $0.id) == $0 } ?? false, "a library workout, not rescaled targets")
    }
  }

  @Test func aRuleThatWinsSaysWhy() {
    let recovery = CyclePosition(cycle: 1, weekInCycle: 4, phase: .recovery)
    let onRamp = profile({ $0.setAmount(-2, for: .threshold); $0.setIntensity(2, for: .threshold) }, focus: .gettingStarted)
    let week = WeekPlanner.plan(weekStart: monday, position: recovery, targetTSS: 250, profile: onRamp)
    #expect(week.sessions.filter(\.isKey).count == 1)
    #expect(week.nudgeNotes?.contains("Kept one sweet spot session: recovery weeks keep one short quality session.") == true)
    #expect(week.nudgeNotes?.contains { $0.hasPrefix("Recovery week stays easy") } == true)

    let base = CyclePosition(cycle: 1, weekInCycle: 1, phase: .base)
    let moreVO2 = WeekPlanner.plan(weekStart: monday, position: base, targetTSS: 450, profile: profile { $0.setAmount(2, for: .vo2max) })
    #expect(moreVO2.nudgeNotes == ["No VO2max in base weeks: more starts with build."])
    #expect(!moreVO2.sessions.contains { $0.workout?.category == .vo2max })
    #expect(WeekPlanner.plan(weekStart: monday, position: base, targetTSS: 450, profile: Fixtures.athlete).nudgeNotes == nil)
  }

  @Test func aRotationKeepsTwoKindsOfHardSession() {
    var notes: [String] = []
    var bias = TrainingBias()
    for focus in [NudgeFocus.threshold, .vo2max, .anaerobic] { bias.setAmount(-2, for: focus) }
    let rotation = NudgePlanner.rotation([.vo2max, .threshold, .anaerobic, .threshold], bias: bias, phase: .build, notes: &notes)
    #expect(Set(rotation).count == 2)
    #expect(notes.allSatisfy { $0.hasPrefix("Kept some") } && !notes.isEmpty)
    var neutral: [String] = []
    #expect(NudgePlanner.rotation([.sweetSpot, .tempo], bias: .none, phase: .base, notes: &neutral) == [.sweetSpot, .tempo])
  }

  @Test func enduranceAndStrengthNudgesMoveTheLongRideAndStrength() {
    let base = CyclePosition(cycle: 1, weekInCycle: 1, phase: .base)
    func longRide(_ step: Int) -> Int {
      let week = WeekPlanner.plan(weekStart: monday, position: base, targetTSS: 300, profile: profile { $0.setAmount(step, for: .endurance) })
      return week.sessions.first { $0.note == "Long ride" }?.durationMinutes ?? 0
    }
    #expect(longRide(2) > longRide(0) && longRide(0) > longRide(-2))
    let strength = { (step: Int, position: CyclePosition) in
      WeekPlanner.plan(weekStart: self.monday, position: position, targetTSS: 450, profile: self.profile { $0.setAmount(step, for: .strength) })
        .sessions.filter { $0.kind.isStrength }.count
    }
    #expect(strength(-1, base) == 1 && strength(-2, base) == 0 && strength(1, base) == 2)
    let build = CyclePosition(cycle: 1, weekInCycle: 3, phase: .build)
    #expect(strength(1, build) == 1)
  }

  @Test func nudgesExpire() {
    let secondWeek = calendar.date(byAdding: .day, value: 7, to: monday)!
    var bias = TrainingBias()
    bias.setAmount(2, for: .threshold)
    bias.setAmount(-1, for: .vo2max)
    bias.setUntil(secondWeek)
    #expect(!bias.active(on: monday).isNeutral)
    #expect(bias.active(on: secondWeek).isNeutral)
    #expect(TrainingBias.blockEnd(anchor: monday, today: calendar.date(byAdding: .day, value: 10, to: monday)!)
      == calendar.date(byAdding: .day, value: 28, to: monday))
    var nudged = Fixtures.athlete
    nudged.trainingBias = bias
    for (start, week) in [(monday, 1), (secondWeek, 2)] {
      let position = CyclePosition(cycle: 2, weekInCycle: week + 1, phase: .build)
      let plain = WeekPlanner.plan(weekStart: start, position: position, targetTSS: 450, profile: Fixtures.athlete)
      let shaped = WeekPlanner.plan(weekStart: start, position: position, targetTSS: 450, profile: nudged)
      #expect((plain.sessions.map(\.kind) == shaped.sessions.map(\.kind)) == (week == 2), "week \(week)")
    }
  }

  @Test func applyingANudgeReplansOnlyForward() {
    let wednesday = calendar.date(byAdding: .day, value: 2, to: monday)!
    var plan = PlanGenerator.extend(nil, profile: Fixtures.athlete, fitness: 55, today: monday)
    var week = plan.weeks[0]
    if let index = week.sessions.firstIndex(where: { $0.date < wednesday }) { week.sessions[index].status = .completed }
    plan.update(week)
    let nudged = profile { $0.setAmount(2, for: .threshold); $0.setAmount(-2, for: .vo2max) }
    let replanned = PlanGenerator.regenerateCurrentWeek(plan, profile: nudged, fitness: 55, today: wednesday)
    let past = { (p: TrainingPlan) in p.weeks[0].sessions.filter { $0.date < wednesday } }
    #expect(past(replanned) == past(plan), "the past is never rewritten")
    #expect(replanned.weeks.count >= plan.weeks.count)
    let changes = PlanDayChange.changes(from: plan, to: replanned, from: wednesday, days: 28)
    #expect(!changes.isEmpty && changes.allSatisfy { $0.date >= wednesday })
  }

  @Test func biasSyncsWithTheProfileAndOldProfilesDecode() throws {
    let nudged = profile { $0.setAmount(-1, for: .strength); $0.setIntensity(-1, for: .vo2max) }
    let data = try JSONEncoder().encode(nudged)
    #expect(try JSONDecoder().decode(AthleteProfile.self, from: data) == nudged)
    #expect(String(decoding: data, as: UTF8.self).contains("\"vo2max\""))
    var plain = Fixtures.athlete
    plain.trainingBias = nil
    #expect(try JSONDecoder().decode(AthleteProfile.self, from: JSONEncoder().encode(plain)).trainingBias == nil)
  }

  @Test func stepsAreBounded() {
    var bias = TrainingBias()
    bias.setAmount(9, for: .threshold)
    bias.setAmount(5, for: .strength)
    bias.setIntensity(-7, for: .vo2max)
    bias.setIntensity(2, for: .endurance)
    #expect(bias.amount(.threshold) == 2 && bias.amount(.strength) == 1 && bias.intensity(.vo2max) == -2)
    #expect(bias.intensity(.endurance) == 0)
    bias.setAmount(0, for: .threshold)
    #expect(bias.nudges[.threshold] == nil)
  }
}

private extension PlannedSession {
  var workout: WorkoutTemplate? { kind.isRide ? WorkoutLibrary.template(id: kind.templateID) : nil }
}
