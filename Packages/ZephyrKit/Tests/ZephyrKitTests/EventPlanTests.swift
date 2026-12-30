import Foundation
import Testing
@testable import ZephyrKit

/// The events calendar and how it meets the plan: the schedule, what an event costs, standing in for a session, and
/// what the replan makes of it.
struct EventPlanTests {
  init() { TestCatalog.load() }

  let calendar = Calendar.training
  var monday: Date { calendar.startOfWeek(for: Date(timeIntervalSince1970: 1_767_000_000)) }

  private func buildWeek() -> TrainingWeek {
    WeekPlanner.plan(weekStart: monday, position: .init(cycle: 1, weekInCycle: 3, phase: .build), targetTSS: 500, profile: Fixtures.athlete)
  }

  private func race(minutes: Int, on day: Date, kind: RideEvent.Kind = .race, session: String? = nil, tss: Double) -> Activity {
    let result = EventResult(eventID: "e", kind: kind, name: "Harbour Crit City", place: 4, fieldSize: 30)
    return Activity(id: "race", source: .zephyr, name: "Harbour Crit City", sport: .virtualRide, startDate: day.addingTimeInterval(18 * 3600),
                    durationSec: minutes * 60, tss: tss, plannedSessionID: session, eventResult: result)
  }

  @Test func somethingStartsEveryHalfHourAllDay() throws {
    let events = EventSchedule.events(on: monday)
    #expect(events.count == EventSchedule.slots)
    let starts = events.map { EventSchedule.hourOfDay($0.start) }
    #expect(starts.first == 6 && starts.last == 23.5)
    #expect(zip(starts, starts.dropFirst()).allSatisfy { $1 - $0 == 0.5 })
    for kind in RideEvent.Kind.allCases {
      let hours = events.filter { $0.kind == kind }.map { EventSchedule.hourOfDay($0.start) }
      #expect(zip(hours, hours.dropFirst()).allSatisfy { $1 - $0 <= 1.5 })
    }
    #expect(events.allSatisfy { $0.route != nil && $0.laps >= 1 && $0.fieldSize >= 12 })
    #expect(events.filter { $0.kind == .groupRide }.allSatisfy { $0.band != nil })
    #expect(events.filter { $0.kind == .groupWorkout }.allSatisfy { WorkoutLibrary.template(id: $0.workoutID ?? "") != nil })
    // The Summit Showdown at 11:00 and 20:00; every summit finish up a climb with the line at its top.
    #expect(events.filter { $0.name == EventSchedule.summitRace.name }.map { EventSchedule.hourOfDay($0.start) } == [11, 20])
    #expect(events.filter(\.isSummitFinish).allSatisfy { $0.route?.summitM != nil && $0.laps == 1 })
    // The same day always gives the same calendar; the next day another.
    #expect(EventSchedule.events(on: monday.addingTimeInterval(3600)) == events)
    let tomorrow = EventSchedule.events(on: calendar.date(byAdding: .day, value: 1, to: monday)!)
    #expect(tomorrow.map(\.routeID) != events.map(\.routeID))
  }

  @Test func theGroupWorkoutsOfTodaysCategoryRideThePlannedSession() throws {
    let week = buildWeek()
    let session = try #require(week.sessions.first { $0.isKey && $0.kind.isRide })
    let template = try #require(WorkoutLibrary.template(id: session.kind.templateID))
    let events = EventSchedule.events(on: session.date, planned: (session, template))
    let mine = events.filter { $0.sessionID == session.id }
    #expect(mine.count >= 2)
    #expect(mine.allSatisfy { $0.kind == .groupWorkout && $0.workoutID == template.id && $0.name == template.name })
  }

  @Test func raceIntensityFallsWithItsLength() throws {
    #expect(EventLoadEstimate.raceIntensity(minutes: 30) == 1.05)
    #expect(EventLoadEstimate.raceIntensity(minutes: 60) == 1.0)
    #expect(EventLoadEstimate.raceIntensity(minutes: 300) == 0.88)
    #expect(EventLoadEstimate.raceIntensity(minutes: 120) > 0.92 && EventLoadEstimate.raceIntensity(minutes: 120) < 0.96)
    let crit = RideEvent(id: "c", kind: .race, name: "Crit", start: .now, routeID: "harbour-crit", laps: 3, fieldSize: 30)
    let load = try #require(EventLoadEstimate.estimate(crit, ftp: 250, kg: 72))
    #expect(load.minutes > 15 && load.minutes < 45)
    #expect(load.intensityFactor >= 1.0 && load.isHighIntensity && load.needsRecovery)
    #expect(abs(load.tss - Double(load.minutes) / 60 * load.intensityFactor * load.intensityFactor * 100) < 0.001)
    // A long road race is longer and less intense.
    let tour = RideEvent(id: "t", kind: .race, name: "Tour", start: .now, routeID: "tour-of-aeolia", laps: 1, fieldSize: 30)
    let long = try #require(EventLoadEstimate.estimate(tour, ftp: 250, kg: 72))
    #expect(long.minutes > 90 && long.intensityFactor < load.intensityFactor && long.tss > load.tss)
  }

  @Test func aGroupRideCostsTheLeadersPaceAtYourWeight() throws {
    let ride = RideEvent(id: "g", kind: .groupRide, name: "Social", start: .now, routeID: "polder-ring", laps: 2, band: 1.5...2.0,
                         fieldSize: 20)
    let load = try #require(EventLoadEstimate.estimate(ride, ftp: 250, kg: 72))
    #expect(abs(load.intensityFactor - 1.8 * 72 / 250) < 0.001)
    #expect(!load.needsRecovery)
  }

