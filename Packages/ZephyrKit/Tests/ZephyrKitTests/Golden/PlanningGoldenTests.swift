import Foundation
import Testing
@testable import ZephyrKit

/// Goldens for periodization and the week planner: cycle positions, load targets, counts, picks and whole weeks.
struct PlanningGoldenTests {
  init() { TestCatalog.load() }

  typealias G = PlanningGolden

  @Test func periodization() throws {
    var cases: [Golden.Case] = []
    var rng = Golden.Seeded(state: 0x9E10_D001)
    for n in 0..<120 {
      let anchor = G.day(rng.int(-20...20))
      let start = G.calendar.startOfWeek(for: G.day(rng.int(-30...400)))
      cases.append(Golden.Case("position-\(n)", input: goldenObject(["anchor": anchor, "weekStart": start]),
                               output: G.Position(Periodization.position(of: start, anchor: anchor))))
    }
    for n in 0..<200 {
      let profile = G.randomProfile(&rng)
      let position = G.position(rng.int(1...8), rng.int(1...4))
      let fitness = rng.chance(0.2) ? Double(rng.int(0...5)) : Double(rng.int(0...1200)) / 10
      cases.append(Golden.Case("target-\(n)", input: goldenObject(["position": G.Position(position), "fitness": fitness, "profile": profile]),
                               output: Periodization.targetTSS(position: position, fitness: fitness, profile: profile)))
    }
    var counts: [String: Int] = [:]
    for phase in TrainingPhase.allCases {
      for focus in TrainingFocus.allCases {
        for cycle in 1...4 {
          for days in 0...7 {
            counts["\(phase.rawValue)|\(focus.rawValue)|\(cycle)|\(days)"] =
              Periodization.keySessionCount(for: phase, focus: focus, cycle: cycle, availableDays: days)
          }
        }
      }
    }
    var strength: [String: Int] = [:]
    for phase in TrainingPhase.allCases {
      for perWeek in 0...3 {
        var profile = AthleteProfile(updatedAt: G.stamp)
        profile.strengthPerWeek = perWeek
        strength["\(phase.rawValue)|\(perWeek)"] = Periodization.strengthCount(for: phase, profile: profile)
      }
    }
    var categories: [String: [WorkoutCategory]] = [:]
    var starting: [String: Double] = [:]
    var quality: [String: Int] = [:]
    for focus in TrainingFocus.allCases {
      for phase in TrainingPhase.allCases { categories["\(focus.rawValue)|\(phase.rawValue)"] = Periodization.keyCategories(focus: focus, phase: phase) }
      starting[focus.rawValue] = Periodization.startingTSSPerHour(focus: focus)
      for gap in ComebackBreak.allCases { starting["\(focus.rawValue)|\(gap.rawValue)"] = Periodization.startingTSSPerHour(focus: focus, comeback: gap) }
      quality[focus.rawValue] = WeekPlanner.qualityMinutes(focus: focus)
    }
    let fitnesses = (0...30).map { Double($0) * 4.5 }
    let statuses = Dictionary(uniqueKeysWithValues: TrainingFocus.allCases.flatMap { focus in
      fitnesses.indices.map { ("\(focus.rawValue)|\($0)", TrainingStatus.of(fitness: fitnesses[$0], focus: focus).rawValue) }
    })
    cases.append(Golden.Case("tables", input: goldenObject(["fitnesses": fitnesses]), output: goldenObject([
      "keySessionCount": counts, "strengthCount": strength, "keyCategories": categories, "startingTSSPerHour": starting,
      "qualityMinutes": quality, "rampPoints": fitnesses.map(Periodization.rampPoints), "trainingStatus": statuses,
      "weeklyFitnessResponse": Periodization.weeklyFitnessResponse,
    ])))
    try Golden.check("planning/periodization", cases)
  }

  struct WeekInput: Encodable {
    let weekStart: Date
    let position: PlanningGolden.Position
    let targetTSS: Double
    let profile: AthleteProfile
    let avoiding: [String]
    let test: FitnessTest?
    let status: String
  }

  static func plan(_ input: WeekInput, _ position: CyclePosition) -> TrainingWeek {
    WeekPlanner.plan(weekStart: input.weekStart, position: position, targetTSS: input.targetTSS, profile: input.profile,
                     avoiding: Set(input.avoiding), test: input.test, status: TrainingStatus(rawValue: input.status)!)
  }

