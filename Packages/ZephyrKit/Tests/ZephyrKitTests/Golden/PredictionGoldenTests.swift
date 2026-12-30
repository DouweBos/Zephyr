import Foundation
import Testing
@testable import ZephyrKit

/// Goldens for FTP prediction and its log, the fitted fatigue constant and RPE calibration.
struct PredictionGoldenTests {
  init() { TestCatalog.load() }
  typealias M = MetricsGolden

  struct PredictionJSON: Encodable {
    let date: Date, low: Double, high: Double, fitnessChange: Double, basis: String
    init(_ p: FTPPrediction) { (date, low, high, fitnessChange, basis) = (p.date, p.low, p.high, p.fitnessChange, p.basis.rawValue) }
  }


  static let today = M.day(2026, 3, 26)

  struct LogStep: Encodable {
    let today: Date, prediction: PredictionJSON?, currentFTP: Double, eFTP: Double
  }

  @Test func rpeCalibration() throws {
    var cases: [Golden.Case] = []
    var rng = Golden.Seeded(state: 0x2BE)
    let start = M.day(2026, 1, 5, hour: 18)
    for i in 0..<80 {
      let scale = 0.4 + rng.unit() * 1.3, exponent = 0.8 + rng.unit() * 2.4
      let flat = rng.chance(0.15)
      let activities = (0..<rng.int(0...40)).map { n -> Activity in
        let rpe = flat ? 6.0 : Double(rng.int(0...11))
        let hours = Double(rng.int(1...12)) / 4
        var ride = Activity(id: "r\(n)", source: .zephyr, name: "Ride", sport: rng.pick([.ride, .ride, .virtualRide, .strength]),
                            startDate: start.addingTimeInterval(Double(n) * 86_400), durationSec: Int(hours * 3600),
                            movingSec: rng.chance(0.2) ? Int(hours * 3000) : nil, avgPower: rng.chance(0.9) ? 200 : nil,
                            tss: rng.chance(0.95) ? (hours * 100 * scale * pow(max(rpe, 1) / 10, exponent) * (0.9 + 0.2 * rng.unit()) * 8).rounded() / 8 : nil)
        ride.sessionRPE = rng.chance(0.85) ? rpe : nil
        return ride
      }
      cases.append(Golden.Case("seeded-\(i)", input: goldenObject(["activities": activities]), output: goldenObject([
        "fit": RPECalibration.fit(activities: activities), "rated": RPECalibration.ratedRides(activities),
      ])))
    }
    try Golden.check("metrics/rpe-calibration", cases)
  }
}
