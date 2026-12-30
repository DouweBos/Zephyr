import Foundation
import Testing
@testable import ZephyrKit

/// Goldens for progression: XP, levels, Garage unlocks, the plan streak, achievements and ride moments, over the fixture
/// rider's histories and seeded plans and histories built as plain values.
@MainActor
struct ProgressGoldenTests {
  init() { TestCatalog.load() }

  struct LevelFacts: Encodable {
    let number: Int, xp: Int, startXP: Int, nextXP: Int?, progress: Double, xpToNext: Int?
    init(_ l: Level) { (number, xp, startXP, nextXP, progress, xpToNext) = (l.number, l.xp, l.startXP, l.nextXP, l.progress, l.xpToNext) }
  }

  struct AchievementFacts: Encodable {
    let id: String, title: String, detail: String, symbol: String, group: String, earned: [Date]
    let progress: Double?, progressLabel: String?
    init(_ a: Achievement) {
      (id, title, detail, symbol, group, earned) = (a.id, a.title, a.detail, a.symbol, a.group.rawValue, a.earned)
      (progress, progressLabel) = (a.progress, a.progressLabel)
    }
  }

  struct BadgeFacts: Encodable {
    let id: String, name: String, isClassicClimb: Bool, completions: [Date]
    init(_ b: RouteBadge) { (id, name, isClassicClimb, completions) = (b.id, b.name, b.isClassicClimb, b.completions) }
  }

  struct DayFacts: Encodable {
    let date: Date, kept: Bool?
  }

  struct ProgressionFacts: Encodable {
    let awards: [XPAward], level: LevelFacts, achievements: [AchievementFacts], routeBadges: [BadgeFacts]
    let streak: Int, bestStreak: Int, shortLevel: LevelFacts
    init(_ p: Progression) {
      awards = p.awards
      level = LevelFacts(p.level)
      achievements = p.achievements.map(AchievementFacts.init)
      routeBadges = p.routeBadges.map(BadgeFacts.init)
      (streak, bestStreak) = (p.streak, p.bestStreak)
      shortLevel = LevelFacts(p.minutesShortOfNextLevel(30).level)
    }
  }

  struct WorldFacts: Encodable {
    struct RouteFacts: Encodable { let id: String, name: String, lengthM: Double, isClassicClimb: Bool, grades: [Double] }
    struct ClimbFacts: Encodable { let segmentID: String, name: String }
    let routes: [RouteFacts], climbs: [ClimbFacts], segmentIDs: [String]
    init(_ w: ProgressionWorld) {
      routes = w.routes.map { RouteFacts(id: $0.id, name: $0.name, lengthM: $0.lengthM, isClassicClimb: $0.isClassicClimb, grades: []) }
      climbs = w.climbs.map { ClimbFacts(segmentID: $0.segmentID, name: $0.name) }
      segmentIDs = w.segmentIDs
    }
  }

  static let calendar = Calendar.golden
  static let small = ProgressionWorld(
    routes: [.init(id: "polder-ring", name: "Polder Ring", lengthM: 10_000, isClassicClimb: false),
             .init(id: "dune-loop", name: "Dune Loop", lengthM: 24_000, isClassicClimb: false),
             .init(id: "ventoux-bedoin", name: "Mont Ventoux", lengthM: 40_000, isClassicClimb: true)],
    climbs: [.init(segmentID: "ventoux-bedoin", name: "Mont Ventoux")], segmentIDs: ["ventoux-bedoin", "harbour-sprint", "dune-kom"])

  static func compute(_ activities: [Activity], _ plan: TrainingPlan, _ now: Date, _ world: ProgressionWorld) -> Progression {
    Progression.compute(activities: activities, plan: plan, now: now, world: world, calendar: calendar)
  }

  @Test func rules() throws {
    var cases: [Golden.Case] = []
    var rng = Golden.Seeded(state: 0x1E7E1)
    let xps = [0, -5, 999, 1000, 1001, 1750, 2499, 2500] + (0..<80).map { _ in rng.int(0...700_000) } + [10_000_000]
    cases.append(Golden.Case("levels", input: goldenObject(["xp": xps]), output: goldenObject([
      "thresholds": (0...52).map(Level.threshold), "levels": xps.map { LevelFacts(Level(xp: $0)) },
    ])))
    let schedule = GarageUnlocks.schedule.map { goldenObject(["level": $0.level, "title": $0.item.title, "symbol": $0.item.symbol]) }
    let pairs = (0..<60).map { _ in [rng.int(0...32), rng.int(0...32)] }
    cases.append(Golden.Case("garage", input: goldenObject(["pairs": pairs]), output: goldenObject([
      "schedule": schedule,
      "unlocked": pairs.map { GarageUnlocks.unlocked(from: $0[0], to: $0[1]).map(\.title) },
      "next": (0...31).map { GarageUnlocks.next(after: $0).map { "\($0.level) \($0.item.title)" } },
      "count": (0...31).map { [GarageUnlocks.count(at: $0).unlocked, GarageUnlocks.count(at: $0).total] },
    ])))
    try Golden.check("progress/rules", cases)
  }

