import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// Events in Zephyr Ride: the pen and the gun, the field, a race ridden to the line, and what's saved.
@MainActor
struct RideEventTests {
    private func race(laps: Int = 1, field: Int = 12) -> RideEvent {
        RideEvent(id: "test-race", kind: .race, name: "Harbour Crit City", start: .now.addingTimeInterval(300), routeID: "harbour-crit",
                  laps: laps, fieldSize: field)
    }

    /// Rides `ride` at `watts` until it's past the line or `seconds` run out.
    private func ride(_ ride: ZephyrRideSession, watts: Double, seconds: Int, trainer: MockTrainer) {
        trainer.simulate(power: watts)
        for _ in 1...(seconds * 20) {
            ride.tick(dt: 0.05)
            if ride.eventFinishedSec != nil, ride.seconds > (ride.eventFinishedSec ?? 0) + 5 { break }
        }
    }

    @Test func thePenHoldsTheRideUntilTheGun() throws {
        let app = AppSession.mock()
        app.joinEvent(race(), penSeconds: 30)
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        #expect(ride.isInPen && ride.event?.kind == .race)
        ride.start()
        ride.noticePedalling()
        #expect(ride.phase == .ready)
        ride.openPen(seconds: 0, session: nil)
        #expect(ride.phase == .riding)
        ride.second()
        #expect(ride.riderCount == 13 && ride.racePosition != nil)
        app.closeZephyrRide()
    }

