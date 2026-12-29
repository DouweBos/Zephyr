import Foundation
import Testing
@testable import ZephyrKit

struct DurabilityWorkTests {
  init() { TestCatalog.load() }

  func profile(weight: Double, ftp: Double?) -> AthleteProfile {
    var profile = AthleteProfile(weightKg: weight, ftpOverride: ftp)
    profile.availability[.saturday] = 240
    return profile
  }

  func work(_ profile: AthleteProfile) throws -> Double {
    let template = try #require(DurabilityWork.template(for: profile, max: 240))
    return DurabilityWork.priorWork(template, ftp: profile.ftpOverride ?? 3 * profile.weightKg, weightKg: profile.weightKg)
  }

  @Test func priorWorkIsSetPerRiderInsideTenToFifteenKJPerKg() throws {
    let riders = [profile(weight: 85, ftp: 200), profile(weight: 72, ftp: 250), profile(weight: 62, ftp: 290),
                  profile(weight: 70, ftp: nil)]
    for rider in riders {
      let kj = try work(rider)
      #expect(DurabilityWork.target.contains(kj), "\(rider.weightKg) kg \(rider.ftpOverride ?? 0) W: \(kj)")
    }
    // A low-FTP rider rides longer before the tired effort than a strong one.
    let weak = try #require(DurabilityWork.template(for: riders[0], max: 240))
    let strong = try #require(DurabilityWork.template(for: riders[2], max: 240))
    #expect(weak.durationMinutes() > strong.durationMinutes())
    #expect(weak.test == .aerobicDurability && strong.test == .aerobicDurability)
  }

  @Test func theWeekPlansTheRidersLength() throws {
    let rider = profile(weight: 62, ftp: 290)
    let week = WeekPlanner.plan(weekStart: Date(timeIntervalSince1970: 1_780_000_000),
                                position: CyclePosition(cycle: 4, weekInCycle: 3, phase: .build),
                                targetTSS: 500, profile: rider, test: .aerobicDurability)
    let expected = try #require(DurabilityWork.template(for: rider, max: 240))
    #expect(week.sessions.contains { $0.kind.templateID == expected.id })
  }
}