  // MARK: - Seeded plans and histories

  static func compliance(_ rng: inout Golden.Seeded) -> WorkoutCompliance {
    let intervals = (0..<rng.int(1...4)).map { k in
      WorkoutCompliance.Interval(index: k + 1, seconds: rng.int(1...20) * 30, averageWatts: Double(rng.int(150...330)),
                                 targetWatts: Double(rng.int(4...6) * 50), allOut: rng.chance(0.15))
    }
    return WorkoutCompliance(intervals: intervals, loadRatio: 1)
  }

  static func curve(_ rng: inout Golden.Seeded, ftp: Int) -> [Int: Double] {
    [180: Double(ftp + rng.int(40...90)), 300: Double(ftp + rng.int(20...50)), 600: Double(ftp + rng.int(0...25)),
     1200: Double(ftp + rng.int(-25...25))]
  }

  static func ride(_ id: String, _ start: Date, minutes: Int, tss: Double?) -> Activity {
    Activity(id: id, source: .zephyr, name: "Ride", sport: .virtualRide, startDate: start, durationSec: minutes * 60, tss: tss)
  }

  /// A plan of `weeks` weeks (some left out, some cycles broken) and the rides and lifts done around it.
  static func history(_ rng: inout Golden.Seeded, seed: Int, start: Date, weeks: Int,
                      world: ProgressionWorld) -> (plan: TrainingPlan, activities: [Activity]) {
    let monday = calendar.startOfWeek(for: start)
    let tests = WorkoutLibrary.all.filter { $0.test != nil }
    let riders = WorkoutLibrary.all
    var planWeeks: [TrainingWeek] = []
    var activities: [Activity] = []
    let ftp = rng.int(180...320)
    for w in 0..<weeks {
      let weekStart = calendar.date(byAdding: .day, value: 7 * w, to: monday)!
      var sessions: [PlannedSession] = []
      let planned = !rng.chance(0.1)
      for d in 0..<7 where planned && sessions.count < 5 && rng.chance(0.55) {
        let day = calendar.date(byAdding: .day, value: d, to: weekStart)!
        let id = "s\(seed)-\(w)-\(d)"
        let status = rng.pick([SessionStatus.completed, .completed, .completed, .completed, .missed, .skipped, .planned])
        let activityID = status == .completed ? "a\(seed)-\(w)-\(d)" : nil
        let at = day.addingTimeInterval(Double(rng.int(6...20)) * 3600 + Double(rng.int(0...59)) * 60)
        if rng.chance(0.15) {
          let lift = StrengthLibrary.sessions[rng.int(0...StrengthLibrary.sessions.count - 1)]
          sessions.append(PlannedSession(id: id, date: day, kind: .strength(templateID: lift.id), plannedTSS: 25, durationMinutes: 45,
                                         status: status, isKey: false, activityID: activityID))
          if let activityID {
            activities.append(Activity(id: activityID, source: .zephyr, name: "Strength", sport: rng.chance(0.8) ? .strength : .virtualRide,
                                       startDate: at, durationSec: rng.int(30...60) * 60))
          }
          continue
        }
        let template = rng.chance(0.12) ? rng.pick(tests) : rng.pick(riders)
        let tss = template.tss(for: .indoor)
        let swap = rng.chance(0.1) ? SessionSwap(kind: rng.chance(0.7) ? .custom : .indoor, groupID: "g\(id)",
                                                 originalKind: .ride(templateID: template.id, variant: .indoor), originalDate: day,
                                                 originalTSS: Double(rng.int(20...140)), originalMinutes: 60, reason: "seeded",
                                                 at: day) : nil
        sessions.append(PlannedSession(id: id, date: day, kind: .ride(templateID: template.id, variant: .indoor), plannedTSS: tss,
                                       durationMinutes: template.durationMinutes(for: .indoor), status: status,
                                       isKey: template.category.isKey, activityID: activityID, swap: swap))
        guard let activityID else { continue }
        let factor = rng.pick([0.3, 0.45, 0.6, 0.85, 1.0, 1.0, 1.1, 1.2, 1.3, 1.6, 2.2])
        var ride = Self.ride(activityID, at, minutes: max(10, Int(Double(template.durationMinutes(for: .indoor)) * factor)),
                             tss: (tss * factor * 4).rounded() / 4)
        if rng.chance(0.2) { ride.sessionTSS = (ride.tss! * 0.8).rounded() }
        if rng.chance(0.2) { ride.movingSec = ride.durationSec - rng.int(0...600) }
        if rng.chance(0.55) { ride.compliance = compliance(&rng) }
        if template.test != nil || rng.chance(0.2) {
          ride.meanMax = curve(&rng, ftp: template.test != nil ? ftp + rng.int(-20...40) : ftp - rng.int(0...30))
        }
        if rng.chance(0.15) { ride.eventResult = event(&rng, id: activityID) }
        activities.append(ride)
      }
      if planned {
        let cycle = w / 4 + 1
        let inCycle = rng.chance(0.08) ? rng.int(1...4) : w % 4 + 1
        planWeeks.append(TrainingWeek(start: weekStart, phase: .base, cycle: cycle, weekInCycle: inCycle, targetTSS: 300,
                                      sessions: sessions))
      }
      for k in 0..<rng.int(0...3) {
        let day = calendar.date(byAdding: .day, value: rng.int(0...6), to: weekStart)!
        let at = day.addingTimeInterval(Double(rng.int(5...21)) * 3600)
        let hard = rng.chance(0.4)
        var ride = Self.ride("u\(seed)-\(w)-\(k)", at, minutes: rng.int(hard ? 60...300 : 20...90),
                             tss: rng.chance(0.1) ? nil : Double(rng.int(hard ? 60...260 : 5...60)))
        ride.sport = rng.chance(0.5) ? .ride : .virtualRide
        ride.elevationM = rng.chance(0.2) ? nil : Double(rng.int(0...2600))
        if rng.chance(0.15) { ride.workoutID = rng.pick(tests).id; ride.meanMax = curve(&rng, ftp: ftp + rng.int(-10...40)) }
        if rng.chance(0.2) { ride.meanMax = ride.meanMax ?? curve(&rng, ftp: ftp - rng.int(0...30)) }
        if rng.chance(0.3), let route = world.routes.isEmpty ? nil : rng.pick(world.routes) {
          ride.routeID = route.id
          ride.distanceM = route.lengthM * Double(rng.int(40...130)) / 100
        }
        if rng.chance(0.3), !world.segmentIDs.isEmpty {
          ride.segmentEfforts = (0..<rng.int(1...3)).map { _ in
            let id = rng.pick(world.segmentIDs)
            return SegmentEffort(segmentID: id, name: id, kind: .climb, lengthM: 2000, seconds: 400, startSec: Double(rng.int(0...7200)),
                                 avgPower: 250, erg: false, splits: [])
          }
        }
        if rng.chance(0.2) { ride.eventResult = event(&rng, id: ride.id) }
        if rng.chance(0.05) { ride.sport = .other }
        activities.append(ride)
      }
    }
    return (TrainingPlan(anchor: monday, weeks: planWeeks, updatedAt: monday), activities)
  }