    @Test func thePensCountdownWaitsForTheWorld() throws {
        let app = AppSession.mock()
        app.joinEvent(race(), penSeconds: 20)
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.building(0.3))
        // Still building the island: the countdown holds.
        for _ in 0..<3 { ride.tick(dt: 5) }
        #expect(ride.penSeconds == 20)
        ride.worldLoading(.ready)
        for _ in 0..<3 { ride.tick(dt: 5) }
        #expect(abs((ride.penSeconds ?? 0) - 5) < 0.001)
        app.closeZephyrRide()
    }

    @Test func thePenStartsInTheMiddleOfTheField() throws {
        let app = AppSession.mock()
        app.joinEvent(race(field: 30), penSeconds: 20)
        let ride = try #require(app.zephyrRide)
        let ahead = ride.packDistances.filter { $0 > ride.distance }.count
        #expect(ahead >= 12 && ahead <= 18)
        app.closeZephyrRide()
    }

    @Test func aRaceRiddenToTheLineSavesItsResultInTheActivityAndTheFITLaps() async throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        app.joinEvent(race(), penSeconds: 0)
        let session = try #require(app.zephyrRide)
        session.worldLoading(.ready)
        session.start()
        ride(session, watts: app.training.ftp * 1.1, seconds: 900, trainer: trainer)
        #expect(session.eventFinishedSec != nil)
        #expect(session.racePosition?.finished == true)
        session.finish()
        let activity = try #require(session.savedActivity)
        let result = try #require(activity.eventResult)
        #expect(activity.name == "Harbour Crit City")
        #expect(result.place != nil && result.fieldSize == 13 && result.rows.contains(where: \.isYou))
        // A lap for the roll-out and one for the race to the line.
        #expect(activity.laps.count >= 2)
        let decoded = try JSONDecoder.zephyr.decode(Activity.self, from: JSONEncoder.zephyr.encode(activity))
        #expect(decoded.eventResult == result)
        #expect(session.savedFIT?.isEmpty == false)
        // The device's result is provisional: the race's achievement waits for the server's own result.
        await app.rideUpload?.value
        #expect(app.training.progression.achievements.first { $0.id == "first-race" }?.isEarned == false)
    }

    @Test func rivalsPickedInThePenFollowTheRaceToTheResult() throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        app.joinEvent(race(field: 16), penSeconds: 30)
        let session = try #require(app.zephyrRide)
        session.worldLoading(.ready)
        let picks = try #require(session.rivalPicks)
        let rival = try #require((picks.around + picks.faster + picks.easier).first)
        session.toggleRival(rival.id)
        #expect(session.rivalIDs == [rival.id] && session.rivalPicks?.rivals.map(\.id) == [rival.id])
        session.openPen(seconds: 0, session: nil)
        ride(session, watts: app.training.ftp * 1.1, seconds: 900, trainer: trainer)
        #expect(session.racePosition?.rivals?.map(\.id) == [rival.id])
        #expect(session.rivalDistances.count <= 1)
        session.finish()
        let outcome = try #require(session.savedActivity?.eventResult?.rivals?.first)
        #expect(outcome.name == rival.name)
    }

    @Test func aLinesBannerShowsOnceAndGoes() throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        app.joinEvent(race(laps: 2), penSeconds: 0)
        let session = try #require(app.zephyrRide)
        session.worldLoading(.ready)
        session.start()
        trainer.simulate(power: app.training.ftp * 1.1)
        var clock = Date.now
        func tick(_ seconds: Double) {
            for _ in 0..<Int(seconds * 20) {
                clock = clock.addingTimeInterval(0.05)
                session.tick(dt: 0.05)
            }
        }
        while session.lineBanner == nil, session.seconds < 1_500 { tick(1) }
        let shown = try #require(session.lineBanner)
        tick(8 + 3)  // the engine shows a line's banner 8 s
        // Gone after its time, never back for the same line.
        #expect(session.lineBanner == nil || session.lineBanner?.key != shown.key)
        app.closeZephyrRide()
    }

    @Test func aStandInRideCountsAsItsPlannedSession() throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        let planned = try #require(app.plannedRideThisWeek)
        let event = race()
        let route = try #require(EngineRoutes.route(id: event.routeID))
        app.startZephyrRide(route: route, startM: 0, event: event)
        let session = try #require(app.zephyrRide)
        session.worldLoading(.ready)
        session.openPen(seconds: 0, session: planned)
        ride(session, watts: 250, seconds: 90, trainer: trainer)
        session.finish()
        #expect(session.savedActivity?.plannedSessionID == planned.id)
    }

    @Test func aGroupWorkoutRidesItsWorkoutInERGWithABigField() throws {
        let app = AppSession.mock()
        let template = try #require(WorkoutLibrary.templates(in: .sweetSpot).first)
        let event = RideEvent(id: "gw", kind: .groupWorkout, name: template.name, start: .now, routeID: "polder-ring", laps: 2,
                              workoutID: template.id, fieldSize: 30)
        app.joinEvent(event, penSeconds: 0)
        let session = try #require(app.zephyrRide)
        #expect(session.template?.id == template.id)
        #expect(session.isErg)
        #expect(session.riderCount == 31 && session.riders.count == 15)
        #expect(session.pacerGroup == nil && session.ridingOnAeolia == nil, "an event has no world riders")
        app.closeZephyrRide()
    }

    @Test func theCalendarOffersThePlannedSessionAsAGroupWorkout() async throws {
        let app = AppSession.mock()
        // Fitness tests are ridden alone, so a planned session that isn't one.
        let session = try #require(app.training.currentWeek?.sessions.first {
            $0.kind.isRide && $0.status == .planned && $0.rideTemplate?.test == nil
        })
        let template = try #require(session.rideTemplate)
        let answer = try await app.account.pushAPI.events(day: ISO8601.day(session.date))
        let day = EventCalendar.day(answer) { app.training.session(id: $0) }
        let mine = day.events.filter { $0.sessionID == session.id }
        #expect(!mine.isEmpty && mine.allSatisfy { $0.workoutID == template.id })
        #expect(day.fit(try #require(mine.first)).verdict == .ridesSession(session))
    }

    @Test func signingUpShowsOnTheCalendarFromTheServer() async throws {
        let app = AppSession.mock()
        let tomorrow = Calendar.training.date(byAdding: .day, value: 1, to: app.training.now())!
        let event = try #require(app.eventDay(on: tomorrow).events.first)
        #expect(!app.eventDay(on: tomorrow).isSignedUp(event))
        let answer = try #require(await app.training.signUp(for: event))
        #expect(answer.event.id == event.id)
        #expect(app.eventDay(on: tomorrow).isSignedUp(event))
    }
}