  @Test func aRaceStandsInForAQualitySessionOfItsLoadButNotAnEasyRide() throws {
    let week = buildWeek()
    let key = try #require(week.sessions.first { $0.isKey && $0.kind.isRide
      && EventPlanner.raceStandsFor.contains(WorkoutLibrary.template(id: $0.kind.templateID)?.category ?? .recovery) })
    // A race fitted to the session's load.
    let laps = (1...12).first { laps in
      let event = RideEvent(id: "r", kind: .race, name: "Race", start: .now, routeID: "harbour-crit", laps: laps, fieldSize: 30)
      let tss = EventLoadEstimate.estimate(event, ftp: 250, kg: 71)?.tss ?? 0
      return WorkoutCompliance.loadBand.contains(tss / key.plannedTSS)
    }
    let race = RideEvent(id: "r", kind: .race, name: "Race", start: .now, routeID: "harbour-crit", laps: try #require(laps), fieldSize: 30)
    #expect(EventPlanner.fit(race, sessions: [key], ftp: 250, kg: 71).verdict == .standsIn(key))
    let easy = try #require(week.sessions.first { !$0.isKey && $0.kind.isRide })
    let onEasy = EventPlanner.fit(race, sessions: [easy], ftp: 250, kg: 71)
    #expect(onEasy.verdict == .offPlan)
    #expect(onEasy.warnings.contains { if case .hardOnEasyDay = $0 { true } else { false } })
    #expect(onEasy.warnings.contains(.tomorrowEases))
    #expect(EventPlanner.fit(race, sessions: [], ftp: 250, kg: 71).warnings.contains(.restDay))
  }

  @Test func todaysGroupWorkoutIsOfferedFirst() throws {
    let week = buildWeek()
    let session = try #require(week.sessions.first { $0.isKey && $0.kind.isRide })
    let template = try #require(WorkoutLibrary.template(id: session.kind.templateID))
    let events = EventSchedule.events(on: session.date, planned: (session, template))
    let offers = EventPlanner.offers(events, sessions: [session], at: session.date.addingTimeInterval(6 * 3600), ftp: 250, kg: 71)
    let first = try #require(offers.first)
    #expect(first.verdict == .ridesSession(session) && first.event.kind == .groupWorkout)
    #expect(offers.allSatisfy { $0.session?.id == session.id })
  }

  @Test func aRaceStandingInCompletesTheSessionAndSaysSo() throws {
    let week = buildWeek()
    let key = try #require(week.sessions.filter(\.isKey).min { $0.date < $1.date })
    let activity = race(minutes: key.durationMinutes, on: key.date, session: key.id, tss: key.plannedTSS)
    let (replanned, changes) = Replanner.replan(week: week, activities: [activity], today: key.date.addingTimeInterval(20 * 3600),
                                                profile: Fixtures.athlete)
    let done = try #require(replanned.sessions.first { $0.id == key.id })
    #expect(done.status == .completed && done.activityID == "race" && done.note == "Ridden as Harbour Crit City")
    #expect(changes.isEmpty)
  }

  @Test func aRaceOnAnEasyDayIsOverdoneAndEasesTomorrow() throws {
    let week = buildWeek()
    // An easy ride the day before a quality session.
    let pairs = week.sessions.filter(\.isKey).compactMap { key -> (PlannedSession, PlannedSession)? in
      let before = calendar.date(byAdding: .day, value: -1, to: key.date)!
      return week.sessions.first { $0.kind.isRide && !$0.isKey && calendar.isDate($0.date, inSameDayAs: before) }.map { (key, $0) }
    }
    let (key, easy) = try #require(pairs.first)
    // A 30-minute race, lighter than the easy ride's load but hard.
    let activity = race(minutes: 30, on: easy.date, tss: 55)
    #expect(Replanner.verdict(activity, for: easy) == .overdone)
    let (replanned, changes) = Replanner.replan(week: week, activities: [activity], today: easy.date.addingTimeInterval(20 * 3600),
                                                profile: Fixtures.athlete)
    #expect(replanned.sessions.first { $0.id == key.id }?.isKey == false)
    #expect(changes.contains { $0.message.contains("hard ride") })
    // The same load ridden easy, not as a race, changes nothing.
    var easyRide = activity
    easyRide.eventResult = nil
    easyRide.tss = 20
    #expect(Replanner.verdict(easyRide, for: easy) == .asPlanned)
  }

  @Test func anEventFinishedEarnsAQuarterMoreUnlessItOverrodeThePlan() throws {
    let week = buildWeek()
    let key = try #require(week.sessions.filter(\.isKey).min { $0.date < $1.date })
    var done = key
    done.status = .completed
    let fitting = race(minutes: 60, on: key.date, session: key.id, tss: key.plannedTSS)
    let free = race(minutes: 60, on: key.date.addingTimeInterval(86400), tss: 90)
    let overdone = race(minutes: 60, on: key.date.addingTimeInterval(2 * 86400), session: key.id, tss: key.plannedTSS * 3)
    let awards = XPRules.awards(for: [fitting, free, overdone]) { $0.id == "race" && $0.startDate == fitting.startDate || $0.plannedSessionID != nil ? done : nil }
    #expect(awards[0].eventXP == 150 && awards[0].total == 600 + 300 + 150)
    #expect(awards[1].eventXP == 150)
    #expect(awards[2].eventXP == 0)
  }
}