  static func event(_ rng: inout Golden.Seeded, id: String) -> EventResult {
    let kind = rng.pick([RideEvent.Kind.race, .race, .groupRide, .groupWorkout])
    let place: Int? = rng.chance(0.2) ? nil : rng.int(1...30)
    let categoryPlace: Int? = rng.chance(0.5) ? rng.int(1...12) : nil
    return EventResult(eventID: id, kind: kind, name: "Seeded", place: place, fieldSize: 30, category: categoryPlace == nil ? nil : .c,
                       categoryPlace: categoryPlace, categorySize: 12,
                       jerseys: rng.chance(0.2) ? [rng.pick([.sprint, .kom])] : (rng.chance(0.2) ? [] : nil))
  }

  static func worldInput(_ world: ProgressionWorld) -> AnyEncodable {
    world.routes.count == ProgressionWorld.aeolia.routes.count && world.routes.first?.id == ProgressionWorld.aeolia.routes.first?.id
      ? AnyEncodable("aeolia") : AnyEncodable(WorldFacts(world))
  }

  static func streakFacts(_ plan: TrainingPlan, _ activities: [Activity], _ now: Date) -> [String: AnyEncodable] {
    let days = PlanStreak.days(plan: plan, activities: activities.filter { $0.startDate <= now }, now: now, calendar: calendar)
    return goldenObject([
      "days": days.map { DayFacts(date: $0.date, kept: $0.kept) },
      "current": PlanStreak.current(days, calendar: calendar), "best": PlanStreak.best(days, calendar: calendar),
      "milestones": Dictionary(uniqueKeysWithValues: AchievementRules.streakLengths.map {
        ("\($0)", PlanStreak.milestones(days, length: $0, calendar: calendar))
      }),
    ])
  }

