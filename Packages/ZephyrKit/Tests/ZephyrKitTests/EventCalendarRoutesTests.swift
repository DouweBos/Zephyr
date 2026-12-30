import Foundation
import Testing
@testable import ZephyrKit

/// Aeolia's west on the calendar: the Westgate Points Race, the Isle Hill Classic, the Grand Tour
/// Weekender and the flat loops' group rides and workouts.
struct EventCalendarRoutesTests {
  init() {
    TestCatalog.load()
    TestRoutes.install()
  }

  let calendar = Calendar.training
  var monday: Date { calendar.startOfWeek(for: Date(timeIntervalSince1970: 1_767_000_000)) }
  var fourWeeks: [[RideEvent]] { (0..<28).map { EventSchedule.events(on: calendar.date(byAdding: .day, value: $0, to: monday)!) } }

  @Test func theNewRoutesRaceAndRideOnTheCalendar() throws {
    let events = fourWeeks.flatMap { $0 }
    let points = events.filter { $0.name == "Westgate Points Race" }
    #expect(!points.isEmpty)
    // Two laps, the Westgate Sprint's points on each.
    #expect(points.allSatisfy { event in
      event.laps == 2 && event.route?.segments.contains { $0.segment.id.hasPrefix("westgate-sprint") } == true
    })
    let classic = events.filter { $0.name == "Isle Hill Classic" }
    #expect(!classic.isEmpty)
    #expect(classic.allSatisfy { $0.isSummitFinish && $0.routeID == "isle-circuit" && $0.laps == 1 })
    let top = try #require(TestRoutes.route(id: "isle-circuit")?.segments.first { $0.segment.id == "isle-hill" }?.endM)
    #expect(classic.allSatisfy { $0.distanceM == top })
    // The flat loops carry group rides and workouts, the field together in ERG.
    let used = Set(events.map(\.routeID))
    #expect(["newland-ring", "outer-dyke", "old-isle", "isle-circuit", "grand-tour", "gull-head", "tern-isle"].allSatisfy(used.contains))
    #expect(events.contains { $0.kind == .groupWorkout && $0.routeID == "newland-ring" })
    #expect(events.contains { $0.kind == .groupWorkout && $0.routeID == "outer-dyke" })
    #expect(events.filter { $0.kind == .groupWorkout }.allSatisfy { TestRoutes.route(id: $0.routeID)?.style == .flats })
  }

  @Test func theGrandTourWeekenderRidesSaturdayAndSundayMornings() throws {
    for day in fourWeeks {
      let weekend = [1, 7].contains(calendar.component(.weekday, from: day[0].start))
      let rides = day.filter { $0.name == EventSchedule.weekendRide.name }
      if weekend {
        let ride = try #require(rides.first)
        #expect(rides.count == 1 && ride.kind == .groupRide && EventSchedule.hourOfDay(ride.start) == 9)
        #expect(ride.routeID == "grand-tour" && ride.laps == 1 && ride.leaderWattsPerKg == 2.3)
      } else {
        #expect(rides.isEmpty)
      }
    }
  }

  @Test func theWeekenderStandsInForTheLongEnduranceRide() throws {
    let saturday = calendar.date(byAdding: .day, value: 5, to: monday)!
    let ride = try #require(EventSchedule.events(on: saturday).first { $0.name == EventSchedule.weekendRide.name })
    let load = try #require(EventLoadEstimate.estimate(ride, ftp: 250, kg: 72))
    #expect(load.minutes > 150 && load.minutes < 210 && !load.isHighIntensity)
    // An endurance ride of the plan's long-ride length and the Weekender's intensity counts as done by it.
    let template = try #require(WorkoutLibrary.template(id: "end-180"))
    let session = PlannedSession(id: "long", date: saturday.addingTimeInterval(9 * 3600), kind: .ride(templateID: template.id, variant: .indoor),
                                 plannedTSS: load.tss, durationMinutes: 180, status: .planned, isKey: false)
    let fit = EventPlanner.fit(ride, sessions: [session], ftp: 250, kg: 72)
    if abs(load.intensityFactor - template.intensityFactor(for: .indoor)) <= EventPlanner.groupRideIntensityBand {
      #expect(fit.verdict == .standsIn(session))
    } else {
      Issue.record("The Weekender's IF \(load.intensityFactor) is off end-180's \(template.intensityFactor(for: .indoor))")
    }
    // Not a race: no hard-day warning on an easy day.
    #expect(!fit.warnings.contains { if case .hardOnEasyDay = $0 { true } else { false } })
  }
}
