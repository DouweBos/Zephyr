import Foundation
import Testing
@testable import ZephyrKit

/// Zephyr Ride's calendar, event loads, availability, categories and course layout: the Rust `events` module's parity.
struct SimEventsGoldenTests {
  init() { TestCatalog.load() }

  static let days = ["2026-03-15", "2026-07-04", "2026-12-29"]

  static func date(_ day: String) -> Date {
    var c = DateComponents()
    let parts = day.split(separator: "-").map { Int($0)! }
    c.year = parts[0]; c.month = parts[1]; c.day = parts[2]; c.hour = 9
    return Calendar.golden.date(from: c)!
  }

  static func workout(_ t: WorkoutTemplate) -> [String: AnyEncodable] {
    goldenObject(["id": t.id, "name": t.name, "category": t.category.rawValue, "indoorMinutes": t.durationMinutes(for: .indoor),
                  "intensityFactor": t.intensityFactor(for: .indoor), "isTest": t.test != nil])
  }

  static func event(_ e: RideEvent) -> [String: AnyEncodable] {
    var o = goldenObject(["id": e.id, "kind": e.kind.rawValue, "name": e.name, "start": e.start.timeIntervalSinceReferenceDate,
                          "routeID": e.routeID, "laps": e.laps, "fieldSize": e.fieldSize])
    if let band = e.band { o["band"] = AnyEncodable([band.lowerBound, band.upperBound]) }
    if let f = e.finish { o["finish"] = AnyEncodable(f.rawValue) }
    if let w = e.workoutID { o["workoutID"] = AnyEncodable(w) }
    if let s = e.sessionID { o["sessionID"] = AnyEncodable(s) }
    return o
  }

  /// Each route's heights point by point: all the calendar's lap estimates read.
  static var routeHeights: [String: AnyEncodable] {
    Dictionary(uniqueKeysWithValues: RouteLibrary.all.map { r in
      (r.id, AnyEncodable(goldenObject(["isLoop": r.isLoop, "elevations": r.points.map(\.elevationM), "summitM": r.summitM])))
    })
  }

  @Test func schedule() throws {
    let categories = ["endurance", "sweetSpot", "threshold", "vo2max", "tempo", "recovery"]
    let library = Dictionary(uniqueKeysWithValues: categories.map { name in
      (name, WorkoutLibrary.templates(in: WorkoutCategory(rawValue: name)!).map(Self.workout))
    })
    let plannable = WorkoutLibrary.all.filter { $0.test == nil }
    let onRotation = plannable.first { $0.category == .threshold }!
    let offRotation = plannable.first { !categories.contains($0.category.rawValue) }!
    var cases = [Golden.Case("library", input: goldenObject(["routes": Self.routeHeights]), output: goldenObject([
      "workouts": library, "planned": [Self.workout(onRotation), Self.workout(offRotation)],
    ]))]
    for (k, day) in Self.days.enumerated() {
      let date = Self.date(day), midnight = Calendar.golden.startOfDay(for: date)
      let planned: WorkoutTemplate? = k == 0 ? nil : k == 1 ? onRotation : offRotation
      let pair = planned.map { t -> (session: PlannedSession, template: WorkoutTemplate) in
        (PlannedSession(id: "planned-\(day)", date: date, kind: .ride(templateID: t.id, variant: .indoor), plannedTSS: 60,
                        durationMinutes: 60, isKey: false), t)
      }
      let events = EventSchedule.events(on: date, planned: pair, calendar: .golden)
      cases.append(Golden.Case(day, input: goldenObject(["midnight": midnight.timeIntervalSinceReferenceDate, "day": day,
                                                         "planned": planned?.id]),
                               output: events.map(Self.event)))
    }
    try SimGolden.check("events-schedule", cases)
  }

  @Test func loads() throws {
    let events = EventSchedule.events(on: Self.date(Self.days[1]), calendar: .golden)
    let riders: [(Double, Double)] = [(200, 80), (265, 70), (330, 64)]
    let loads = events.map { e in
      goldenObject(["id": e.id, "loads": riders.map { ftp, kg in
        EventLoadEstimate.estimate(e, ftp: ftp, kg: kg).map { [Double($0.minutes), $0.intensityFactor, $0.tss] } ?? []
      }, "distanceM": e.distanceM, "leader": e.leaderWattsPerKg, "workout": e.workoutID.flatMap { WorkoutLibrary.template(id: $0) }.map {
        [Double($0.durationMinutes(for: .indoor)), $0.intensityFactor(for: .indoor)]
      }])
    }
    let curve = stride(from: 0.0, through: 300, by: 7.5).map { [$0, EventLoadEstimate.raceIntensity(minutes: $0)] }
    let categories = (0..<40).map { k -> [String: AnyEncodable] in
      let ftp = 120 + Double(k) * 7.3, kg = 52 + Double(k % 7) * 6.1
      let c = RaceCategory.of(ftp: ftp, kg: kg)
      return goldenObject(["ftp": ftp, "kg": kg, "category": c.rawValue, "above": c.above?.rawValue, "below": c.below?.rawValue])
    }
    let e = events[0]
    let availability = stride(from: -1300.0, through: 1300, by: 100).map { offset -> String in
      switch e.availability(at: e.start.addingTimeInterval(offset)) {
      case .upcoming(let s): "upcoming \(s)"
      case .pen(let s): "pen \(s)"
      case .lateJoin(let s): "late \(s)"
      case .closed: "closed"
      }
    }
    try SimGolden.check("events-loads", [
      Golden.Case("loads", input: events.map(Self.event), output: loads),
      Golden.Case("curve", input: "minutes", output: curve),
      Golden.Case("categories", input: "grid", output: categories),
      Golden.Case("availability", input: Self.event(e), output: availability),
      Golden.Case("points", input: "places 0...8", output: (0...8).map { EventPoints.points(forPlace: $0) }),
    ])
  }

  @Test func layouts() throws {
    let cases = SimGroupGoldenTests.scenarios.compactMap { s -> Golden.Case? in
      guard let event = s.event else { return nil }
      let group = GroupRide(event: event, route: s.route, yourKg: s.kg, yourFTP: s.ftp, at: s.startM, seed: s.seed)
      guard let run = group.run else { return nil }
      let layout = EventCourseLayout(run: run, route: s.route, riders: group.riders.count - 1)
      return Golden.Case(s.name, input: s.input(), output: goldenObject([
        "run": [run.startM, run.rollOutM, run.finishM, run.fieldWkg, run.paceScale],
        "gates": layout.gates.map { [Double($0.arch.rawValue), $0.metres] }, "pen": layout.pen.map { [$0.lowerBound, $0.upperBound] },
        "penAhead": GroupRide.penAheadM(count: event.fieldSize),
      ]))
    }
    try SimGolden.check("events-layouts", cases)
  }
}
