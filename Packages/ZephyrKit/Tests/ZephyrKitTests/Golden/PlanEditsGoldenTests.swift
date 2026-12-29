import Foundation
import Testing
@testable import ZephyrKit

/// Goldens for the rider's own edits: skip, move, schedule, custom swaps, another like this, milestones, and the
/// profile's nudges, breaks and check-ins.
struct PlanEditsGoldenTests {
  init() { TestCatalog.load() }

  typealias G = PlanningGolden

  /// The rider's own workouts the swap cases use; ReplanGoldenTests registers its own.
  static let customs = [
    CustomWorkout(id: "custom-g1", name: "VO2 fives", notation: "wu10 5x(3@115, 3@50) cd8", updatedAt: G.stamp),
    CustomWorkout(id: "custom-g2", name: "Long VO2", notation: "wu10 6x(3@115, 3@50) cd8", updatedAt: G.stamp),
    CustomWorkout(id: "custom-g3", name: "Spin", notation: "45@60", updatedAt: G.stamp),
    CustomWorkout(id: "custom-g4", name: "Over-unders", notation: "wu15 4x(2@95, 1@110, 2@95, 1@110, 4@55) cd10", updatedAt: G.stamp),
    CustomWorkout(id: "custom-g5", name: "Ramp it", notation: "wu10@40-75 ramp20@70-110 10@~60 cd8@60-40", updatedAt: G.stamp),
    CustomWorkout(id: "custom-g6", name: "Big day", notation: "wu10 3x(20@95, 5@55) 60@70 cd10", updatedAt: G.stamp),
  ]

  static func warning(_ w: CustomSwapPreview.Warning) -> [String: AnyEncodable] {
    switch w {
    case .hardDaysBackToBack(let neighbour, let before):
      goldenObject(["kind": "hardDaysBackToBack", "neighbour": neighbour, "before": before, "message": w.message])
    case .strengthDayBefore: goldenObject(["kind": "strengthDayBefore", "message": w.message])
    case .recoveryWeek: goldenObject(["kind": "recoveryWeek", "message": w.message])
    case .longerThanDay(let minutes, let day):
      goldenObject(["kind": "longerThanDay", "minutes": minutes, "weekday": day.rawValue, "message": w.message])
    case .tomorrowEases: goldenObject(["kind": "tomorrowEases", "message": w.message])
    }
  }

  static func error(_ error: Error) -> [String: AnyEncodable] {
    guard let e = error as? PlanEditError else { return goldenObject(["message": "\(error)"]) }
    let reason: [String: AnyEncodable] = switch e {
    case .notPlanned(let name): goldenObject(["kind": "notPlanned", "name": name])
    case .notThisWeek: goldenObject(["kind": "notThisWeek"])
    case .inThePast: goldenObject(["kind": "inThePast"])
    case .hardDaysBackToBack(let neighbour): goldenObject(["kind": "hardDaysBackToBack", "neighbour": neighbour])
    case .noTime(let minutes, let day): goldenObject(["kind": "noTime", "minutes": minutes, "weekday": day.rawValue])
    case .unknownWorkout: goldenObject(["kind": "unknownWorkout"])
    }
    return goldenObject(["error": reason, "message": e.localizedDescription])
  }

  static func attempt(_ edit: () throws -> TrainingWeek) -> [String: AnyEncodable] {
    do { return goldenObject(["week": try edit()]) } catch { return Self.error(error) }
  }

  static func side(_ s: CustomSwapPreview.Side) -> [String: AnyEncodable] {
    goldenObject(["name": s.name, "tss": s.tss, "minutes": s.minutes, "isKey": s.isKey, "zoneSeconds": s.zoneSeconds])
  }

  static func preview(_ p: CustomSwapPreview) -> [String: AnyEncodable] {
    goldenObject([
      "planned": side(p.planned), "replacement": side(p.replacement), "weekTSSBefore": p.weekTSSBefore, "weekTSSAfter": p.weekTSSAfter,
      "weekTarget": p.weekTarget, "warnings": p.warnings.map(warning), "zoneDeltaSeconds": p.zoneDeltaSeconds,
    ])
  }

