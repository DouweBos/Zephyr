import Foundation
import Testing
@testable import ZephyrKit

struct FTPPredictionLogTests {
  typealias P = FTPPredictionTests

  func prediction(on offset: Int, change: Double = 10) -> FTPPrediction {
    FTPPrediction(date: P.day(offset + 28), low: 255, high: 275, fitnessChange: change, basis: .typical)
  }

  @Test func aWeeklyPredictionIsLoggedAndChecked28DaysLater() throws {
    var log: [FTPPredictionRecord] = []
    #expect(FTPPredictionLog.update(&log, prediction: prediction(on: 0), currentFTP: 260, eFTP: 250, today: P.day(0)))
    #expect(!FTPPredictionLog.update(&log, prediction: prediction(on: 3), currentFTP: 260, eFTP: 250, today: P.day(3)))
    #expect(FTPPredictionLog.update(&log, prediction: prediction(on: 7), currentFTP: 260, eFTP: 252, today: P.day(7)))
    #expect(log.count == 2 && log.allSatisfy { $0.actualChange == nil })
    // Kept against the eFTP, so a hand-set FTP of 260 doesn't skew the check.
    #expect(abs(log[0].lowChange - (255.0 / 260 - 1)) < 1e-9 && log[0].eFTP == 250)

    FTPPredictionLog.update(&log, prediction: nil, currentFTP: 260, eFTP: 260, today: P.day(28))
    let first = try #require(log.first?.actualChange)
    #expect(abs(first - 0.04) < 1e-9 && log[0].isHit == true)
    #expect(log[1].actualChange == nil)
    let synced = try JSONDecoder().decode([FTPPredictionRecord].self, from: JSONEncoder().encode(log))
    #expect(synced == log)
  }

  @Test func aSeasonOfChecksTunesTheResponseAndSpread() throws {
    let records = (0..<FTPPredictionLog.seasonChecks).map { index -> FTPPredictionRecord in
      let change = Double(index % 10) - 3
      let wobble = index < 10 ? 0.03 : -0.03
      var record = FTPPredictionRecord(made: "2026-01-01", target: "2026-01-29", eFTP: 250, lowChange: -0.05,
                                       highChange: 0.05, fitnessChange: change)
      record.actualChange = 0.005 * change + wobble
      return record
    }
    #expect(FTPPredictionLog.tuning(Array(records.prefix(FTPPredictionLog.seasonChecks - 1))) == nil)
    let tuning = try #require(FTPPredictionLog.tuning(records))
    #expect(abs(tuning.response - 0.005) < 0.001)
    #expect(abs(tuning.estimateError - 0.03) < 0.005)
    #expect(tuning.checked == 20 && tuning.hitRate > 0)

    // Flat fitness reads the typical response, now the tuned one, and the tuned error widens the range.
    let fitness = P.fitness(from: 50, to: 51)
    let today = try #require(fitness.last)
    let history = P.history(fitness, wattsPerPoint: 1)
    let ahead = P.forecast(from: today, dailyTSS: 80)
    let plain = try #require(FTPPredictor.predict(currentFTP: 260, history: history, fitness: fitness, forecast: ahead))
    let tuned = try #require(FTPPredictor.predict(currentFTP: 260, history: history, fitness: fitness, forecast: ahead,
                                                  tuning: tuning))
    #expect(plain.basis == .typical && tuned.basis == .typical)
    #expect(tuned.high - tuned.low > plain.high - plain.low)
  }
}
