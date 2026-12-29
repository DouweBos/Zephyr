import Foundation
import Testing
@testable import ZephyrKit

struct SyncedHealthTests {
  private let today = Calendar.training.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 9)) ?? .now

  private func marker(_ kind: HealthMarker.Kind, low: Bool) -> HealthMarker {
    HealthMarker(kind: kind, value: low ? 45 : 58, normalLow: 52, normalHigh: 64, status: low ? .low : .normal)
  }

  @Test func theMacSeesEachMarkersWeekAndWhenItLastCame() throws {
    var profile = AthleteProfile()
    #expect(SyncedHealth(profile: profile, today: today).isEmpty)
    for back in 1...4 {
      let day = try #require(Calendar.training.date(byAdding: .day, value: -back, to: today))
      profile.recordHealth([marker(.hrv, low: back <= 2)], on: day)
    }
    let synced = SyncedHealth(profile: profile, today: today)
    let yesterday = try #require(Calendar.training.date(byAdding: .day, value: -1, to: Calendar.training.startOfDay(for: today)))
    #expect(synced.lastSynced == yesterday)
    #expect(!synced.isCurrent(today: today), "today's summary hasn't come yet")
    let hrv = try #require(synced.weeks.first { $0.kind == .hrv })
    #expect(hrv.days.count == 7 && hrv.days.last?.marker == nil)
    #expect(hrv.syncedDays == 4 && hrv.strainDays == 2)
    #expect(hrv.latest?.day == yesterday)
    #expect(synced.weeks.first { $0.kind == .sleep }?.latest == nil)

    profile.recordHealth([marker(.hrv, low: false)], on: today)
    #expect(SyncedHealth(profile: profile, today: today).isCurrent(today: today))
  }
}
