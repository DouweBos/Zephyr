import Foundation
import Testing
@testable import ZephyrKit

/// Goldens for events' plan side: Aeolia's routes as the engine reads them (engine/catalog/world.json), the day's
/// calendar over many days and DST changes, what events cost riders, and how they fit seeded plans.
struct EventsGoldenTests {
  init() {
    TestCatalog.load()
    TestRoutes.install()
  }

  struct WorldRouteFacts: Encodable {
    let id: String
    let name: String
    let lengthM: Double
    let isClassicClimb: Bool
    let summitM: Double?
    let grades: [Double]
  }

  struct WorldFacts: Encodable {
    let routes: [WorldRouteFacts]
    let climbs: [ClimbFacts]
    let segmentIDs: [String]
  }

  struct ClimbFacts: Encodable {
    let segmentID: String
    let name: String
  }

  /// The routes, climbs and segments the plan side reads, with each route's grade every 100 m for lap times.
  @Test func world() throws {
    let world = ProgressionWorld.aeolia
    let facts = WorldFacts(
      routes: TestRoutes.all.map { route in
        WorldRouteFacts(id: route.id, name: route.name, lengthM: route.lengthM, isClassicClimb: route.style == .classic,
                        summitM: route.summitM,
                        grades: stride(from: 0.0, to: route.lengthM, by: 100).map { route.smoothedGrade(at: $0, ahead: 100) })
      },
      climbs: world.climbs.map { ClimbFacts(segmentID: $0.segmentID, name: $0.name) }, segmentIDs: world.segmentIDs)
    #expect(world.routes.map(\.id) == facts.routes.map(\.id))
    let encoder = JSONEncoder.zephyr
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    let text = String(decoding: try encoder.encode(facts), as: UTF8.self) + "\n"
    let url = Golden.root.appendingPathComponent("../../catalog/world.json").standardizedFileURL
    if Golden.writing {
      try text.write(to: url, atomically: true, encoding: .utf8)
    } else {
      #expect((try? String(contentsOf: url, encoding: .utf8)) == text, "engine/catalog/world.json is stale: run scripts/write-goldens.sh")
    }
  }

