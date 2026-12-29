import Foundation
import Testing
@testable import ZephyrKit

/// Recorded rides: the recorder's activity, laps and part loads, and the FIT file it saves as. The Rust
/// `workout::RideRecorder` and `fit` module's parity.
struct SimRecorderGoldenTests {
  /// One recorded second; `resume` (seconds since the start) picks the ride up after a gap before it.
  struct Sample: Encodable {
    var power: Double?
    var heartRate: Double?
    var cadence: Double?
    var source: PowerSource?
    var devices: [RideDevice] = []
    var distance: Double?
    var altitude: Double?
    var resume: Double?
  }

  struct Ride: Encodable {
    let name: String
    let start: Double
    let thresholdHR: Double
    let ftp: Double
    let samples: [Sample]
    let laps: [Int]
    let loads: [[Int]]
    let gearChanges: [GearChange]
    let elevationM: Double?
    let utcOffset: Int
  }

  static let start = 1_767_261_600.0
  static let trainer = PowerSource(kind: .trainer, name: "KICKR CORE 1A2B")
  static let meter = PowerSource(kind: .powerMeter, name: "Assioma Duo")

  static func samples(_ count: Int, seed: UInt64, power: Bool = true, heart: Bool = true, cadence: Bool = true,
                      road: Bool = true, resumeAt: Int? = nil, tie: Bool = false) -> [Sample] {
    var random = Golden.Seeded(state: seed)
    var metres = 0.0, height = 12.0
    return (0..<count).map { k in
      var s = Sample()
      if power, !random.chance(0.03) { s.power = (60 + random.unit() * 300).rounded() }
      if heart, !random.chance(0.05) { s.heartRate = (110 + random.unit() * 60).rounded() }
      if cadence, !random.chance(0.05) { s.cadence = 70 + random.unit() * 30 }
      if power { s.source = tie ? (k % 2 == 0 ? meter : trainer) : (k < count / 3 ? trainer : meter) }
      if k == 0 { s.devices = [RideDevice(trainer), RideDevice(kind: .heartRate, name: "HRM-Pro Plus")] }
      if k == count / 3 { s.devices = [RideDevice(meter), RideDevice(kind: .cadence, name: "Cadence ünïcødé sensor long")] }
      if road {
        metres += 6 + random.unit() * 6
        height += (random.unit() - 0.4) * 0.8
        s.distance = metres
        s.altitude = height
      }
      if k == resumeAt { s.resume = Double(k + 130) + 0.7 }
      return s
    }
  }

  static let rides: [Ride] = [
    Ride(name: "full", start: start, thresholdHR: 168, ftp: 250, samples: samples(900, seed: 11, resumeAt: 600),
         laps: [0, 120, 120, 450, 2000, -5], loads: [[0, 300], [200, 1000], [-10, 50], [900, 950]],
         gearChanges: [GearChange(second: 0, gear: 12), GearChange(second: 40, gear: 14), GearChange(second: 40, gear: 15),
                       GearChange(second: 610, gear: 30)], elevationM: 123.4, utcOffset: 3600),
    Ride(name: "heart-only", start: start + 86400 * 180, thresholdHR: 172, ftp: 230, samples: samples(400, seed: 12, power: false),
         laps: [], loads: [[0, 400]], gearChanges: [], elevationM: nil, utcOffset: 7200),
    Ride(name: "nothing", start: start, thresholdHR: 168, ftp: 250,
         samples: samples(200, seed: 13, power: false, heart: false, cadence: false, road: false),
         laps: [100], loads: [[0, 100]], gearChanges: [], elevationM: nil, utcOffset: 3600),
    Ride(name: "short", start: start, thresholdHR: 168, ftp: 250, samples: samples(20, seed: 14, road: false),
         laps: [], loads: [[5, 15]], gearChanges: [], elevationM: nil, utcOffset: 3600),
    Ride(name: "tie", start: start, thresholdHR: 168, ftp: 280, samples: samples(120, seed: 15, tie: true),
         laps: [60], loads: [], gearChanges: [GearChange(second: 3, gear: 1)], elevationM: 4, utcOffset: 3600),
  ]

  static func recorder(_ ride: Ride) -> RideRecorder {
    var recorder = RideRecorder(startDate: Date(timeIntervalSince1970: ride.start))
    for s in ride.samples {
      if let resume = s.resume { recorder.resume(at: Date(timeIntervalSince1970: ride.start + resume)) }
      recorder.record(power: s.power, heartRate: s.heartRate, cadence: s.cadence, source: s.source, devices: s.devices)
      if let distance = s.distance { recorder.record(distanceM: distance, altitudeM: s.altitude ?? 0) }
    }
    return recorder
  }

  static func profile(_ ride: Ride) -> AthleteProfile {
    var profile = AthleteProfile()
    profile.thresholdHeartRateOverride = Int(ride.thresholdHR)
    return profile
  }

  /// The saved activity as the ride finishes it: laps, gears and climbing set on top of the recorder's.
  static func activity(_ ride: Ride) -> Activity {
    let recorder = recorder(ride)
    var activity = recorder.activity(name: ride.name, sessionID: nil, ftp: ride.ftp, profile: profile(ride))
    activity.laps = ride.laps.isEmpty ? [] : recorder.laps(at: ride.laps)
    activity.gearChanges = ride.gearChanges.isEmpty ? nil : ride.gearChanges
    activity.elevationM = ride.elevationM
    activity.distanceM = recorder.distance.last
    return activity
  }

  @Test func recorders() throws {
    let cases = Self.rides.map { ride in
      let recorder = Self.recorder(ride)
      let a = Self.activity(ride)
      return Golden.Case(ride.name, input: ride, output: goldenObject([
        "time": recorder.time, "seconds": recorder.seconds, "elapsedSec": recorder.elapsedSec,
        "durationSec": a.durationSec, "movingSec": a.movingSec, "avgPower": a.avgPower, "normalizedPower": a.normalizedPower,
        "avgHeartRate": a.avgHeartRate, "maxHeartRate": a.maxHeartRate, "avgCadence": a.avgCadence, "kilojoules": a.kilojoules,
        "tss": a.tss, "meanMax": (a.meanMax ?? [:]).sorted { $0.key < $1.key }.map { [Double($0.key), $0.value] },
        "powerSource": a.powerSource, "devices": a.devices, "hasHeartRate": a.streams?.heartRate != nil,
        "hasCadence": a.streams?.cadence != nil, "hasDistance": a.streams?.distance != nil,
        "laps": a.laps.map { [AnyEncodable($0.startSec), AnyEncodable($0.durationSec), AnyEncodable($0.avgPower), AnyEncodable($0.avgHeartRate)] },
        "loads": ride.loads.map { recorder.load(over: $0[0]..<max($0[0], $0[1]), ftp: ride.ftp, profile: Self.profile(ride)) },
      ]))
    }
    try SimGolden.check("workout-recorders", cases)
  }

  @Test func fitFiles() throws {
    let cases = Self.rides.map { ride in
      Golden.Case(ride.name, input: ride.name, output: FITEncoder.encode(Self.activity(ride)).map { String(format: "%02x", $0) }.joined())
    }
    try SimGolden.check("fit-rides", cases)
  }
}
