import Foundation
import SwiftUI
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

    @Test func forecastStartsTodayAndFollowsThePlan() throws {
        let training = AppSession.mock().training
        let forecast = training.fitnessForecast
        let today = try #require(training.today)
        #expect(forecast.count > 14)
        #expect(Calendar.training.isDate(try #require(forecast.first).date, inSameDayAs: today.date))
        #expect(forecast.first?.form == today.form)
        let before = try #require(forecast.last).fitness
        // Skip every session still to do: the forecast drops with the plan.
        let tomorrow = Calendar.training.startOfDay(for: training.now()).addingTimeInterval(86_400)
        for var week in training.plan.weeks {
            for index in week.sessions.indices where week.sessions[index].date >= tomorrow { week.sessions[index].status = .skipped }
            training.update(week)
        }
        #expect(try #require(training.fitnessForecast.last).fitness < before - 1)
    }

    @Test func ftpPredictionIsARangeAndNeverTheFTP() throws {
        let training = AppSession.mock().training
        let ftp = training.ftp
        let prediction = try #require(training.ftpPrediction)
        #expect(prediction.low < prediction.high)
        #expect(prediction.low > ftp * 0.8 && prediction.high < ftp * 1.2)
        #expect(training.ftp == ftp && training.ftp == training.estimate.eFTP)
        try ProgressSnapshots.save(FTPHistoryCard(history: training.ftpHistory(), current: ftp, isOverride: false,
                                                  prediction: prediction), name: "ftp-prediction")
    }

    @Test func forecastChartRenders() throws {
        let training = AppSession.mock().training
        try ProgressSnapshots.save(FitnessChart(points: Array(training.fitnessSeries.suffix(90)), forecast: training.fitnessForecast),
                                   name: "fitness-forecast")
    }
}

@MainActor
enum ProgressSnapshots {
    static func save(_ view: some View, name: String) throws {
        for scheme in [ColorScheme.light, .dark] {
            let renderer = ImageRenderer(content: view.frame(width: 640).padding().background(Theme.background)
                .environment(\.colorScheme, scheme))
            renderer.scale = 2
            try SnapshotWriter.save(try #require(renderer.cgImage), name: "\(name)-\(scheme == .light ? "light" : "dark")",
                                    in: "progress")
        }
    }
}
