import Foundation
import Testing
@testable import ZephyrKit

/// Goldens for the replanner and readiness advice: every trigger the tests cover, then seeded weeks and rides.
struct ReplanGoldenTests {
  init() { TestCatalog.load() }

  typealias G = PlanningGolden

  struct ReplanInput: Encodable {
    let week: TrainingWeek
    let activities: [Activity]
    let today: Date
    let profile: AthleteProfile
    let tired: Bool
    let readiness: String?
  }

  static func replan(_ input: ReplanInput) -> [String: AnyEncodable] {
    let (week, changes) = Replanner.replan(
      week: input.week, activities: input.activities, today: input.today, profile: input.profile, tired: input.tired,
      readiness: input.readiness.flatMap(Readiness.Level.init(rawValue:)))
    return goldenObject(["week": week, "changes": changes.map(G.change)])
  }

  static var fixture: AthleteProfile {
    var profile = Fixtures.athlete
    profile.updatedAt = G.stamp
    return profile
  }

  static func build(_ profile: AthleteProfile = ReplanGoldenTests.fixture, weekInCycle: Int = 3, start: Date = G.monday) -> TrainingWeek {
    WeekPlanner.plan(weekStart: start, position: G.position(1, weekInCycle), targetTSS: 500, profile: profile)
  }

