import Foundation
import Testing
@testable import ZephyrKit

/// Goldens for the rolling plan: extending from scratch and from existing plans over many weeks, regenerating the
/// current week, sample plans and the weeks that carry tests.
struct PlanGeneratorGoldenTests {
  init() { TestCatalog.load() }

  typealias G = PlanningGolden

  /// A time on a day: mornings, evenings and midnight, so "today" falls anywhere in it.
  static func time(_ rng: inout Golden.Seeded, on day: Date) -> Date {
    day.addingTimeInterval(Double(rng.pick([0, 7, 12, 18, 23]) * 3600 + rng.int(0...3) * 900))
  }

  @Test func extend() throws {
    var cases: [Golden.Case] = []
    var fixture = Fixtures.athlete
    fixture.updatedAt = G.stamp
    for (name, fitness) in [("fresh", 0.0), ("fit", 55.0), ("strong", 90.0)] {
      cases.append(Golden.Case("fixture-\(name)", input: goldenObject(["profile": fixture, "fitness": fitness, "today": G.monday]),
                               output: PlanGenerator.extend(nil, profile: fixture, fitness: fitness, today: G.monday)))
    }
    var rng = Golden.Seeded(state: 0x9E10_E001)
    for n in 0..<120 {
      let today = Self.time(&rng, on: G.day(rng.int(0...420)))
      let profile = G.randomProfile(&rng, around: G.calendar.startOfWeek(for: today))
      let fitness = rng.chance(0.2) ? Double(rng.int(0...4)) : Double(rng.int(0...1000)) / 10
      // From scratch, or from a plan anchored weeks before (cycles past the first, tests due).
      let anchor: Date? = rng.chance(0.5) ? G.calendar.startOfWeek(for: G.day(-7 * rng.int(1...30), from: today)) : nil
      let plan = anchor.map { TrainingPlan(anchor: $0, weeks: [], updatedAt: G.stamp) }
      cases.append(Golden.Case("seeded-\(n)", input: goldenObject(["profile": profile, "fitness": fitness, "today": today, "plan": plan]),
                               output: PlanGenerator.extend(plan, profile: profile, fitness: fitness, today: today)))
    }
    try Golden.check("planning/extend", cases)
  }

  struct Step: Codable {
    /// "extend", "regenerate" or "replan".
    let op: String
    let today: Date
    let fitness: Double
    let tired: Bool
    let profile: AthleteProfile?
  }

  /// A plan rolled forward a day or a week at a time: extended, regenerated after a settings change, and replanned
  /// with nothing ridden, as the app does across months.
  @Test func rolling() throws {
    var cases: [Golden.Case] = []
    var rng = Golden.Seeded(state: 0x9E10_E002)
    for n in 0..<36 {
      let start = G.randomMonday(&rng)
      var profile = G.randomProfile(&rng, around: start)
      profile.breaks = nil
      let initial = profile
      var fitness = Double(rng.int(0...800)) / 10
      var today = Self.time(&rng, on: G.day(rng.int(0...6), from: start))
      var steps: [Step] = []
      var plan: TrainingPlan?
      for _ in 0..<rng.int(8...16) {
        let op = rng.pick(["extend", "extend", "extend", "regenerate", "replan"])
        var changed: AthleteProfile?
        if op == "regenerate" {
          var next = G.randomProfile(&rng, around: G.calendar.startOfWeek(for: today))
          next.breaks = nil
          profile = next
          changed = next
        }
        let tired = op == "replan" && rng.chance(0.3)
        steps.append(Step(op: op, today: today, fitness: fitness, tired: tired, profile: changed))
        switch op {
        case "regenerate" where plan != nil:
          plan = PlanGenerator.regenerateCurrentWeek(plan!, profile: profile, fitness: fitness, today: today)
        case "replan":
          plan = PlanGenerator.extend(plan, profile: profile, fitness: fitness, today: today)
          if let week = plan?.week(containing: today) {
            plan?.update(Replanner.replan(week: week, activities: [], today: today, profile: profile, tired: tired).0)
          }
        default:
          plan = PlanGenerator.extend(plan, profile: profile, fitness: fitness, today: today)
        }
        today = Self.time(&rng, on: G.calendar.startOfDay(for: today).addingTimeInterval(Double(rng.pick([1, 2, 3, 7, 7, 7]) * 86_400)))
        fitness = max(0, fitness + Double(rng.int(-30...40)) / 10)
      }
      cases.append(Golden.Case("rolling-\(n)", input: goldenObject(["profile": initial, "steps": steps]), output: plan))
    }
    try Golden.check("planning/rolling", cases)
  }

