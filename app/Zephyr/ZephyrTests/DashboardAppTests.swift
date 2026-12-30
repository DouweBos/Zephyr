import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

@MainActor
struct DashboardAppTests {
    @Test func fixtureRiderHasReadinessTrendAndTotals() throws {
        let app = AppSession.mock()
        let readiness = try #require(app.training.readiness)
        #expect((0...100).contains(readiness.score))
        #expect(app.training.fitnessTrend != nil)
        #expect(app.training.totals(days: 28).activities > 0)
        #expect(!app.training.timeInZones.isEmpty)
    }

    @Test func shuffleSwapsTodaysRideForASimilarOne() async throws {
        let app = AppSession.mock()
        let session = try #require(app.training.upcoming.first { $0.kind.isRide && $0.isKey && $0.rideTemplate?.test == nil })
        let before = try #require(session.rideTemplate)
        let next = try #require(await app.training.shuffle(session))
        let after = try #require(app.training.session(id: session.id)?.rideTemplate)
        #expect(after.id == next.id && after.family != before.family && after.category == before.category)
        #expect(app.training.session(id: session.id)?.durationMinutes == next.durationMinutes(for: session.kind.variant ?? .outdoor))
    }

    @Test func shuffleNeverTouchesTests() async throws {
        let app = AppSession.mock()
        let ride = try #require(app.training.upcoming.first { $0.kind.isRide && $0.status == .planned })
        var week = try #require(app.training.week(containing: ride))
        let index = try #require(week.sessions.firstIndex { $0.id == ride.id })
        week.sessions[index].kind = .ride(templateID: "test-ramp", variant: .indoor)
        await app.putWeeks([week])
        // The backend's actions refuse it, and so does the op.
        let test = try #require(app.training.session(id: ride.id))
        #expect(app.training.actions(for: test)?.anotherLikeThis.allowed == false)
        #expect(await app.training.shuffle(test) == nil)
    }

    @Test func checkInMovesReadinessWithoutReplanning() async throws {
        let app = AppSession.mock()
        let plan = app.training.plan
        let before = try #require(app.training.readiness)
        await app.checkIn(.awful)
        let after = try #require(app.training.readiness)
        #expect(app.training.todaysFeeling == .awful && after.feeling == .awful)
        #expect(after.score < before.score)
        #expect(app.training.plan == plan)
    }

    @Test func fatigueConstantReshapesForm() async throws {
        let app = AppSession.mock()
        let form = try #require(app.training.today?.form)
        await app.training.updateProfile { $0.fatigueDays = 12 }
        #expect(try #require(app.training.today?.form) != form)
    }
}
