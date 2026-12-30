import Foundation
import Testing
@testable import ZephyrKit

struct DashboardTests {
  init() { TestCatalog.load() }

  let start = Date(timeIntervalSince1970: 1_767_000_000)

  @Test func checkInsSyncInTheProfileAndExpire() {
    var profile = AthleteProfile()
    let today = start.addingTimeInterval(20 * 86_400)
    profile.checkIn(.tired, on: start)
    profile.checkIn(.good, on: today)
    #expect(profile.feeling(on: today) == .good)
    #expect(profile.feeling(on: start) == nil, "older than two weeks is pruned")
  }

  @Test func fatigueConstantAndThresholdHeartRateAreTheRiders() {
    var profile = AthleteProfile(maxHeartRate: 190)
    #expect(profile.thresholdHeartRate == 171 && profile.fatigueTimeConstant == 7)
    profile.thresholdHeartRateOverride = 165
    profile.fatigueDays = 20
    #expect(profile.thresholdHeartRate == 165 && profile.fatigueTimeConstant == 12)
  }

  @Test func recordsBeatEarlierRidesOnly() {
    let old = Activity(id: "o", source: .zephyr, name: "Old", sport: .ride, startDate: start, durationSec: 3600,
                       meanMax: [60: 400, 300: 300])
    let new = Activity(id: "n", source: .zephyr, name: "New", sport: .ride, startDate: start.addingTimeInterval(40 * 86_400),
                       durationSec: 3600, meanMax: [60: 420, 300: 290, 1200: 260])
    let records = TrainingSummary.records([old, new], since: start.addingTimeInterval(30 * 86_400))
    #expect(records.map(\.seconds) == [60])
    #expect(records.first?.previous == 400)
  }

}
