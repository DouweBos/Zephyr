import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

@MainActor
struct ProgressTests {
    @Test func eftpComesFromCriticalPower() {
        let training = AppSession.mock().training
        #expect(training.estimate.method == .criticalPower)
        #expect(training.ftp > 230 && training.ftp < 300)
    }

    @Test func ftpOverrideWins() {
        let training = AppSession.mock().training
        training.updateProfile { $0.ftpOverride = 300 }
        #expect(training.ftp == 300)
    }

    @Test func powerCurveFallsWithDuration() throws {
        let curve = AppSession.mock().training.powerCurve90
        let five = try #require(curve[5]), twenty = try #require(curve[1200])
        #expect(five > twenty)
    }

    @Test func weeklyLoadCoversTwelveWeeks() {
        let weeks = AppSession.mock().training.weeklyLoad()
        #expect(weeks.count == 12)
        #expect(weeks.prefix(8).contains { $0.done > 0 })
        #expect(weeks.suffix(3).allSatisfy { $0.planned > 0 })
    }

    @Test func fitnessSeriesEndsToday() throws {
        let last = try #require(AppSession.mock().training.fitnessSeries.last)
        #expect(Calendar.training.isDateInToday(last.date))
    }
}