  @Test func edits() throws {
    WorkoutLibrary.register(Self.customs)
    var cases: [Golden.Case] = []
    var rng = Golden.Seeded(state: 0x9E10_A001)
    let templates = WorkoutLibrary.all.filter { $0.test == nil } + Self.customs.compactMap(\.template)
    for n in 0..<180 {
      let start = G.randomMonday(&rng)
      let profile = G.randomProfile(&rng, around: start)
      var week = G.randomWeek(&rng, profile: profile, start: start)
      // Some sessions already done, skipped or swapped, as a week in progress has them.
      for index in week.sessions.indices where rng.chance(0.15) {
        week.sessions[index].status = rng.pick([.completed, .skipped, .missed])
      }
      let today = G.day(rng.int(-1...5), from: start).addingTimeInterval(Double(rng.pick([0, 9, 20]) * 3600))
      guard !week.sessions.isEmpty else { continue }
      let session = rng.pick(week.sessions)
      let day = G.day(rng.int(-1...8), from: start).addingTimeInterval(Double(rng.pick([0, 10]) * 3600))
      let template = rng.pick(templates)
      let reason = rng.pick(["", "Away for work", "Asked"])
      let schedule: [String: AnyEncodable]
      do {
        let result = try PlanEdits.schedule(template, on: day, in: week, profile: profile, today: today, now: G.stamp)
        schedule = goldenObject(["week": result.week, "sessionID": result.sessionID, "warnings": result.warnings.map(Self.warning)])
      } catch {
        schedule = Self.error(error)
      }
      let moved = Self.attempt { try PlanEdits.move(session.id, to: day, in: week, profile: profile, today: today, reason: reason, now: G.stamp) }
      let preview = CustomSwap.preview(template, for: session, in: week, profile: profile)
      let swapped = CustomSwap.apply(template, to: session.id, in: week, profile: profile, now: G.stamp)
      let variant = session.kind.variant ?? .outdoor
      let minutes = rng.int(3...24) * 10
      let current = WorkoutLibrary.template(id: session.kind.templateID)
      cases.append(Golden.Case("edit-\(n)", input: goldenObject([
        "week": week, "profile": profile, "today": today, "session": session.id, "day": day, "template": template.id, "reason": reason,
        "minutes": minutes,
      ]), output: goldenObject([
        "skip": Self.attempt { try PlanEdits.skip(session.id, in: week, reason: reason) },
        "move": moved,
        "moveReverted": (try? PlanEdits.move(session.id, to: day, in: week, profile: profile, today: today, reason: reason, now: G.stamp))
          .map { SwapAdvisor.revert(session.id, in: $0) },
        "schedule": schedule,
        "preview": Self.preview(preview),
        "swapped": swapped,
        "swappedReverted": SwapAdvisor.revert(session.id, in: swapped),
        "alternatives": current.map { WorkoutSuggester.alternatives(to: $0, minutes: minutes, variant: variant).map(\.id) },
        "next": current.flatMap { WorkoutSuggester.next(after: $0, minutes: minutes, variant: variant)?.id },
      ])))
    }
    try Golden.check("planning/edits", cases)
  }

  /// The existing tests' custom swap previews, on hand-built weeks.
  @Test func customSwaps() throws {
    WorkoutLibrary.register(Self.customs)
    var cases: [Golden.Case] = []
    func ride(_ id: String, on offset: Int, key: Bool, tss: Double = 50, minutes: Int = 60) -> PlannedSession {
      let template = WorkoutLibrary.templates(in: key ? .threshold : .endurance)[0]
      return PlannedSession(id: id, date: G.day(offset), kind: .ride(templateID: template.id, variant: .indoor), plannedTSS: tss,
                            durationMinutes: minutes, isKey: key)
    }
    func week(_ sessions: [PlannedSession], phase: TrainingPhase = .build) -> TrainingWeek {
      TrainingWeek(start: G.monday, phase: phase, cycle: 1, weekInCycle: 2, targetTSS: 450, sessions: sessions)
    }
    let lift = PlannedSession(id: "lift", date: G.day(0), kind: .strength(templateID: "str-a"), plannedTSS: 25, durationMinutes: 45, isKey: false)
    let easy = ride("easy", on: 1, key: false), key = ride("key", on: 2, key: true, tss: 80), tomorrow = ride("tomorrow", on: 3, key: false)
    let light = ride("light", on: 2, key: false, tss: 30)
    let profile = { var p = Fixtures.athlete; p.updatedAt = G.stamp; return p }()
    let scenarios: [(String, String, PlannedSession, TrainingWeek)] = [
      ("load-and-zones", "custom-g1", ride("e", on: 2, key: false, tss: 45), week([ride("e", on: 2, key: false, tss: 45)])),
      ("back-to-back", "custom-g1", easy, week([lift, easy, key])),
      ("recovery-week", "custom-g2", easy, week([easy, tomorrow], phase: .recovery)),
      ("tomorrow-eases", "custom-g1", light, week([light, tomorrow])),
      ("free-day", "custom-g3", easy, week([easy])),
      ("on-strength", "custom-g4", lift, week([lift, easy, key])),
      ("ramp", "custom-g5", easy, week([easy, key])),
      ("too-long", "custom-g6", easy, week([easy])),
    ]
    for (name, id, session, week) in scenarios {
      let template = WorkoutLibrary.template(id: id)!
      let swapped = CustomSwap.apply(template, to: session.id, in: week, profile: profile, now: G.stamp)
      let twice = CustomSwap.apply(WorkoutLibrary.template(id: "custom-g3")!, to: session.id, in: swapped, profile: profile, now: G.stamp)
      cases.append(Golden.Case(name, input: goldenObject(["template": id, "session": session.id, "week": week, "profile": profile]),
                               output: goldenObject([
                                 "preview": Self.preview(CustomSwap.preview(template, for: session, in: week, profile: profile)),
                                 "swapped": swapped, "twice": twice, "reverted": SwapAdvisor.revert(session.id, in: twice),
                               ])))
    }
    for template in Self.customs.compactMap(\.template) + WorkoutLibrary.families {
      cases.append(Golden.Case("zones-\(template.id)", input: goldenObject(["template": template.id]), output: goldenObject([
        "indoor": template.zoneSeconds(for: .indoor), "outdoor": template.zoneSeconds(for: .outdoor),
      ])))
    }
    try Golden.check("planning/custom-swaps", cases)
  }