  @Test func progressions() throws {
    var cases: [Golden.Case] = []
    var rng = Golden.Seeded(state: 0x9E0_6E55)
    let starts = [(2026, 1, 5), (2026, 3, 2), (2026, 9, 28), (2027, 2, 15), (2026, 6, 1)]
    for seed in 0..<36 {
      let (y, m, d) = starts[seed % starts.count]
      let start = Self.calendar.date(from: DateComponents(year: y, month: m, day: d))!
      let world = seed % 3 == 0 ? ProgressionWorld.aeolia : Self.small
      let weeks = rng.int(2...14)
      let (plan, activities) = Self.history(&rng, seed: seed, start: start, weeks: weeks, world: world)
      var nows = (0..<4).map { _ in
        start.addingTimeInterval(Double(rng.int(0...(weeks * 7 + 3))) * 86_400 + Double(rng.int(0...23)) * 3600)
      }
      nows.append(start.addingTimeInterval(Double(weeks * 7 + 10) * 86_400))
      let outputs = nows.map { now -> [String: AnyEncodable] in
        let progression = Self.compute(activities, plan, now, world)
        let last = activities.filter { $0.startDate <= now }.max { $0.startDate < $1.startDate }
        let moment = last.map { last in
          progression.moment(since: Self.compute(activities.filter { $0.id != last.id }, plan, now, world), activityID: last.id)
        }
        return goldenObject(["momentFor": last?.id, "progression": ProgressionFacts(progression),
                             "streak": Self.streakFacts(plan, activities, now), "moment": moment])
      }
      cases.append(Golden.Case("seed \(seed)", input: goldenObject([
        "plan": plan, "activities": activities, "nows": nows.map(iso), "world": Self.worldInput(world),
      ]), output: outputs))
    }
    try Golden.check("progress/progressions", cases)
  }

  /// The fixture rider's histories against a plan that took each ride as its session, and against no plan.
  @Test func fixtures() throws {
    var cases: [Golden.Case] = []
    for (name, end) in MetricsGolden.fixtureEnds {
      let activities = MetricsGolden.activities(name)
      let monday = Self.calendar.startOfWeek(for: activities.map(\.startDate).min()!)
      let weekCount = Self.calendar.dateComponents([.day], from: monday, to: end).day! / 7 + 2
      let weeks = (0..<weekCount).map { w -> TrainingWeek in
        let start = Self.calendar.date(byAdding: .day, value: 7 * w, to: monday)!
        let sessions = activities.filter { $0.sport.isRide && Self.calendar.dateComponents([.day], from: start, to: $0.startDate).day.map { (0..<7).contains($0) } == true }
          .enumerated().map { k, a in
            PlannedSession(id: "f-\(a.id)", date: Self.calendar.startOfDay(for: a.startDate),
                           kind: .ride(templateID: k % 3 == 0 ? "vo2-5x4" : "rec-60", variant: .indoor),
                           plannedTSS: (a.tss ?? 50).rounded(), durationMinutes: 60, status: .completed, isKey: k % 3 == 0,
                           activityID: a.id)
          }
        return TrainingWeek(start: start, phase: .base, cycle: w / 4 + 1, weekInCycle: w % 4 + 1, targetTSS: 300, sessions: sessions)
      }
      let plan = TrainingPlan(anchor: monday, weeks: weeks, updatedAt: monday)
      for (label, p) in [("planned", plan), ("unplanned", TrainingPlan(anchor: monday, weeks: [], updatedAt: monday))] {
        cases.append(Golden.Case("fixture \(name) \(label)", input: goldenObject([
          "fixture": "activities-\(name)", "plan": p, "now": iso(end), "world": "aeolia",
        ]), output: ProgressionFacts(Self.compute(activities, p, end, .aeolia))))
      }
    }
    try Golden.check("progress/fixtures", cases)
  }
}
