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
        let backend = await BackendApp().loaded()
        await backend.app.handle(.sendWorkouts)
        let sent = try #require(try backend.sent(to: .garmin).last)
        let horizon = Date.now.addingTimeInterval(7 * 86_400)
        let week = backend.app.training.plan.weeks.flatMap(\.sessions)
            .filter { $0.kind.isRide && $0.status == .planned && $0.date < horizon && $0.date >= Calendar.training.startOfDay(for: .now) }
        #expect(!sent.ids.isEmpty && Set(sent.ids).isSubset(of: Set(week.map(\.id))))
        #expect((backend.app.toast ?? backend.connections.message)?.contains("to Garmin") == true)
    }
}
