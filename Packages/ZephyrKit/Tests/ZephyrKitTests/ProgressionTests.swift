import Foundation
import Testing
@testable import ZephyrKit

/// XP, levels and Garage unlocks: time trained earns XP, riding the plan as planned earns more, nothing costs any.
struct ProgressionTests {
  init() { TestCatalog.load() }

  let calendar = Calendar.training
  var monday: Date { calendar.startOfWeek(for: Date(timeIntervalSince1970: 1_767_000_000)) }

  func day(_ offset: Int, hour: Int = 18) -> Date {
    calendar.date(byAdding: .day, value: offset, to: monday)!.addingTimeInterval(Double(hour) * 3600)
  }

  func ride(_ id: String, on date: Date, minutes: Int, tss: Double, compliance: Double? = nil) -> Activity {
    var activity = Activity(id: id, source: .zephyr, name: "Ride", sport: .virtualRide, startDate: date, durationSec: minutes * 60,
                            tss: tss)
    if let compliance {
      activity.compliance = WorkoutCompliance(intervals: [.init(index: 1, seconds: 600, averageWatts: 250 * compliance,
                                                                targetWatts: 250, allOut: false)], loadRatio: 1)
    }
    return activity
  }

  func session(_ template: String, on offset: Int, tss: Double, done activityID: String? = nil, key: Bool = false) -> PlannedSession {
    PlannedSession(date: calendar.startOfDay(for: day(offset)), kind: .ride(templateID: template, variant: .indoor), plannedTSS: tss,
                   durationMinutes: 60, status: activityID == nil ? .planned : .completed, isKey: key, activityID: activityID)
  }

  @Test func levelsCostFiveHundredMoreXPEachToFifty() {
    #expect(Level.threshold(1) == 0)
    #expect(Level.threshold(2) == 1000)
    #expect(Level.threshold(3) == 2500)
    #expect(Level(xp: 2499).number == 2)
    #expect(Level(xp: 2500).number == 3)
    #expect(abs(Level(xp: 1750).progress - 0.5) < 0.001)
    #expect(Level(xp: 10_000_000).number == Level.maximum)
    #expect(Level(xp: 10_000_000).nextXP == nil)
  }

  @Test func levelsUnlockGarageItemsAndTheStandardLookIsFree() {
    let look = RiderLook.standard
    let worn: [GarageItem] = [.paint(look.jersey), .paint(look.accent), .paint(look.helmet), .paint(look.frame), .paint(look.fade),
                              .paint(look.socks), .paint(look.shoes), .design(look.design), .sponsor(look.sponsor), .lens(look.lens),
                              .rims(look.rims)]
    #expect(worn.allSatisfy { GarageUnlocks.isUnlocked($0, at: 1) })
    #expect(!GarageUnlocks.isUnlocked(.tanWalls, at: 9))
    #expect(GarageUnlocks.isUnlocked(.tanWalls, at: 10))
    #expect(GarageUnlocks.unlocked(from: 9, to: 11) == [.tanWalls, .lens(.gold)])
    #expect(GarageUnlocks.next(after: 10)?.item == .lens(.gold))
    #expect(Set(GarageUnlocks.schedule.map(\.level)).count == GarageUnlocks.schedule.count, "one unlock a level")
  }

  @Test func theTestFTPFromACurveMatchesTheStream() {
    let power = (0..<1500).map { $0 < 1200 ? 300.0 : 150 }
    #expect(FitnessTest.ftp20.ftp(from: power) == FitnessTest.ftp20.ftp(curve: PowerCurve.meanMax(power)))
    #expect(FitnessTest.ftp20.ftp(curve: [1200: 300]) == 279)
  }

}
