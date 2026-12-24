import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

@MainActor
struct PlanTests {
    @Test func planReachesThreeWeeksAhead() throws {
        let app = AppSession.mock()
        let start = Calendar.training.startOfWeek(for: .now)
        let ahead = app.training.plan.weeks.filter { $0.start >= start }
        #expect(ahead.count >= 4)
        #expect(ahead.allSatisfy { $0.weekInCycle >= 1 && $0.weekInCycle <= 4 })
    }

    @Test func libraryHoldsWorkoutsInSeveralLengths() {
        #expect(WorkoutLibrary.families.count >= 250)
        #expect(WorkoutLibrary.all.count > WorkoutLibrary.families.count * 3)
        #expect(Set(WorkoutLibrary.all.map(\.category)) == Set(WorkoutCategory.allCases))
    }

    @Test func sendWorkoutsReachesGarminWithTheComingWeek() async throws {
        let app = AppSession.mock()
        await app.handle(.sendWorkouts)
        let garmin = try #require(app.connections.provider(.garmin) as? MockConnection)
        #expect(!garmin.sent.isEmpty)
        #expect(garmin.sent.allSatisfy { $0.date < ISO8601.day(Date.now.addingTimeInterval(8 * 86_400)) })
    }

    @Test func zwiftOnlyGetsIndoorRides() {
        let app = AppSession.mock()
        let rides = app.connections.upcomingRides(indoorOnly: true)
        #expect(rides.allSatisfy { $0.0.kind.variant == .indoor })
    }
}