  @Test func regenerate() throws {
    var cases: [Golden.Case] = []
    var rng = Golden.Seeded(state: 0x9E10_E003)
    for n in 0..<60 {
      let start = G.randomMonday(&rng)
      let before = G.randomProfile(&rng, around: start)
      let fitness = Double(rng.int(0...900)) / 10
      var plan = PlanGenerator.extend(TrainingPlan(anchor: G.day(-7 * rng.int(0...12), from: start), weeks: [], updatedAt: G.stamp),
                                      profile: before, fitness: fitness, today: start)
      let today = Self.time(&rng, on: G.day(rng.int(0...6), from: start))
      var week = plan.weeks.first { $0.start == G.calendar.startOfDay(for: start) }!
      for index in week.sessions.indices where week.sessions[index].date < today && rng.chance(0.6) {
        week.sessions[index].status = .completed
      }
      plan.update(week)
      plan.updatedAt = G.stamp
      let after = rng.chance(0.3) ? before : G.randomProfile(&rng, around: start)
      let newFitness = rng.chance(0.5) ? fitness : Double(rng.int(0...900)) / 10
      let replanned = PlanGenerator.regenerateCurrentWeek(plan, profile: after, fitness: newFitness, today: today)
      cases.append(Golden.Case("seeded-\(n)", input: goldenObject(["plan": plan, "profile": after, "fitness": newFitness, "today": today]),
                               output: goldenObject([
                                 "plan": replanned,
                                 "changes": PlanDayChange.changes(from: plan, to: replanned, from: today, days: 28).map(Self.change),
                               ])))
    }
    try Golden.check("planning/regenerate", cases)
  }

  static func change(_ change: PlanDayChange) -> [String: AnyEncodable] {
    goldenObject(["date": change.date, "before": change.before, "after": change.after, "sessionID": change.sessionID])
  }

  @Test func samples() throws {
    var cases: [Golden.Case] = []
    for focus in TrainingFocus.allCases {
      for hours in [3.0, 4, 5, 6, 7.5, 8, 10, 12, 15, 20] {
        for (label, start) in [("monday", G.monday), ("midweek", G.day(10).addingTimeInterval(15 * 3600)), ("dst", G.day(87))] {
          cases.append(Golden.Case("\(focus.rawValue)-\(hours)-\(label)",
                                   input: goldenObject(["focus": focus, "weeklyHours": hours, "start": start]),
                                   output: PlanGenerator.sample(focus: focus, weeklyHours: hours, start: start)))
        }
      }
    }
    try Golden.check("planning/samples", cases)
  }

  @Test func tests() throws {
    var cases: [Golden.Case] = []
    var rng = Golden.Seeded(state: 0x9E10_E004)
    for n in 0..<160 {
      var profile = AthleteProfile(updatedAt: G.stamp)
      profile.hasSmartTrainer = rng.chance(0.5)
      if rng.chance(0.3) { profile.plansTests = rng.chance(0.5) }
      if rng.chance(0.4) { profile.ftpOverride = Double(rng.int(150...320)) }
      let anchor = G.day(-7 * rng.int(0...4))
      let start = G.day(7 * rng.int(0...40))
      let position = Periodization.position(of: start, anchor: anchor)
      let fitness = Double(rng.int(0...12))
      let plan = TrainingPlan(anchor: anchor, weeks: [], updatedAt: G.stamp)
      let test = PlanGenerator.testWeek(position: position, fitness: fitness, profile: profile, plan: plan, start: start,
                                        calendar: .training)
      cases.append(Golden.Case("test-\(n)", input: goldenObject(["profile": profile, "anchor": anchor, "start": start, "fitness": fitness]),
                               output: goldenObject(["test": test])))
    }
    var fixture = Fixtures.athlete
    fixture.updatedAt = G.stamp
    let plan = PlanGenerator.extend(nil, profile: fixture, fitness: 55, today: G.monday)
    for week in plan.weeks {
      let recent = PlanGenerator.recentTemplates(before: week.start, in: plan, calendar: .training).sorted()
      cases.append(Golden.Case("recent-\(ISO8601.day(week.start, calendar: G.calendar))", input: goldenObject(["plan": plan, "start": week.start]),
                               output: recent))
    }
    try Golden.check("planning/tests", cases)
  }
}
