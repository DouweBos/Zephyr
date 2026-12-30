import Foundation
import Testing
@testable import ZephyrKit

/// Sick, injured or travelling: the plan pauses, readiness leaves those days out, and the rider eases back in.
struct PlanBreakTests {
  init() { TestCatalog.load() }

  let calendar = Calendar.training
  var monday: Date { calendar.startOfWeek(for: Date(timeIntervalSince1970: 1_767_000_000)) }
  func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: monday)! }

  @Test func readinessLeavesMarkedDaysOutOfItsBaseline() throws {
    let now = monday.addingTimeInterval(8 * 3600)
    // A steady 60 ms baseline, except ten sick days in it at 30 ms.
    let sick = Set((10..<20).map { ISO8601.day(day(-$0)) })
    let samples = (0..<35).map { back -> HealthSample in
      let date = calendar.date(byAdding: .day, value: -back, to: now)!
      return HealthSample(date: date, value: (10..<20).contains(back) ? 30 : 60 + Double(back % 3))
    }
    let readings = HealthReadings(hrv: samples, restingHeartRate: [], sleep: [])
    let counted = try #require(HealthBaseline.assess(readings, on: now)[.hrv]?.marker)
    let excluded = try #require(HealthBaseline.assess(readings, on: now, excluding: sick)[.hrv]?.marker)
    #expect(excluded.normalLow > counted.normalLow, "the sick days no longer drag the normal range down")
    #expect(excluded.normalLow > 55)
  }

}