  /// Weeks from the existing tests' riders and positions, then seeded riders at every position.
  @Test func weeks() throws {
    var cases: [Golden.Case] = []
    func add(_ name: String, start: Date = G.monday, _ position: CyclePosition, target: Double, profile: AthleteProfile,
             avoiding: [String] = [], test: FitnessTest? = nil, status: TrainingStatus = .trained) {
      let input = WeekInput(weekStart: start, position: G.Position(position), targetTSS: target, profile: profile,
                            avoiding: avoiding.sorted(), test: test, status: status.rawValue)
      cases.append(Golden.Case(name, input: input, output: Self.plan(input, position)))
    }
    var fixture = Fixtures.athlete
    fixture.updatedAt = G.stamp
    for cycle in 1...4 {
      for week in 1...4 { add("fixture-\(cycle)-\(week)", G.position(cycle, week), target: 450, profile: fixture) }
    }
    for focus in TrainingFocus.allCases {
      var rider = fixture
      rider.focus = focus
      for (cycle, week) in [(1, 1), (1, 3), (1, 4), (2, 2), (3, 1), (3, 3)] {
        for status in [TrainingStatus.trained, .lessTrained] {
          add("focus-\(focus.rawValue)-\(cycle)-\(week)-\(status.rawValue)", G.position(cycle, week), target: 400, profile: rider, status: status)
        }
      }
    }
    var short = fixture
    short.availability = [.monday: 0, .tuesday: 45, .wednesday: 30, .thursday: 45, .friday: 30, .saturday: 120, .sunday: 60]
    add("short-days", G.position(2, 2), target: 300, profile: short)
    var even = fixture
    even.availability = [.monday: 0, .tuesday: 60, .wednesday: 60, .thursday: 60, .friday: 60, .saturday: 60, .sunday: 180]
    add("even-trained", G.position(1, 3), target: 400, profile: even)
    add("even-less-trained", G.position(1, 3), target: 400, profile: even, status: .lessTrained)
    for test in FitnessTest.allCases { add("test-\(test.rawValue)", G.position(3, 1), target: 450, profile: fixture, test: test) }
    var durable = AthleteProfile(weightKg: 62, ftpOverride: 290, updatedAt: G.stamp)
    durable.availability[.saturday] = 240
    add("durability", start: Date(timeIntervalSince1970: 1_780_000_000), G.position(4, 3), target: 500, profile: durable,
        test: .aerobicDurability)
    var back = fixture
    back.breaks = [PlanBreak(reason: .sick, start: G.day(-10), end: G.monday)]
    add("return-ramp", G.position(1, 3), target: 500, profile: back)
    add("return-ramp-test", G.position(3, 1), target: 450, profile: back, test: .ramp)
    add("return-ramp-over", start: G.day(21), G.position(1, 3), target: 500, profile: back)
    var limited = fixture
    limited.trainsLimiter = true
    for focus in NudgeFocus.allCases {
      limited.limiterFocus = focus
      for week in 1...4 { add("limiter-\(focus.rawValue)-\(week)", G.position(2, week), target: 450, profile: limited) }
    }
    for (index, bias) in ZoneNudgeTests.extremes.enumerated() {
      for focus in TrainingFocus.allCases {
        var nudged = fixture
        nudged.focus = focus
        nudged.trainingBias = bias
        for week in [1, 3, 4] { add("extreme-\(index)-\(focus.rawValue)-\(week)", G.position(2, week), target: 450, profile: nudged) }
      }
    }
    for focus in [NudgeFocus.threshold, .vo2max, .anaerobic] {
      for step in [-2, -1, 1, 2] {
        var nudged = fixture
        var bias = TrainingBias()
        bias.setAmount(step, for: focus)
        bias.setIntensity(step, for: focus)
        nudged.trainingBias = bias
        for cycle in 1...4 {
          for week in 1...4 { add("nudge-\(focus.rawValue)\(step)-\(cycle)-\(week)", G.position(cycle, week), target: 450, profile: nudged) }
        }
      }
    }
    var rng = Golden.Seeded(state: 0x9E10_D002)
    let ids = WorkoutLibrary.all.map(\.id)
    for n in 0..<260 {
      let start = G.randomMonday(&rng)
      let profile = G.randomProfile(&rng, around: start)
      let avoiding = (0..<rng.int(0...8)).map { _ in rng.pick(ids) }
      add("seeded-\(n)", start: start, G.position(rng.int(1...8), rng.int(1...4)), target: Double(rng.int(10...90) * 10), profile: profile,
          avoiding: avoiding, test: rng.chance(0.25) ? rng.pick(FitnessTest.allCases) : nil, status: rng.chance(0.5) ? .trained : .lessTrained)
    }
    try Golden.check("planning/weeks", cases)
  }

  /// The planner's pick, long ride and strength pool on their own, over seeded arguments.
  @Test func picks() throws {
    var cases: [Golden.Case] = []
    var rng = Golden.Seeded(state: 0x9E10_D003)
    let families = Array(Set(WorkoutLibrary.all.map(\.family))).sorted()
    for n in 0..<300 {
      let category = rng.pick(WorkoutCategory.allCases.filter { $0 != .test })
      let max = rng.int(2...30) * 10
      let desired = rng.int(2...30) * 10
      let variant: RideVariant = rng.chance(0.5) ? .indoor : .outdoor
      let seed = rng.int(-5...80)
      let avoid = (0..<rng.int(0...6)).map { _ in rng.pick(families) }.sorted()
      let intensity = rng.int(-2...2)
      let picked = WeekPlanner.pick(category, max: max, desired: desired, variant: variant, seed: seed, avoid: Set(avoid), intensity: intensity)
      cases.append(Golden.Case("pick-\(n)", input: goldenObject([
        "category": category, "max": max, "desired": desired, "variant": variant, "seed": seed, "avoid": avoid, "intensity": intensity,
      ]), output: goldenObject(["id": picked?.id])))
    }
    for n in 0..<150 {
      let profile = G.randomProfile(&rng)
      let position = G.position(rng.int(1...8), rng.int(1...4))
      let max = rng.int(6...30) * 10
      let desired = rng.int(6...30) * 10
      let seed = rng.int(0...80)
      let test: FitnessTest? = rng.chance(0.3) ? .aerobicDurability : nil
      let sprints = rng.chance(0.3)
      let avoid = (0..<rng.int(0...4)).map { _ in rng.pick(families) }.sorted()
      let long = WeekPlanner.longRide(position: position, profile: profile, test: test, max: max, desired: desired, seed: seed,
                                      avoid: Set(avoid), sprints: sprints)
      cases.append(Golden.Case("long-\(n)", input: goldenObject([
        "profile": profile, "position": G.Position(position), "test": test, "max": max, "desired": desired, "seed": seed,
        "avoid": avoid, "sprints": sprints,
      ]), output: goldenObject([
        "id": long?.id,
        "strengthPool": WeekPlanner.strengthTemplates(for: position, profile: profile).map(\.id),
        "durability": DurabilityWork.template(for: profile, max: max)?.id,
      ])))
    }
    try Golden.check("planning/picks", cases)
  }
}
