import Foundation
import Testing
@testable import ZephyrKit

struct FTPConfidenceTests {
  let now = Date(timeIntervalSince1970: 1_780_000_000)
  let cp = 280.0, wPrime = 18_000.0

  func curve(_ durations: [Int], scale: Double = 1) -> [Int: Double] {
    Dictionary(uniqueKeysWithValues: durations.map { ($0, (cp + wPrime / Double($0)) * scale) })
  }

  func ride(_ daysAgo: Int, _ curve: [Int: Double]) -> Activity {
    Activity(id: "r\(daysAgo)", source: .zephyr, name: "Ride", sport: .ride,
             startDate: now.addingTimeInterval(-Double(daysAgo) * 86_400), durationSec: 3600, tss: 60, meanMax: curve)
  }

  @Test func aFitWithoutAnEffortOfTwelveMinutesIsNotTrusted() {
    let short = CriticalPower.estimate(curve: curve([180, 240, 300, 420, 600]))
    #expect(short.method == .insufficientData)
    let withTwenty = CriticalPower.estimate(curve: curve([180, 240, 300, 420, 600, 1200]))
    #expect(withTwenty.method == .criticalPower)
    let withTwelve = CriticalPower.estimate(curve: curve([180, 300, 720]))
    #expect(withTwelve.method == .criticalPower && abs(withTwelve.criticalPower - cp) < 1)
  }

  @Test func ageingHardEffortsLowerTheConfidence() {
    let all = [180, 300, 720, 1200]
    let fresh = CriticalPower.estimate(activities: [ride(70, curve(all)), ride(10, curve(all, scale: 0.97))], now: now)
    #expect(fresh.confidence == .good && fresh.lastHardEffortDaysAgo == 10 && fresh.confidenceNote == nil)

    // Only easy rides lately: the curve still holds the old bests, but they're six weeks old.
    let easy = curve(all, scale: 0.75)
    let aging = CriticalPower.estimate(activities: [ride(42, curve(all)), ride(5, easy)], now: now)
    #expect(aging.method == .criticalPower && aging.confidence == .lowered && aging.lastHardEffortDaysAgo == 42)

    let stale = CriticalPower.estimate(activities: [ride(70, curve(all)), ride(3, easy)], now: now)
    #expect(aging.confidenceNote == "Last hard effort 6 weeks ago, so it may read low")
    #expect(stale.confidence == .low && stale.confidenceNote == "Last hard effort 10 weeks ago, so it may read well low")
    #expect(stale.eFTP == aging.eFTP)
  }
}
