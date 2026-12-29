import Foundation
import Testing
@testable import ZephyrKit

struct RPECalibrationTests {
  /// A rider whose rated rides follow TSS/h = 100 × 0.8 × (RPE/10)^1.5.
  private func rides(_ count: Int) -> [Activity] {
    (0..<count).map { i in
      let rpe = Double(3 + i % 7), hours = 1.0 + Double(i % 3) * 0.5
      var ride = Activity(id: "r\(i)", source: .zephyr, name: "Ride", sport: .ride, startDate: Date(timeIntervalSince1970: Double(i) * 86_400),
                          durationSec: Int(hours * 3600), avgPower: 200,
                          tss: hours * 100 * 0.8 * pow(rpe / 10, 1.5))
      ride.sessionRPE = rpe
      return ride
    }
  }

  @Test func twentyRatedRidesWithPowerCalibrateTheMapping() throws {
    #expect(RPECalibration.fit(activities: rides(19)) == nil)
    var unrated = rides(30)
    for i in unrated.indices where i % 2 == 0 { unrated[i].sessionRPE = nil }
    #expect(RPECalibration.fit(activities: unrated) == nil)

    let fit = try #require(RPECalibration.fit(activities: rides(20)))
    #expect(fit.rides == 20)
    #expect(abs(fit.scale - 0.8) < 0.01 && abs(fit.exponent - 1.5) < 0.01)

    // A strength session is then scored on the rider's own scale.
    var profile = AthleteProfile()
    profile.rpeCalibration = fit
    let log = StrengthLog(templateID: "none", performedAt: .now, durationMinutes: 60,
                          exercises: [ExerciseLog(exerciseID: "squat", sets: [SetLog(reps: 5, weightKg: 80)])], sessionRPE: 7)
    let activity = Activity(id: "s", source: .zephyr, name: "Strength", sport: .strength, startDate: .now, durationSec: 3600, strength: log)
    let calibrated = TrainingLoad.score(activity, ftp: 250, profile: profile).0.tss ?? 0
    let conventional = TrainingLoad.score(activity, ftp: 250, profile: AthleteProfile()).0.tss ?? 0
    #expect(abs(calibrated - 80 * pow(0.7, 1.5)) < 1)
    #expect(abs(conventional - 49) < 1)
  }

  @Test func theFitStaysInBoundsAndNeedsASpreadForItsExponent() throws {
    let flat = rides(20).map { ride -> Activity in
      var ride = ride
      ride.sessionRPE = 6
      ride.tss = Double(ride.durationSec) / 3600 * 300
      return ride
    }
    let fit = try #require(RPECalibration.fit(activities: flat))
    #expect(fit.exponent == 2)
    #expect(fit.scale == 1.5)
  }
}