  @Test func milestones() throws {
    var cases: [Golden.Case] = []
    var rng = Golden.Seeded(state: 0x9E10_A002)
    for n in 0..<60 {
      let start = G.randomMonday(&rng)
      let profile = G.randomProfile(&rng, around: start)
      var plan = PlanGenerator.extend(TrainingPlan(anchor: G.day(-7 * rng.int(0...10), from: start), weeks: [], updatedAt: G.stamp),
                                      profile: profile, fitness: Double(rng.int(0...800)) / 10, today: start)
      plan.updatedAt = G.stamp
      let today = G.day(rng.int(0...27), from: start).addingTimeInterval(Double(rng.pick([0, 12]) * 3600))
      let next = BlockMilestone.next(in: plan, today: today)
      cases.append(Golden.Case("milestone-\(n)", input: goldenObject(["plan": plan, "today": today]), output: goldenObject([
        "kind": next.map { $0.kind == .test ? "test" : "recoveryWeek" }, "date": next?.date, "name": next?.name, "sessionID": next?.sessionID,
      ])))
    }
    let base = TrainingWeek(start: G.monday, phase: .base, cycle: 1, weekInCycle: 1, targetTSS: 300, sessions: [
      PlannedSession(id: "s0", date: G.monday, kind: .ride(templateID: "end-90", variant: .outdoor), plannedTSS: 60, durationMinutes: 90, isKey: false),
    ])
    let local = TrainingPlan(anchor: G.monday, weeks: [base], updatedAt: G.stamp)
    var other = local
    other.weeks[0].sessions[0].plannedTSS = 61
    let empty = TrainingPlan(anchor: G.monday, weeks: [], updatedAt: G.stamp)
    for (name, l, r) in [("differ", local, other), ("same", local, local), ("empty-remote", local, empty), ("empty-local", empty, other)] {
      let summary = PlanChoice.summary(l)
      cases.append(Golden.Case("choice-\(name)", input: goldenObject(["local": l, "remote": r]), output: goldenObject([
        "needed": PlanChoice.needed(local: l, remote: [SyncRecord(kind: .plan, id: r.id, updatedAt: G.stamp, deleted: false,
                                                                  payload: try JSONValue(encoding: r))]) != nil,
        "weeks": summary.weeks, "sessions": summary.sessions, "from": summary.from,
      ])))
    }
    try Golden.check("planning/milestones", cases)
  }

