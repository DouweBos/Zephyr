import Foundation
import Synchronization

/// Zephyr Ride's calendar: something starts every half hour from 06:00 to 23:30, a group ride, a race and a group
/// workout in turn, each on a real route of Aeolia or a classic climb. The same day always gives the same calendar; the
/// group workouts of today's planned category ride the planned session itself.
public enum EventSchedule {
  /// The first start of the day and the gap between starts (convention: Zwift's calendar starts something every 30–60 min).
  public static let firstHour = 6
  public static let slotMinutes = 30
  public static let slots = 36
  static let kinds: [RideEvent.Kind] = [.groupRide, .race, .groupWorkout]

  struct Series {
    let name: String
    let routes: [String]
    /// Minutes the event aims to last; laps are fitted to it.
    let minutes: Int
    var band: ClosedRange<Double>?
    var finish: RideEvent.Finish?
  }

  static let races = [
    Series(name: "Harbour Crit City", routes: ["harbour-crit"], minutes: 30),
    Series(name: "Polder Points Race", routes: ["polder-loop", "windmill-run", "polder-ring"], minutes: 40),
    Series(name: "Cobbler's Classic", routes: ["polder-classic", "three-walls"], minutes: 50),
    Series(name: "Hill Masters", routes: ["beacon-loop", "chapel-circuit", "ridgeway"], minutes: 45),
    Series(name: "Coast Road Race", routes: ["harbour-loop", "lighthouse-loop", "north-coast"], minutes: 60),
    Series(name: "Col du Vent Challenge", routes: ["col-du-vent", "high-passes"], minutes: 75),
    // Two laps of Newland Polder's flat loops, the Westgate Sprint's points every lap.
    Series(name: "Westgate Points Race", routes: ["outer-dyke", "newland-ring"], minutes: 75),
    // Once round the Isle Circuit, the line at the top of Isle Hill.
    Series(name: "Isle Hill Classic", routes: ["isle-circuit"], minutes: 0, finish: .summit),
  ]
  /// Up the classic climbs and the Col du Vent with the line at the top, one pass however long the climb: the races at
  /// 11:00 and 20:00, so one comes round before lunch and one after work.
  static let summitRace = Series(name: "Summit Showdown", routes: ["alpe-dhuez", "ventoux-bedoin", "stelvio-prato", "koppenberg",
                                                                   "col-du-vent", "the-long-road"], minutes: 0, finish: .summit)
  static let summitHours = [11, 20]
  /// The day's long race, at 12:30.
  static let longRace = Series(name: "Tour of Aeolia", routes: ["island-tour", "tour-of-aeolia", "grand-tour"], minutes: 120)
  static let groupRides = [
    Series(name: "Social Spin", routes: ["polder-ring", "dyke-and-saltpans", "harbour-loop", "newland-ring"], minutes: 45, band: 1.5...2.0),
    Series(name: "Endurance Club", routes: ["two-bays", "mills-and-marsh", "valley-circuit", "isle-circuit", "old-isle"], minutes: 75, band: 2.0...2.5),
    Series(name: "Coastal Coffee Ride", routes: ["cliffs-and-vines", "lighthouse-loop", "north-coast", "tern-isle"], minutes: 60, band: 1.8...2.3),
    Series(name: "Tempo Train", routes: ["windmill-run", "polder-loop", "saltpans-and-sluices", "outer-dyke"], minutes: 50, band: 2.8...3.3),
    Series(name: "Climbers' Club", routes: ["beech-hills", "pinewood-gravel", "ventoux-bedoin", "alpe-dhuez", "gull-head"], minutes: 70,
           band: 2.3...2.8),
  ]
  /// The weekend's long ride, at 09:00 on Saturday and Sunday: once round the Grand Tour at endurance pace, about three
  /// hours, where the plan puts its long ride.
  static let weekendRide = Series(name: "Grand Tour Weekender", routes: ["grand-tour"], minutes: 180, band: 2.0...2.5)
  static let weekendRideHour = 9
  /// Group workouts ride flat loops, so the field stays together while ERG sets everyone's resistance.
  static let workoutRoutes = ["polder-ring", "polder-loop", "windmill-run", "mills-and-marsh", "dyke-and-saltpans", "newland-ring",
                              "outer-dyke"]
  /// The categories group workouts turn through, so each comes round twice a day.
  static let workoutCategories: [WorkoutCategory] = [.endurance, .sweetSpot, .threshold, .vo2max, .tempo, .recovery]
  static let fieldSizes: [RideEvent.Kind: ClosedRange<Int>] = [.groupRide: 15...40, .race: 18...40, .groupWorkout: 12...35]
  /// Laps are fitted at a reference rider's pace: 75 kg at 3 W/kg, the middle of category C.
  static let referencePhysics = RidePhysics(riderKg: 75)
  static let referenceWatts = 225.0

  /// Every event on `day`, in start order. `planned` is the day's planned ride, whose category's group workouts ride it.
  public static func events(on day: Date, planned: (session: PlannedSession, template: WorkoutTemplate)? = nil,
                            calendar: Calendar = .training) -> [RideEvent] {
    var events = calendarOf(day, calendar: calendar)
    if let planned { ridePlanned(planned, in: &events) }
    return events
  }

  /// A day's calendar is fixed, and laying it out runs the routes' physics: worked out once per day, not on every redraw.
  private static let days = Mutex<[String: [RideEvent]]>([:])

