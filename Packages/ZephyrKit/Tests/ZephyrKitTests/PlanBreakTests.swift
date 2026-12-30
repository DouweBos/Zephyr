import Foundation
import Testing
@testable import ZephyrKit

/// Sick, injured or travelling: the plan pauses, readiness leaves those days out, and the rider eases back in.
struct PlanBreakTests {
  init() { TestCatalog.load() }

  let calendar = Calendar.training
  var monday: Date { calendar.startOfWeek(for: Date(timeIntervalSince1970: 1_767_000_000)) }
  func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: monday)! }


  @Test func breaksStartEndAndForgetTheirDays() {
    var profile = Fixtures.athlete
    profile.startBreak(.injured, on: day(1))
    profile.startBreak(.travelling, on: day(2))
    #expect(profile.breaks?.count == 1 && profile.ongoingBreak?.reason == .travelling, "one break, its reason updated")
    #expect(profile.breakDays(through: day(3)) == Set([1, 2, 3].map { ISO8601.day(day($0)) }))
    profile.endBreak(on: day(5))
    #expect(profile.ongoingBreak == nil)
    #expect(profile.breakDays(through: day(10)).count == 4)
    #expect(profile.activeBreak(on: day(4)) != nil && profile.activeBreak(on: day(5)) == nil)
    // A break ended the day it started was a slip: it's gone.
    profile.startBreak(.sick, on: day(6))
    profile.endBreak(on: day(6).addingTimeInterval(3600))
    #expect(profile.breaks?.count == 1)
    // Ended breaks are forgotten after six weeks.
    profile.startBreak(.sick, on: day(60))
    #expect(profile.breaks?.count == 1 && profile.ongoingBreak != nil)
  }

  @Test func theReturnRampStartsLowerAndGrowsWithTheTimeOff() throws {
    let short = ReturnRamp(start: monday, daysOff: 4), long = ReturnRamp(start: monday, daysOff: 20)
    #expect(try #require(short.share(on: monday)) > (try #require(long.share(on: monday))))
    #expect(short.length == 4 && long.length == 20)
    #expect(ReturnRamp(start: monday, daysOff: 40).length == ReturnRamp.maximumDays)
    #expect(short.share(on: day(4)) == nil, "back to normal once the ramp ends")
    #expect(try #require(long.share(on: day(10))) > (try #require(long.share(on: day(1)))), "it climbs")
    #expect(long.isEasy(day(9)) && !long.isEasy(day(10)), "the first half stays easy")
    // Two days off come back as planned.
    var profile = Fixtures.athlete
    profile.breaks = [PlanBreak(reason: .sick, start: day(-2), end: monday)]
    #expect(profile.returnRamp() == nil)
    profile.breaks = [PlanBreak(reason: .sick, start: day(-10), end: monday)]
    #expect(profile.returnRamp()?.daysOff == 10)
  }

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