  /// The scenarios of PlanningTests, PlanBreakTests, ReplanFromRidesTests, EventPlanTests, CustomWorkoutTests and
  /// ReadinessAdviceTests, each replanned.
  @Test func scenarios() throws {
    var cases: [Golden.Case] = []
    func add(_ name: String, _ week: TrainingWeek, _ activities: [Activity] = [], today: Date, profile: AthleteProfile = ReplanGoldenTests.fixture,
             tired: Bool = false, readiness: String? = nil) {
      let input = ReplanInput(week: week, activities: activities, today: today, profile: profile, tired: tired, readiness: readiness)
      cases.append(Golden.Case(name, input: input, output: Self.replan(input)))
    }
    let week = Self.build()
    let keys = week.sessions.filter(\.isKey).sorted { $0.date < $1.date }
    let key = keys[0]
    let rides = week.sessions.filter(\.kind.isRide).sorted { $0.date < $1.date }
    let easy = week.sessions.first { $0.kind.isRide && !$0.isKey }!
    let pairs = keys.compactMap { key -> (PlannedSession, PlannedSession)? in
      let before = G.day(-1, from: key.date)
      return week.sessions.first { $0.kind.isRide && !$0.isKey && G.calendar.isDate($0.date, inSameDayAs: before) }.map { (key, $0) }
    }
    let ride = { (s: PlannedSession, day: Date, minutes: Int, tss: Double) in
      G.ride("z", at: day.addingTimeInterval(18 * 3600), minutes: minutes, tss: tss, session: s.id)
    }
    add("missed-key", week, today: G.day(1, from: key.date))
    add("completed", Self.build(weekInCycle: 1), [Activity(id: "x", source: .strava, name: "Ride", sport: .ride,
                                                        startDate: rides[0].date.addingTimeInterval(18 * 3600), durationSec: 3600, tss: 60)],
        today: G.day(2, from: rides[0].date))
    let dayBefore = G.day(-1, from: key.date)
    add("extra-ride", week, [G.ride("extra", at: dayBefore.addingTimeInterval(8 * 3600), minutes: 120, tss: 120)],
        today: dayBefore.addingTimeInterval(20 * 3600))
    add("tired", week, today: key.date.addingTimeInterval(3600), tired: true)
    add("tired-no-key", week, today: easy.date.addingTimeInterval(3600), tired: true)
    add("readiness-recover", week, today: key.date.addingTimeInterval(7 * 3600), readiness: "recover")
    var sick = Self.fixture
    sick.startBreak(.sick, on: G.day(2).addingTimeInterval(9 * 3600))
    add("sick", week, today: G.day(4).addingTimeInterval(9 * 3600), profile: sick)
    var away = sick
    away.startBreak(.travelling, on: G.day(3))
    away.endBreak(on: G.day(5))
    add("away-ended", week, today: G.day(5).addingTimeInterval(9 * 3600), profile: away)
    let later = rides.last { !G.calendar.isDate($0.date, inSameDayAs: rides[0].date) }!
    add("ridden-for-another-day", week, [ride(later, rides[0].date, later.durationMinutes, later.plannedTSS)],
        today: rides[0].date.addingTimeInterval(20 * 3600))
    if let (pairKey, pairEasy) = pairs.first {
      add("overdone", week, [ride(pairEasy, pairEasy.date, 90, max(110, pairEasy.plannedTSS * 2))],
          today: pairEasy.date.addingTimeInterval(20 * 3600))
      _ = pairKey
      add("race-on-easy-day", week, [G.ride("race", at: pairEasy.date.addingTimeInterval(18 * 3600), minutes: 30, tss: 55, race: true)],
          today: pairEasy.date.addingTimeInterval(20 * 3600))
    }
    add("as-planned", week, [ride(key, key.date, key.durationMinutes, key.plannedTSS)], today: key.date.addingTimeInterval(20 * 3600))
    let cut = ride(key, key.date, 15, key.plannedTSS * 0.25)
    add("cut-short", week, [cut], today: key.date.addingTimeInterval(20 * 3600))
    let (once, _) = Replanner.replan(week: week, activities: [cut], today: key.date.addingTimeInterval(20 * 3600), profile: Self.fixture)
    add("cut-short-again", once, [cut], today: key.date.addingTimeInterval(20 * 3600))
    var inside = ride(key, key.date, key.durationMinutes, key.plannedTSS)
    inside.sessionTSS = key.plannedTSS * 0.25
    add("workout-cut-inside-ride", week, [inside], today: key.date.addingTimeInterval(20 * 3600))
    var around = ride(key, key.date, 150, max(110, key.plannedTSS * 2))
    around.sessionTSS = key.plannedTSS
    add("free-ride-round-workout", week, [around], today: key.date.addingTimeInterval(20 * 3600))
    let raceKey = G.ride("race", at: key.date.addingTimeInterval(18 * 3600), minutes: key.durationMinutes, tss: key.plannedTSS,
                         session: key.id, race: true)
    add("race-stands-in", week, [raceKey], today: key.date.addingTimeInterval(20 * 3600))
    let followed = week.sessions.filter { $0.kind.isRide && !$0.isKey }.sorted { $0.date < $1.date }.first { s in
      week.sessions.contains { $0.kind.isRide && G.calendar.isDate($0.date, inSameDayAs: s.date.addingTimeInterval(86_400)) }
    }!
    var long = G.ride("z", at: followed.date.addingTimeInterval(9 * 3600), minutes: followed.durationMinutes + 120,
                      tss: followed.plannedTSS + 120, session: followed.id)
    long.sessionTSS = followed.plannedTSS
    add("long-free-ride", week, [long], today: followed.date.addingTimeInterval(20 * 3600))
    long.durationSec = (followed.durationMinutes + 20) * 60
    long.tss = followed.plannedTSS + 12
    add("short-free-ride", week, [long], today: followed.date.addingTimeInterval(20 * 3600))
    let lift = week.sessions.first(where: \.kind.isStrength)
    if let lift {
      add("strength-done", week, [G.strength("s", at: lift.date.addingTimeInterval(10 * 3600), template: lift.kind.templateID)],
          today: lift.date.addingTimeInterval(20 * 3600))
    }
    // A harder custom swap ridden as written eases tomorrow.
    let vo2 = CustomWorkout(id: "custom-golden-vo2", name: "VO2 fives", notation: "wu10 5x(3@115, 3@50) cd8", updatedAt: G.stamp)
    WorkoutLibrary.register([vo2])
    let custom = vo2.template!
    let swapped = CustomSwap.apply(custom, to: easy.id, in: week, profile: Self.fixture, now: G.stamp)
    add("custom-swap-ridden", swapped, [G.ride("v", at: easy.date.addingTimeInterval(18 * 3600), minutes: custom.durationMinutes(for: .indoor),
                                               tss: custom.tss(for: .indoor), session: easy.id)],
        today: easy.date.addingTimeInterval(20 * 3600))
    // Harder nudges pause after a tired day.
    var harder = Self.fixture
    var bias = TrainingBias()
    for focus in [NudgeFocus.vo2max, .threshold, .anaerobic] { bias.setIntensity(2, for: focus) }
    harder.trainingBias = bias
    let nudged = Self.build(harder)
    if let first = nudged.sessions.filter({ $0.nudgedHarder == true }).min(by: { $0.date < $1.date }) {
      let tiredDay = first.date.addingTimeInterval(-86_400 + 8 * 3600)
      var checked = harder
      checked.checkIn(.tired, on: tiredDay)
      add("harder-paused", nudged, today: tiredDay, profile: checked)
      add("harder-kept", nudged, today: tiredDay, profile: harder)
      add("harder-low-readiness", nudged, today: first.date.addingTimeInterval(7 * 3600), profile: harder, readiness: "recover")
    }
    try Golden.check("planning/replan-scenarios", cases)
  }

