import Foundation
import Testing
@testable import ZephyrKit

struct FatigueFitTests {
  let calendar = Calendar.training
  let now = Calendar.training.startOfDay(for: Date(timeIntervalSince1970: 1_780_000_000))

  /// `days` of riding whose 20-minute power follows form computed with a fatigue constant of `trueDays`.
  func history(days: Int, trueDays: Double) -> [Activity] {
    let start = calendar.date(byAdding: .day, value: -days, to: now)!
    var fitness = 40.0, fatigue = 40.0
    var rides: [Activity] = []
    for day in 0..<days {
      // Blocks of hard and easy weeks swing fatigue widely.
      let week = day / 7
      let tss = week % 4 == 3 ? 20.0 : week % 4 == 2 ? 110 : 70 + Double((day * 37) % 30)
      let form = fitness - fatigue
      fitness += (tss - fitness) / 42
      fatigue += (tss - fatigue) / trueDays
      let date = calendar.date(byAdding: .day, value: day, to: start)!.addingTimeInterval(9 * 3600)
      // Day-to-day noise of about ±2%, as field efforts have.
      let noise = 0.02 * sin(Double(day) * 12.9898) * cos(Double(day) * 4.1414)
      let twenty = 260 * (1 + 0.006 * form + noise)
      rides.append(Activity(id: "d\(day)", source: .zephyr, name: "Ride", sport: .ride, startDate: date, durationSec: 3600,
                            tss: tss, meanMax: [300: twenty * 1.15, 1200: twenty]))
    }
    return rides
  }

  @Test func aYearOfDataFitsTheRidersFatigueConstant() throws {
    let fitted = try #require(FatigueFit.fit(activities: history(days: 400, trueDays: 11), now: now))
    #expect((10...12).contains(fitted))
  }

  @Test func underAYearItStaysOff() {
    #expect(FatigueFit.fit(activities: history(days: 300, trueDays: 11), now: now) == nil)
  }

  @Test func aRiderWhoFitsTheDefaultKeepsIt() {
    #expect(FatigueFit.fit(activities: history(days: 400, trueDays: 7), now: now) == nil)
  }
}
