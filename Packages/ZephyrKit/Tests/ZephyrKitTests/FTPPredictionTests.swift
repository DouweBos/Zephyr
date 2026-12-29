import Foundation
import Testing
@testable import ZephyrKit

struct FTPPredictionTests {
  static let calendar = Calendar.training
  static let today = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_750_000_000))

  static func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: today)! }

  /// Fitness rising from `from` to `to` over the last 112 days.
  static func fitness(from start: Double, to end: Double, days: Int = 112) -> [FitnessPoint] {
    (0..<days).map { index in
      let value = start + (end - start) * Double(index) / Double(days - 1)
      return FitnessPoint(date: day(index - days + 1), tss: value, fitness: value, fatigue: value, form: 0)
    }
  }

  /// Weekly eFTP ending today, following fitness by `wattsPerPoint`.
  static func history(_ fitness: [FitnessPoint], wattsPerPoint: Double, weeks: Int = 16) -> [(Date, Double)] {
    (0..<weeks).reversed().compactMap { offset in
      fitness.first { calendar.isDate($0.date, inSameDayAs: day(-7 * offset)) }.map { ($0.date, 200 + wattsPerPoint * $0.fitness) }
    }
  }

  static func forecast(from today: FitnessPoint, dailyTSS: Double, days: Int = 28) -> [FitnessPoint] {
    var points = [today]
    var fitness = today.fitness
    for index in 1...days {
      fitness += (dailyTSS - fitness) / 42
      points.append(FitnessPoint(date: day(index), tss: dailyTSS, fitness: fitness, fatigue: fitness, form: 0))
    }
    return points
  }

  @Test func tooLittleHistoryMeansNoPrediction() throws {
    let fitness = Self.fitness(from: 40, to: 60)
    let today = try #require(fitness.last)
    let history = Self.history(fitness, wattsPerPoint: 1)
    let ahead = Self.forecast(from: today, dailyTSS: 70)
    #expect(FTPPredictor.predict(currentFTP: 260, history: Array(history.suffix(5)), fitness: fitness, forecast: ahead) == nil)
    #expect(FTPPredictor.predict(currentFTP: 260, history: history, fitness: Array(fitness.suffix(30)), forecast: ahead) == nil)
    #expect(FTPPredictor.predict(currentFTP: 260, history: history, fitness: fitness, forecast: Array(ahead.prefix(10))) == nil)
    #expect(FTPPredictor.predict(currentFTP: 0, history: history, fitness: fitness, forecast: ahead) == nil)
  }

  @Test func detrainingPlanGivesAFallingRange() throws {
    let fitness = Self.fitness(from: 40, to: 60)
    let today = try #require(fitness.last)
    let prediction = try #require(FTPPredictor.predict(
      currentFTP: 260, history: Self.history(fitness, wattsPerPoint: 1), fitness: fitness,
      forecast: Self.forecast(from: today, dailyTSS: 0)))
    #expect(prediction.fitnessChange < -20)
    #expect(prediction.high < 260)
    #expect(prediction.low < prediction.high)
    #expect(Self.calendar.isDate(prediction.date, inSameDayAs: Self.day(28)))
  }

  @Test func buildingPlanGivesARisingRangeWiderThanTheEstimateError() throws {
    let fitness = Self.fitness(from: 40, to: 50)
    let today = try #require(fitness.last)
    let prediction = try #require(FTPPredictor.predict(
      currentFTP: 260, history: Self.history(fitness, wattsPerPoint: 0.8), fitness: fitness,
      forecast: Self.forecast(from: today, dailyTSS: 85)))
    #expect(prediction.fitnessChange > 15)
    #expect((prediction.low + prediction.high) / 2 > 260)
    #expect(prediction.low > 260 * 0.97)
    #expect(prediction.high - prediction.low > 260 * 0.06)
  }

  @Test func responseComesFromTheRidersTrendWithinBounds() throws {
    let fitness = Self.fitness(from: 40, to: 60)
    let (response, basis) = FTPPredictor.riderResponse(
      history: Self.history(fitness, wattsPerPoint: 0.5), fitness: fitness, calendar: Self.calendar)
    let mean = Self.history(fitness, wattsPerPoint: 0.5).reduce(0) { $0 + $1.1 } / 16
    #expect(basis == .yourTrend)
    #expect(abs(response - 0.5 / mean) < 1e-9)
    // eFTP that fell while fitness rose, or soared, stays within the plausible response.
    #expect(FTPPredictor.riderResponse(history: Self.history(fitness, wattsPerPoint: -2), fitness: fitness, calendar: Self.calendar).0 == 0.001)
    #expect(FTPPredictor.riderResponse(history: Self.history(fitness, wattsPerPoint: 10), fitness: fitness, calendar: Self.calendar).0 == 0.006)
  }

  @Test func flatFitnessFallsBackToATypicalResponse() {
    let fitness = Self.fitness(from: 55, to: 58)
    let (response, basis) = FTPPredictor.riderResponse(
      history: Self.history(fitness, wattsPerPoint: 1), fitness: fitness, calendar: Self.calendar)
    #expect(basis == .typical)
    #expect(response == FTPPredictor.typicalResponse)
  }
}
