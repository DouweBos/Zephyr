import Foundation
import Testing
@testable import ZephyrKit

/// Freezes the Swift calendar, fits and offers on the real routes and catalog for the ride engine to replay
/// (ride-engine/tests/golden/events/calendar.json). Run once before Events/ is deleted.
struct CalendarFreeze {
  init() { TestCatalog.load() }

  static func workoutFacts(_ t: WorkoutTemplate) -> [String: AnyEncodable] {
    goldenObject(["id": t.id, "name": t.name, "category": t.category.rawValue, "indoorMinutes": t.durationMinutes(for: .indoor),
                  "indoorIF": t.intensityFactor(for: .indoor), "outdoorIF": t.intensityFactor(for: .outdoor), "isTest": t.test != nil])
  }

  static func sessionFacts(_ s: PlannedSession) -> [String: AnyEncodable] {
    var o: [String: AnyEncodable] = goldenObject(["id": s.id, "isRide": s.kind.isRide, "planned": s.status == .planned,
                                                   "plannedTSS": s.plannedTSS, "isKey": s.isKey])
    if s.kind.isRide { o["workoutID"] = AnyEncodable(s.kind.templateID) }
    if let v = s.kind.variant { o["variant"] = AnyEncodable(v.rawValue) }
    return o
  }

  static func eventFacts(_ e: RideEvent) -> [String: AnyEncodable] {
    var o: [String: AnyEncodable] = goldenObject([
      "id": e.id, "kind": e.kind.rawValue, "name": e.name, "start": e.start.timeIntervalSinceReferenceDate, "routeID": e.routeID,
      "routeName": e.route?.name ?? e.routeID, "laps": e.laps, "fieldSize": e.fieldSize, "distanceM": e.distanceM,
      "isSummitFinish": e.isSummitFinish,
    ])
    if let b = e.band { o["band"] = AnyEncodable([b.lowerBound, b.upperBound]) }
    if let w = e.workoutID { o["workoutID"] = AnyEncodable(w) }
    if let s = e.sessionID { o["sessionID"] = AnyEncodable(s) }
    if let f = e.finish { o["finish"] = AnyEncodable(f.rawValue) }
    if let l = e.leaderWattsPerKg { o["leaderWattsPerKg"] = AnyEncodable(l) }
    return o
  }

  static func fitFacts(_ fit: EventFit) -> [String: AnyEncodable] {
    var verdict: [String: AnyEncodable] = switch fit.verdict {
    case .ridesSession: goldenObject(["kind": "ridesSession"])
    case .standsIn: goldenObject(["kind": "standsIn"])
    case .offPlan: goldenObject(["kind": "offPlan"])
    }
    if let s = fit.session { verdict["sessionID"] = AnyEncodable(s.id) }
    let warnings: [[String: AnyEncodable]] = fit.warnings.map { w in
      switch w {
      case .hardOnEasyDay(let session): goldenObject(["kind": "hardOnEasyDay", "session": session, "message": w.message])
      case .restDay: goldenObject(["kind": "restDay", "message": w.message])
      case .loadOff(let session, let share): goldenObject(["kind": "loadOff", "session": session, "share": share, "message": w.message])
      case .tomorrowEases: goldenObject(["kind": "tomorrowEases", "message": w.message])
      }
    }
    var o: [String: AnyEncodable] = goldenObject(["eventID": fit.event.id, "verdict": verdict, "warnings": warnings])
    if let load = fit.load {
      o["load"] = AnyEncodable(goldenObject(["minutes": load.minutes, "intensityFactor": load.intensityFactor, "tss": load.tss,
                                             "needsRecovery": load.needsRecovery, "isHighIntensity": load.isHighIntensity]))
    }
    return o
  }

  @Test func freeze() throws {
    let calendar = Calendar.golden
    var rng = Golden.Seeded(state: 0xCA1E_DA25)
    let strength = PlannedSession(id: "strength", date: EventsGoldenTests.days[0], kind: .strength(templateID: StrengthLibrary.sessions[0].id),
                                  plannedTSS: 30, durationMinutes: 45, isKey: false)
    var cases: [[String: AnyEncodable]] = []
    for (k, day) in EventsGoldenTests.days.enumerated() {
      var sessions: [PlannedSession] = []
      var planned: (PlannedSession, WorkoutTemplate)?
      switch rng.int(0...9) {
      case 0: break
      case 1: sessions = [strength]
      default:
        let template = k % 9 == 4 ? WorkoutLibrary.all.first { $0.test != nil }! : rng.pick(WorkoutLibrary.families)
        let status: SessionStatus = rng.chance(0.8) ? .planned : rng.pick([.completed, .skipped, .missed])
        let tss = rng.chance(0.7) ? nil : Double(rng.int(20...160))
        let session = EventsGoldenTests.session("today-\(k)", on: day, template: template, status: status, isKey: rng.chance(0.5),
                                                tss: tss, variant: rng.chance(0.7) ? .indoor : .outdoor)
        sessions = rng.chance(0.2) ? [strength, session] : [session]
        if rng.chance(0.8) { planned = (session, template) }
      }
      let tomorrow = rng.chance(0.5) ? [] : [EventsGoldenTests.session("tomorrow-\(k)", on: day.addingTimeInterval(86_400),
                                                                     template: rng.pick(WorkoutLibrary.families),
                                                                     status: rng.chance(0.8) ? .planned : .skipped, isKey: false)]
      let now = calendar.date(bySettingHour: rng.int(5...23), minute: rng.pick([0, 10, 25, 40, 55]), second: 0, of: day)!
      let ftp = Double(rng.int(150...360)), kg = Double(rng.int(50...100))
      let limit = k % 4 == 0 ? 5 : 3
      let events = EventSchedule.events(on: now, planned: planned, calendar: calendar)
      let fits = events.map { EventPlanner.fit($0, sessions: sessions, tomorrow: tomorrow, ftp: ftp, kg: kg) }
      let offers = EventPlanner.offers(events, sessions: sessions, tomorrow: tomorrow, at: now, ftp: ftp, kg: kg, limit: limit)
      let midnight = calendar.startOfDay(for: now)
      var input: [String: AnyEncodable] = goldenObject([
        "day": ISO8601.day(midnight, calendar: calendar), "midnight": midnight.timeIntervalSinceReferenceDate,
        "sessions": sessions.map(Self.sessionFacts), "tomorrow": tomorrow.map(Self.sessionFacts), "ftp": ftp, "kg": kg,
        "now": now.timeIntervalSinceReferenceDate, "limit": limit,
      ])
      if let planned { input["planned"] = AnyEncodable(goldenObject(["sessionID": planned.0.id, "workoutID": planned.1.id])) }
      cases.append(goldenObject(["name": "day \(k)", "input": input, "output": goldenObject([
        "events": events.map(Self.eventFacts), "fits": fits.map(Self.fitFacts), "offers": offers.map(\.event.id),
        "category": RaceCategory.of(ftp: ftp, kg: kg).rawValue,
      ])]))
    }
    let file = goldenObject(["workouts": WorkoutLibrary.all.map(Self.workoutFacts), "cases": cases])
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .appendingPathComponent("../../../../../ride-engine/tests/golden/events/calendar.json").standardizedFileURL
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try (String(decoding: try encoder.encode(file), as: UTF8.self) + "\n").write(to: url, atomically: true, encoding: .utf8)
  }
}