  @Test func seeded() throws {
    var cases: [Golden.Case] = []
    var rng = Golden.Seeded(state: 0x9E10_F001)
    for n in 0..<220 {
      let start = G.randomMonday(&rng)
      let profile = G.randomProfile(&rng, around: start)
      let week = G.randomWeek(&rng, profile: profile, start: start)
      let today = G.day(rng.int(0...7), from: start).addingTimeInterval(Double(rng.pick([0, 8, 13, 21]) * 3600))
      let activities = G.randomActivities(&rng, for: week, through: today)
      let input = ReplanInput(week: week, activities: activities, today: today, profile: profile, tired: rng.chance(0.25),
                              readiness: rng.chance(0.3) ? rng.pick(["ready", "steady", "recover"]) : nil)
      cases.append(Golden.Case("seeded-\(n)", input: input, output: Self.replan(input)))
    }
    try Golden.check("planning/replan-seeded", cases)
  }

  /// The verdict, the free part and recovery need over seeded rides and sessions.
  @Test func verdicts() throws {
    var cases: [Golden.Case] = []
    var rng = Golden.Seeded(state: 0x9E10_F002)
    for n in 0..<200 {
      let planned = Double(rng.int(4...40) * 5)
      let minutes = rng.int(3...24) * 10
      var session = PlannedSession(id: "s", date: G.monday, kind: .ride(templateID: "end-90", variant: .outdoor), plannedTSS: planned,
                                   durationMinutes: minutes, isKey: rng.chance(0.5))
      if rng.chance(0.2) {
        session.swap = SessionSwap(kind: rng.pick([.custom, .indoor]), groupID: "g", originalKind: session.kind, originalDate: G.monday,
                                   originalTSS: Double(rng.int(4...40) * 5), originalMinutes: minutes, reason: "r", at: G.stamp)
      }
      let ridden = rng.int(1...30) * 10
      let activity = G.ride("a", at: G.monday, minutes: ridden, tss: rng.chance(0.1) ? nil : Double(rng.int(0...60) * 5),
                            session: "s", sessionTSS: rng.chance(0.4) ? Double(rng.int(0...40) * 5) : nil,
                            moving: rng.chance(0.3) ? max(1, ridden - rng.int(0...30)) : nil, race: rng.chance(0.2))
      cases.append(Golden.Case("verdict-\(n)", input: goldenObject(["activity": activity, "session": session]), output: goldenObject([
        "verdict": "\(Replanner.verdict(activity, for: session))",
        "needsRecovery": Replanner.needsRecovery(activity),
        "freePart": Replanner.freePart(of: activity, for: session),
      ])))
    }
    try Golden.check("planning/verdicts", cases)
  }

  /// Readiness's move, longer ride and the pause on harder nudges, over the tests' weeks and seeded ones.
  @Test func readinessAdvice() throws {
    var cases: [Golden.Case] = []
    var rng = Golden.Seeded(state: 0x9E10_F003)
    for n in 0..<160 {
      let start = G.randomMonday(&rng)
      var profile = G.randomProfile(&rng, around: start)
      if rng.chance(0.5) { profile.availability = profile.availability.mapValues { $0 == 0 ? 0 : max($0, 150) } }
      let week = G.randomWeek(&rng, profile: profile, start: start)
      let today = G.day(rng.int(0...6), from: start).addingTimeInterval(Double(rng.pick([7, 12]) * 3600))
      let readiness = rng.pick([Readiness.Level.ready, .steady, .recover])
      let feeling = rng.pick(Feeling.allCases)
      let move = ReadinessAdvice.move(week: week, today: today, readiness: readiness, profile: profile)
      let added = ReadinessAdvice.addedLoad(week: week, today: today, feeling: feeling, readiness: readiness, profile: profile)
      let lowReadiness: Date? = rng.chance(0.3) ? G.day(rng.int(-2...6), from: start) : nil
      cases.append(Golden.Case("advice-\(n)", input: goldenObject([
        "week": week, "today": today, "readiness": readiness.rawValue, "feeling": feeling.rawValue, "profile": profile,
        "lowReadiness": lowReadiness,
      ]), output: goldenObject([
        "move": move.map { goldenObject(["session": $0.session.id, "day": $0.day, "message": $0.message]) },
        "added": added.map { goldenObject([
          "session": $0.session.id, "template": $0.template.id, "variant": $0.variant, "extraMinutes": $0.extraMinutes,
          "message": $0.message, "week": ReadinessAdvice.apply($0, to: week),
        ]) },
        "paused": (0..<7).map { ReadinessAdvice.harderNudgesPaused(on: G.day($0, from: start), profile: profile, lowReadiness: lowReadiness) },
      ])))
    }
    try Golden.check("planning/readiness-advice", cases)
  }
}
