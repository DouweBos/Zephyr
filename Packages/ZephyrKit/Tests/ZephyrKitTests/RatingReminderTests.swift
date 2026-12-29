import Foundation
import Testing
@testable import ZephyrKit

struct RatingReminderTests {
  @Test func aStrengthSessionIsRemindedThirtyMinutesAfter() throws {
    let finished = Date(timeIntervalSince1970: 1_000_000)
    var log = StrengthLog(templateID: "none", performedAt: finished.addingTimeInterval(-2400), durationMinutes: 40, exercises: [])
    let strength = Activity(id: "strength-1", source: .zephyr, name: "Strength A", sport: .strength,
                            startDate: log.performedAt, durationSec: 2400, strength: log)
    let reminder = try #require(RatingReminder.after(strength, finishedAt: finished))
    #expect(reminder.fireDate == finished.addingTimeInterval(30 * 60))
    #expect(reminder.link == ZephyrLink.activity(id: "strength-1").url)

    log.sessionRPE = 6
    var rated = strength
    rated.strength = log
    // Rated at Finish, it's still asked: the rating is taken 30 minutes after.
    #expect(RatingReminder.after(rated, finishedAt: finished)?.body.contains("You rated it 6") == true)
    let ride = Activity(id: "r", source: .zephyr, name: "Ride", sport: .ride, startDate: finished, durationSec: 3600)
    #expect(RatingReminder.after(ride, finishedAt: finished) == nil)
  }
}