  private static func calendarOf(_ day: Date, calendar: Calendar) -> [RideEvent] {
    let key = "\(calendar.identifier)-\(calendar.timeZone.identifier)-\(ISO8601.day(calendar.startOfDay(for: day), calendar: calendar))"
    if let known = days.withLock({ $0[key] }) { return known }
    let events = layOut(day, calendar: calendar)
    days.withLock { cache in
      if cache.count > 8 { cache.removeAll() }
      cache[key] = events
    }
    return events
  }

  private static func layOut(_ day: Date, calendar: Calendar) -> [RideEvent] {
    let midnight = calendar.startOfDay(for: day)
    let days = Int(midnight.timeIntervalSinceReferenceDate / 86400)
    var random = SeededRandom(seed: UInt64(bitPattern: Int64(days)) &* 0x9E37_79B9_7F4A_7C15 ^ 0xE7E5)
    var events: [RideEvent] = []
    var workoutTurn = days % workoutCategories.count
    let weekend = [1, 7].contains(calendar.component(.weekday, from: midnight))
    for slot in 0..<slots {
      guard let start = calendar.date(byAdding: .minute, value: firstHour * 60 + slot * slotMinutes, to: midnight) else { continue }
      let kind = kinds[slot % kinds.count]
      let id = "\(ISO8601.day(midnight, calendar: calendar))-\(String(format: "%02d%02d", firstHour + slot / 2, (slot % 2) * 30))"
      let field = Int.random(in: fieldSizes[kind] ?? 15...30, using: &random)
      switch kind {
      case .race:
        let minute = firstHour * 60 + slot * slotMinutes
        let series = minute == 12 * 60 + 30 ? longRace : summitHours.contains { $0 * 60 == minute } ? summitRace
          : races[Int.random(in: 0..<races.count, using: &random)]
        let route = series.routes[Int.random(in: 0..<series.routes.count, using: &random)]
        let laps = series.finish == .summit ? 1 : laps(route, minutes: series.minutes, watts: referenceWatts * 1.05)
        events.append(RideEvent(id: id, kind: .race, name: series.name, start: start, routeID: route, laps: laps,
                                fieldSize: field, finish: series.finish))
      case .groupRide:
        let series = weekend && firstHour * 60 + slot * slotMinutes == weekendRideHour * 60 ? weekendRide
          : groupRides[Int.random(in: 0..<groupRides.count, using: &random)]
        let route = series.routes[Int.random(in: 0..<series.routes.count, using: &random)]
        let mid = series.band.map { ($0.lowerBound + $0.upperBound) / 2 } ?? 2
        events.append(RideEvent(id: id, kind: .groupRide, name: series.name, start: start, routeID: route,
                                laps: laps(route, minutes: series.minutes, watts: mid * PacePartner.kg, kg: PacePartner.kg),
                                band: series.band, fieldSize: field))
      case .groupWorkout:
        let category = workoutCategories[workoutTurn % workoutCategories.count]
        workoutTurn += 1
        let pick = WorkoutLibrary.templates(in: category).filter { (40...75).contains($0.durationMinutes(for: .indoor)) }
        guard !pick.isEmpty else { continue }
        let template = pick[Int.random(in: 0..<pick.count, using: &random)]
        let route = workoutRoutes[Int.random(in: 0..<workoutRoutes.count, using: &random)]
        events.append(RideEvent(id: id, kind: .groupWorkout, name: template.name, start: start, routeID: route,
                                laps: laps(route, minutes: template.durationMinutes(for: .indoor), watts: referenceWatts * 0.75),
                                workoutID: template.id, fieldSize: field))
      }
    }
    return events
  }

  /// The group workouts of the planned session's category ride the session itself; when its category isn't on the
  /// rotation, the group workouts nearest 12:30 and 18:30 do, so it's offered at lunch and after work.
  static func ridePlanned(_ planned: (session: PlannedSession, template: WorkoutTemplate), in events: inout [RideEvent]) {
    guard planned.template.test == nil else { return }
    let workouts = events.indices.filter { events[$0].kind == .groupWorkout }
    var chosen = workouts.filter { WorkoutLibrary.template(id: events[$0].workoutID ?? "")?.category == planned.template.category }
    if chosen.isEmpty {
      chosen = [12.5, 18.5].compactMap { hour in
        workouts.min { abs(hourOfDay(events[$0].start) - hour) < abs(hourOfDay(events[$1].start) - hour) }
      }
    }
    for index in Set(chosen) {
      let event = events[index]
      events[index] = RideEvent(id: event.id, kind: .groupWorkout, name: planned.template.name, start: event.start,
                                routeID: event.routeID, laps: laps(event.routeID, minutes: planned.template.durationMinutes(for: .indoor),
                                                                   watts: referenceWatts * 0.75),
                                workoutID: planned.template.id, fieldSize: event.fieldSize, sessionID: planned.session.id)
    }
  }

  static func hourOfDay(_ date: Date, calendar: Calendar = .training) -> Double {
    let parts = calendar.dateComponents([.hour, .minute], from: date)
    return Double(parts.hour ?? 0) + Double(parts.minute ?? 0) / 60
  }

  /// Whole laps of `routeID` closest to `minutes` at a steady `watts`, at least one.
  static func laps(_ routeID: String, minutes: Int, watts: Double, kg: Double = 75) -> Int {
    guard let route = RouteLibrary.route(id: routeID) else { return 1 }
    let lap = RidePhysics(riderKg: kg).estimatedSeconds(for: route, power: watts)
    return max(1, Int((Double(minutes) * 60 / max(lap, 1)).rounded()))
  }

  /// The events still to come or taking riders at `now`, today's first.
  public static func upcoming(_ events: [RideEvent], at now: Date) -> [RideEvent] {
    events.filter { $0.availability(at: now) != .closed || $0.start > now }
  }
}