  /// The profile's planning helpers as sequences of calls: nudges, breaks, check-ins and the limiter.
  @Test func profile() throws {
    var cases: [Golden.Case] = []
    var rng = Golden.Seeded(state: 0x9E10_A003)
    for n in 0..<120 {
      var bias = TrainingBias()
      var steps: [[String: AnyEncodable]] = []
      var states: [TrainingBias] = []
      for _ in 0..<rng.int(1...6) {
        let focus = rng.pick(NudgeFocus.allCases)
        switch rng.int(0...2) {
        case 0:
          let step = rng.int(-4...4)
          bias.setAmount(step, for: focus)
          steps.append(goldenObject(["op": "amount", "focus": focus, "step": step]))
        case 1:
          let step = rng.int(-4...4)
          bias.setIntensity(step, for: focus)
          steps.append(goldenObject(["op": "intensity", "focus": focus, "step": step]))
        default:
          let until: Date? = rng.chance(0.7) ? G.day(7 * rng.int(0...4)) : nil
          bias.setUntil(until)
          steps.append(goldenObject(["op": "until", "until": until]))
        }
        states.append(bias)
      }
      let week = G.day(7 * rng.int(0...5))
      let limiter: NudgeFocus? = rng.chance(0.7) ? rng.pick(NudgeFocus.allCases) : nil
      cases.append(Golden.Case("bias-\(n)", input: goldenObject(["steps": steps, "week": week, "limiter": limiter]), output: goldenObject([
        "states": states, "summary": bias.summary, "neutral": bias.isNeutral, "active": bias.active(on: week),
        "leaning": bias.leaning(on: limiter),
        "blockEnd": TrainingBias.blockEnd(anchor: G.day(-7 * (n % 9)), today: week),
      ])))
    }
    for n in 0..<120 {
      var profile = AthleteProfile(updatedAt: G.stamp)
      var steps: [[String: AnyEncodable]] = []
      var states: [AthleteProfile] = []
      var day = 0
      for _ in 0..<rng.int(1...8) {
        day += rng.int(0...9)
        let at = G.day(day).addingTimeInterval(Double(rng.pick([0, 9, 23]) * 3600))
        switch rng.int(0...4) {
        case 0:
          let reason = rng.pick(BreakReason.allCases)
          profile.startBreak(reason, on: at)
          steps.append(goldenObject(["op": "startBreak", "reason": reason, "when": at]))
        case 1:
          profile.endBreak(on: at)
          steps.append(goldenObject(["op": "endBreak", "when": at]))
        case 2:
          let feeling = rng.pick(Feeling.allCases)
          profile.checkIn(feeling, on: at)
          steps.append(goldenObject(["op": "checkIn", "feeling": feeling.rawValue, "when": at]))
        case 3:
          let answer = rng.pick(Soreness.allCases)
          profile.recordSoreness(answer, on: at)
          steps.append(goldenObject(["op": "soreness", "answer": answer.rawValue, "when": at]))
        default:
          let focus = rng.pick(NudgeFocus.allCases)
          let until = G.day(day + rng.int(-3...10))
          profile.trainsLimiter = true
          profile.limiterFocus = focus
          profile.limiterUntil = until
          let ended = profile.endLimiterIfBlockOver(today: at)
          steps.append(goldenObject(["op": "limiter", "focus": focus, "until": until, "when": at, "ended": ended]))
        }
        states.append(profile)
      }
      let today = G.day(day + rng.int(0...10))
      let ramp = profile.returnRamp()
      cases.append(Golden.Case("profile-\(n)", input: goldenObject(["steps": steps, "today": today]), output: goldenObject([
        "states": states.map { goldenObject(["breaks": $0.breaks, "checkIns": $0.checkIns, "soreness": $0.soreness,
                                             "trainsLimiter": $0.trainsLimiter, "limiterFocus": $0.limiterFocus,
                                             "limiterUntil": $0.limiterUntil, "limiterEnded": $0.limiterEnded]) },
        "breakDays": profile.breakDays(through: today).sorted(),
        "active": profile.activeBreak(on: today), "ongoing": profile.ongoingBreak,
        "ramp": ramp.map { r in goldenObject([
          "start": r.start, "daysOff": r.daysOff, "length": r.length, "startShare": r.startShare,
          "shares": (-1...22).map { r.share(on: G.day($0, from: r.start)) }, "easy": (-1...22).map { r.isEasy(G.day($0, from: r.start)) },
          "scaled": r.scaled(500, weekStart: G.calendar.startOfWeek(for: r.start)),
          "covers": (-4...4).map { r.covers(weekStart: G.calendar.startOfWeek(for: G.day(7 * $0, from: r.start))) },
        ]) },
        "feeling": profile.feeling(on: today)?.rawValue, "limiter": profile.limiter(on: today),
      ])))
    }
    try Golden.check("planning/profile", cases)
  }
}
