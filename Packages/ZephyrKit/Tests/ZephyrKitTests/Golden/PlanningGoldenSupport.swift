import Foundation
@testable import ZephyrKit

/// Inputs shared by the planning goldens: seeded riders, weeks, activities and forecasts, all on exact grids.
enum PlanningGolden {
  static let calendar = Calendar.golden
  /// The Monday ZephyrKit's planning tests use (29 Dec 2025).
  static var monday: Date { calendar.startOfWeek(for: Date(timeIntervalSince1970: 1_767_000_000)) }
  static let stamp = Date(timeIntervalSince1970: 1_767_000_000)

  static func day(_ offset: Int, from start: Date = monday) -> Date { calendar.date(byAdding: .day, value: offset, to: start)! }

  /// A Monday up to 60 weeks on, so weeks fall across both DST changes.
  static func randomMonday(_ rng: inout Golden.Seeded) -> Date { day(7 * rng.int(0...60)) }

  static let minuteChoices = [0, 0, 30, 40, 45, 60, 60, 75, 90, 90, 120, 150, 180, 240]

  static func position(_ cycle: Int, _ weekInCycle: Int) -> CyclePosition {
    CyclePosition(cycle: cycle, weekInCycle: weekInCycle, phase: Periodization.phases(forCycle: cycle)[weekInCycle - 1])
  }

  struct Position: Encodable {
    let cycle: Int
    let weekInCycle: Int
    let phase: TrainingPhase
    init(_ p: CyclePosition) {
      cycle = p.cycle
      weekInCycle = p.weekInCycle
      phase = p.phase
    }
  }

  static func randomBias(_ rng: inout Golden.Seeded, around start: Date) -> TrainingBias {
    var bias = TrainingBias()
    for _ in 0..<rng.int(1...3) {
      let focus = rng.pick(NudgeFocus.allCases)
      bias.setAmount(rng.int(-2...2), for: focus)
      if rng.chance(0.5) { bias.setIntensity(rng.int(-2...2), for: focus) }
    }
    if rng.chance(0.25) { bias.setUntil(day(7 * rng.int(0...4), from: start)) }
    return bias
  }

  /// A rider with any focus, hours, week pattern, trainer, strength, tests, nudges, limiter, breaks and check-ins.
  static func randomProfile(_ rng: inout Golden.Seeded, around start: Date = monday) -> AthleteProfile {
    var profile = AthleteProfile(
      name: "Seeded", focus: rng.pick(TrainingFocus.allCases), weeklyHours: Double(rng.int(6...32)) / 2,
      availability: Dictionary(uniqueKeysWithValues: Weekday.allCases.map { day in
        (day, day == .monday && rng.chance(0.6) ? 0 : rng.pick(minuteChoices))
      }),
      equipment: rng.pick(Equipment.allCases), hasSmartTrainer: rng.chance(0.6), weightKg: Double(rng.int(52...98)),
      ftpOverride: rng.chance(0.5) ? Double(rng.int(140...340)) : nil, strengthPerWeek: rng.int(0...2), updatedAt: stamp)
    if rng.chance(0.3) { profile.plansTests = rng.chance(0.5) }
    if profile.focus == .comeback, rng.chance(0.7) { profile.comebackBreak = rng.pick(ComebackBreak.allCases) }
    if rng.chance(0.35) { profile.trainingBias = randomBias(&rng, around: start) }
    if rng.chance(0.2) {
      profile.trainsLimiter = true
      profile.limiterFocus = rng.pick(NudgeFocus.allCases)
      if rng.chance(0.5) { profile.limiterUntil = day(7 * rng.int(0...3), from: start) }
    }
    if rng.chance(0.2) {
      let first = rng.int(-25...4)
      let length = rng.int(1...20)
      profile.breaks = [PlanBreak(reason: rng.pick(BreakReason.allCases), start: day(first, from: start),
                                  end: rng.chance(0.75) ? day(first + length, from: start) : nil)]
    }
    if rng.chance(0.25) {
      profile.checkIns = Dictionary((0..<rng.int(1...3)).map { _ in
        (ISO8601.day(day(rng.int(-2...6), from: start), calendar: calendar), rng.int(1...5))
      }, uniquingKeysWith: { first, _ in first })
    }
    return profile
  }

  /// A planned week for `profile` at a seeded position, as inputs for the replan and edit goldens.
  static func randomWeek(_ rng: inout Golden.Seeded, profile: AthleteProfile, start: Date) -> TrainingWeek {
    let position = position(rng.int(1...6), rng.int(1...4))
    return WeekPlanner.plan(weekStart: start, position: position, targetTSS: Double(rng.int(20...70) * 10), profile: profile,
                            test: rng.chance(0.2) ? rng.pick(FitnessTest.allCases) : nil,
                            status: rng.chance(0.5) ? .trained : .lessTrained)
  }