  static var days: [Date] {
    let calendar = Calendar.golden
    let start = calendar.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: 9))!
    var days = (0..<40).map { calendar.date(byAdding: .day, value: $0 * 9, to: start)! }
    // DST changes and their neighbours, and a time late in the day.
    for (y, m, d) in [(2026, 3, 28), (2026, 3, 29), (2026, 3, 30), (2026, 10, 24), (2026, 10, 25), (2026, 10, 26), (2027, 3, 28),
                      (2027, 10, 31), (2026, 12, 29), (2031, 6, 15)] {
      days.append(calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 23, minute: 30))!)
    }
    return days
  }

  static func session(_ id: String, on day: Date, template: WorkoutTemplate, status: SessionStatus = .planned, isKey: Bool,
                      tss: Double? = nil, variant: RideVariant = .indoor) -> PlannedSession {
    PlannedSession(id: id, date: Calendar.golden.date(bySettingHour: 12, minute: 0, second: 0, of: day)!,
                   kind: .ride(templateID: template.id, variant: variant), plannedTSS: tss ?? template.tss(for: variant),
                   durationMinutes: template.durationMinutes(for: variant), status: status, isKey: isKey)
  }

  @Test func schedule() throws {
    var cases: [Golden.Case] = []
    var rng = Golden.Seeded(state: 0x5C4E_D01E)
    for (k, day) in Self.days.enumerated() {
      cases.append(Golden.Case("day \(k)", input: goldenObject(["day": iso(day)]), output: EventSchedule.events(on: day)))
      let template = k % 7 == 6 ? WorkoutLibrary.all.first { $0.test != nil }! : rng.pick(WorkoutLibrary.families)
      let planned = Self.session("planned-\(k)", on: day, template: template, isKey: template.category.isKey)
      cases.append(Golden.Case("day \(k) planned", input: goldenObject(["day": iso(day), "session": planned, "template": template]),
                               output: EventSchedule.events(on: day, planned: (planned, template))))
    }
    try Golden.check("events/schedule", cases)
  }

  struct LoadFacts: Encodable {
    let minutes: Int
    let intensityFactor: Double
    let tss: Double
    let needsRecovery: Bool
    let isHighIntensity: Bool

    init?(_ load: EventLoad?) {
      guard let load else { return nil }
      minutes = load.minutes
      intensityFactor = load.intensityFactor
      tss = load.tss
      needsRecovery = load.needsRecovery
      isHighIntensity = load.isHighIntensity
    }
  }

  @Test func loads() throws {
    var cases: [Golden.Case] = []
    var rng = Golden.Seeded(state: 0x10AD)
    let minutes = stride(from: 0.0, through: 320, by: 7.5).map { $0 }
    cases.append(Golden.Case("race curve", input: goldenObject(["minutes": minutes]),
                             output: minutes.map(EventLoadEstimate.raceIntensity)))
    let riders = (0..<120).map { _ in (ftp: Double(rng.int(120...380)), kg: Double(rng.int(45...105))) }
    cases.append(Golden.Case("categories", input: goldenObject(["riders": riders.map { [$0.ftp, $0.kg] }]),
                             output: riders.map { RaceCategory.of(ftp: $0.ftp, kg: $0.kg).rawValue }))
    var events = Self.days.prefix(6).flatMap { EventSchedule.events(on: $0) }
    events.append(RideEvent(id: "missing", kind: .race, name: "Nowhere", start: Self.days[0], routeID: "no-such-route", laps: 2,
                            fieldSize: 20))
    events.append(RideEvent(id: "summit-2", kind: .race, name: "Twice up", start: Self.days[0], routeID: "alpe-dhuez", laps: 2,
                            fieldSize: 20, finish: .summit))
    events.append(RideEvent(id: "no-workout", kind: .groupWorkout, name: "Gone", start: Self.days[0], routeID: "polder-ring",
                            laps: 2, workoutID: "nope", fieldSize: 20))
    for (k, event) in events.enumerated() {
      let rider = riders[k % riders.count]
      let ftp = k % 50 == 7 ? 0 : rider.ftp
      let at = event.start.addingTimeInterval(Double(rng.int(-90...90)) * 60)
      cases.append(Golden.Case("event \(k) \(event.id)", input: goldenObject(["event": event, "ftp": ftp, "kg": rider.kg, "time": iso(at)]),
                               output: goldenObject([
                                 "load": LoadFacts(EventLoadEstimate.estimate(event, ftp: ftp, kg: rider.kg)),
                                 "distanceM": event.distanceM, "leaderWattsPerKg": event.leaderWattsPerKg,
                                 "availability": Self.availability(event.availability(at: at)), "canJoin": event.canJoin(at: at),
                                 "isSummitFinish": event.isSummitFinish,
                               ])))
    }
    try Golden.check("events/loads", cases)
  }

  static func availability(_ a: RideEvent.Availability) -> [String: AnyEncodable] {
    switch a {
    case .upcoming(let s): goldenObject(["kind": "upcoming", "seconds": s])
    case .pen(let s): goldenObject(["kind": "pen", "seconds": s])
    case .lateJoin(let s): goldenObject(["kind": "lateJoin", "seconds": s])
    case .closed: goldenObject(["kind": "closed"])
    }
  }

  static func fitFacts(_ fit: EventFit) -> [String: AnyEncodable] {
    let verdict: [String: AnyEncodable] = switch fit.verdict {
    case .ridesSession(let s): goldenObject(["kind": "ridesSession", "session": s])
    case .standsIn(let s): goldenObject(["kind": "standsIn", "session": s])
    case .offPlan: goldenObject(["kind": "offPlan"])
    }
    let warnings: [[String: AnyEncodable]] = fit.warnings.map { w in
      switch w {
      case .hardOnEasyDay(let session): goldenObject(["kind": "hardOnEasyDay", "session": session, "message": w.message])
      case .restDay: goldenObject(["kind": "restDay", "message": w.message])
      case .loadOff(let session, let share): goldenObject(["kind": "loadOff", "session": session, "share": share, "message": w.message])
      case .tomorrowEases: goldenObject(["kind": "tomorrowEases", "message": w.message])
      }
    }
    return goldenObject(["eventID": fit.event.id, "load": LoadFacts(fit.load), "verdict": verdict, "warnings": warnings])
  }

  /// Seeded days of a plan: today's sessions (a ride planned, done, skipped, strength or none) and tomorrow's.
  @Test func offers() throws {
    var cases: [Golden.Case] = []
    var rng = Golden.Seeded(state: 0x0FFE_25)
    let strength = PlannedSession(id: "strength", date: Self.days[0], kind: .strength(templateID: StrengthLibrary.sessions[0].id),
                                  plannedTSS: 30, durationMinutes: 45, isKey: false)
    for k in 0..<120 {
      let day = Self.days[k % Self.days.count]
      var sessions: [PlannedSession] = []
      var planned: (PlannedSession, WorkoutTemplate)?
      switch rng.int(0...9) {
      case 0: break
      case 1: sessions = [strength]
      default:
        let template = rng.pick(WorkoutLibrary.families)
        let status: SessionStatus = rng.chance(0.8) ? .planned : rng.pick([.completed, .skipped, .missed])
        let tss = rng.chance(0.7) ? nil : Double(rng.int(20...160))
        let session = Self.session("today-\(k)", on: day, template: template, status: status, isKey: rng.chance(0.5),
                                   tss: tss, variant: rng.chance(0.7) ? .indoor : .outdoor)
        sessions = rng.chance(0.2) ? [strength, session] : [session]
        if rng.chance(0.8) { planned = (session, template) }
      }
      let tomorrow = rng.chance(0.5) ? [] : [Self.session("tomorrow-\(k)", on: day.addingTimeInterval(86_400),
                                                         template: rng.pick(WorkoutLibrary.families), status: rng.chance(0.8) ? .planned : .skipped,
                                                         isKey: false)]
      let now = Calendar.golden.date(bySettingHour: rng.int(5...23), minute: rng.pick([0, 10, 25, 40, 55]), second: 0, of: day)!
      let ftp = Double(rng.int(150...360)), kg = Double(rng.int(50...100))
      let events = EventSchedule.events(on: now, planned: planned)
      let fits = events.map { EventPlanner.fit($0, sessions: sessions, tomorrow: tomorrow, ftp: ftp, kg: kg) }
      let offers = EventPlanner.offers(events, sessions: sessions, tomorrow: tomorrow, at: now, ftp: ftp, kg: kg, limit: k % 4 == 0 ? 5 : 3)
      cases.append(Golden.Case("plan day \(k)", input: goldenObject([
        "now": iso(now), "sessions": sessions, "tomorrow": tomorrow, "planned": planned.map { goldenObject(["session": $0.0, "template": $0.1]) },
        "ftp": ftp, "kg": kg, "limit": k % 4 == 0 ? 5 : 3,
      ]), output: goldenObject(["fits": fits.map(Self.fitFacts), "offers": offers.map(Self.fitFacts)])))
    }
    try Golden.check("events/offers", cases)
  }
}

/// A date as the apps encode it, for a golden input outside a Codable record (AnyEncodable bypasses the date strategy).
func iso(_ date: Date) -> String {
  let formatter = ISO8601DateFormatter()
  formatter.formatOptions = [.withInternetDateTime]
  return formatter.string(from: date)
}
