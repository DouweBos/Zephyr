import Foundation
import Testing
@testable import ZephyrKit

/// Above-normal HRV, HRV per source, short sleep in a row and soreness.
struct ReadinessSignalsTests {
  let base = HealthReadinessTests()
  var today: Date { base.today }

  @Test func theHRVBaselineUsesThePreferredSourceOnly() throws {
    // A watch reading 60 for months, then a ring that reads 45 for the same rider this week.
    var data = HealthReadings()
    for back in 0..<60 {
      data.hrv.append(HealthSample(date: base.day(back), value: back.isMultiple(of: 2) ? 62 : 58, source: "Watch"))
    }
    for back in 0..<5 { data.hrv.append(HealthSample(date: base.day(back, hour: 3), value: 45, source: "Ring")) }
    data.hrv.append(HealthSample(date: base.day(0, hour: 8), value: 44, source: "Ring"))

    #expect(HealthBaseline.hrvSources(data) == ["Ring", "Watch"])
    #expect(HealthBaseline.preferredHRVSource(data, picked: nil) == "Ring")
    // The ring alone has no baseline yet, so its lower values aren't read as a dip.
    #expect(HealthBaseline.assess(data, on: today)[.hrv] == .learning(days: 5))

    let watch = try #require(HealthBaseline.markers(data, on: today, hrvSource: "Watch").first { $0.kind == .hrv })
    #expect(watch.status == .normal && watch.source == "Watch")
    // A pick with no readings falls back to the latest source.
    #expect(HealthBaseline.preferredHRVSource(data, picked: "Band") == "Ring")
  }

}
