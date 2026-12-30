import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

@MainActor
struct EffortRatingTests {
    @Test func aFinishedStrengthSessionIsRemindedAndRatingItSetsTheLoad() async throws {
        let app = AppSession.mock()
        let reminders = try #require(app.reminders as? MockRatingReminders)
        app.startStrength(nil)
        let target = try #require(app.strength)
        let session = StrengthSessionModel(template: target.template, equipment: .gym, history: [], now: .now.addingTimeInterval(-40 * 60))
        for exercise in session.exercises { for set in exercise.sets { session.toggleSet(exercise: exercise.exerciseID, set: set.id) } }
        await app.logStrength(session.log())
        let activity = try #require(app.training.activities.last { $0.sport == .strength })
        let reminder = try #require(reminders.scheduled.first)
        #expect(reminder.id == RatingReminder.id(for: activity.id))
        #expect(abs(reminder.fireDate.timeIntervalSince(app.training.now()) - 30 * 60) < 5)

        await app.rateActivity(id: activity.id, rpe: 9)
        let rated = try #require(app.training.activity(id: activity.id))
        #expect(rated.strength?.sessionRPE == 9)
        #expect((rated.tss ?? 0) > (activity.tss ?? 0))
        #expect(reminders.scheduled.isEmpty)
    }

    @Test func ratedRidesWithPowerCalibrateStrengthLoad() async throws {
        let app = AppSession.mock()
        let rides = app.training.activities.filter { RPECalibration.ratedRides([withRPE($0)]) == 1 }.prefix(RPECalibration.ridesNeeded)
        try #require(rides.count == RPECalibration.ridesNeeded)
        for ride in rides.dropLast() { await app.rateActivity(id: ride.id, rpe: 6) }
        #expect(app.training.profile.rpeCalibration == nil)
        await app.rateActivity(id: try #require(rides.last).id, rpe: 6)
        #expect(app.training.profile.rpeCalibration?.rides == RPECalibration.ridesNeeded)
    }

    private func withRPE(_ activity: Activity) -> Activity {
        var activity = activity
        activity.sessionRPE = 5
        return activity
    }
}