  static func ride(_ id: String, at date: Date, minutes: Int, tss: Double?, session: String? = nil, sessionTSS: Double? = nil,
                   moving: Int? = nil, race: Bool = false) -> Activity {
    var activity = Activity(
      id: id, source: .zephyr, name: "Ride \(id)", sport: .virtualRide, startDate: date, durationSec: minutes * 60,
      movingSec: moving.map { $0 * 60 }, tss: tss, plannedSessionID: session,
      eventResult: race ? EventResult(eventID: "e", kind: .race, name: "Harbour Crit City", place: 4, fieldSize: 30) : nil)
    activity.sessionTSS = sessionTSS
    return activity
  }

  static func strength(_ id: String, at date: Date, template: String, session: String? = nil) -> Activity {
    let log = StrengthLog(id: "log-\(id)", templateID: template, performedAt: date, durationMinutes: 45, exercises: [],
                          updatedAt: stamp)
    return Activity(id: id, source: .zephyr, name: "Strength \(id)", sport: .strength, startDate: date, durationSec: 2700,
                    strength: log, plannedSessionID: session)
  }

  /// What a week's riding could look like: sessions ridden as planned, short, hard, with free riding, or not at all,
  /// plus unplanned rides and the odd race, all at whole minutes and on a TSS grid.
  static func randomActivities(_ rng: inout Golden.Seeded, for week: TrainingWeek, through today: Date) -> [Activity] {
    var activities: [Activity] = []
    var n = 0
    func next() -> String { n += 1; return "a\(n)" }
    for session in week.sessions where session.date < today && rng.chance(0.8) {
      let at = session.date.addingTimeInterval(Double(rng.int(6...20) * 3600 + rng.int(0...3) * 900))
      if session.kind.isStrength {
        activities.append(strength(next(), at: at, template: session.kind.templateID, session: rng.chance(0.5) ? session.id : nil))
        continue
      }
      let linked = rng.chance(0.6) ? session.id : nil
      let planned = (session.plannedTSS / 5).rounded() * 5
      switch rng.int(0...5) {
      case 0, 1: activities.append(ride(next(), at: at, minutes: session.durationMinutes, tss: planned, session: linked))
      case 2: activities.append(ride(next(), at: at, minutes: max(10, session.durationMinutes / 4), tss: (planned / 4).rounded(),
                                     session: linked))
      case 3: activities.append(ride(next(), at: at, minutes: session.durationMinutes + 30, tss: max(110, planned * 2), session: linked,
                                     race: rng.chance(0.3)))
      case 4: activities.append(ride(next(), at: at, minutes: session.durationMinutes + rng.int(1...8) * 15,
                                     tss: planned + Double(rng.int(1...12) * 10), session: linked ?? session.id,
                                     sessionTSS: rng.chance(0.7) ? planned : (planned / 4).rounded(), moving: rng.chance(0.3)
                                       ? session.durationMinutes + 20 : nil))
      default: activities.append(ride(next(), at: at.addingTimeInterval(86_400), minutes: session.durationMinutes, tss: planned,
                                      session: linked))
      }
    }
    for _ in 0..<rng.int(0...2) {
      let at = day(rng.int(0...6), from: week.start).addingTimeInterval(Double(rng.int(7...19) * 3600))
      guard at < today else { continue }
      activities.append(ride(next(), at: at, minutes: rng.int(2...24) * 10, tss: Double(rng.int(2...36) * 5), race: rng.chance(0.2)))
    }
    return activities
  }

  /// Ten days of hours from `start`'s midnight: temperatures, rain chances and wind on exact grids.
  static func randomForecast(_ rng: inout Golden.Seeded, from start: Date) -> [HourlyForecast] {
    let first = calendar.startOfDay(for: start)
    let wetDays = Set((0..<rng.int(0...4)).map { _ in rng.int(0...9) })
    return (0..<240).map { hour in
      let date = calendar.date(byAdding: .hour, value: hour, to: first)!
      let wet = wetDays.contains(hour / 24) && rng.chance(0.8)
      return HourlyForecast(
        date: date, temperatureC: Double(rng.int(-8...38)), precipitationChance: wet ? Double(rng.int(55...95)) / 100 : Double(rng.int(0...30)) / 100,
        precipitationMM: wet ? Double(rng.int(1...8)) / 2 : 0, windSpeedKph: Double(rng.int(2...50)), windGustKph: Double(rng.int(10...70)),
        symbol: wet ? "cloud.rain" : "sun.max", condition: wet ? "Rain" : "Clear")
    }
  }

  static func change(_ change: ReplanChange) -> [String: AnyEncodable] {
    goldenObject(["sessionID": change.sessionID, "message": change.message])
  }
}
