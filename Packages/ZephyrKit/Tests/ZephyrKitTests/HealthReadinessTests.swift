import Foundation
import Testing
@testable import ZephyrKit

/// Health markers as the profile keeps them, a daily summary that expires.
struct HealthReadinessTests {
  let calendar = Calendar.training
  let today = Calendar.training.startOfDay(for: Date(timeIntervalSince1970: 1_780_000_000))

  func day(_ back: Int, hour: Double = 6) -> Date {
    calendar.date(byAdding: .day, value: -back, to: today)!.addingTimeInterval(hour * 3600)
  }

  @Test func healthSyncsInTheProfileAsADailySummaryAndExpires() throws {
    var profile = AthleteProfile()
    let markers = [HealthMarker(kind: .hrv, value: 48, normalLow: 52, normalHigh: 61, status: .low),
                   HealthMarker(kind: .sleep, value: 6.5, normalLow: 6.8, normalHigh: 8.1, status: .low, shortNights: 2)]
    let first = profile.recordHealth(markers, on: day(20))
    let second = profile.recordHealth(markers, on: today)
    let again = profile.recordHealth(markers, on: today)
    #expect(first && second && !again)
    #expect(profile.health?.keys.count == 1 && profile.healthMarkers(on: today) == markers)
    let synced = try JSONDecoder().decode(AthleteProfile.self, from: JSONEncoder().encode(profile))
    #expect(synced.healthMarkers(on: today) == markers)
    let cleared = profile.recordHealth([], on: today)
    #expect(cleared && profile.health == nil)
  }
}
