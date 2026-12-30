import Foundation
import Testing
@testable import ZephyrKit

/// Goldens for the backend's FIT reader: rides recorded as the app records them, written by FITEncoder, and every
/// message FITDecoder reads back from the bytes, raw. The TypeScript side decodes the same bytes and rebuilds the ride.
struct FITActivityGoldenTests {
  init() { TestCatalog.load() }

  struct MessageFacts: Encodable {
    let global: UInt16
    let fields: [String: AnyEncodable]
  }

  static func facts(_ data: Data) throws -> [MessageFacts] {
    try FITDecoder.decode(data).map { message in
      MessageFacts(global: message.global, fields: Dictionary(uniqueKeysWithValues: message.fields.map { number, value in
        let encoded: AnyEncodable = switch value {
        case .integers(let values): AnyEncodable(["integers": values])
        case .string(let text): AnyEncodable(["string": text])
        case .bytes(let bytes): AnyEncodable(["bytes": bytes.base64EncodedString()])
        }
        return (String(number), encoded)
      }))
    }
  }

  /// A ride of `seconds` samples from the seeded generator: whole watts, beats and rpm, as sensors report them.
  static func recorded(_ rng: inout Golden.Seeded, seconds: Int, heart: Bool, cadence: Bool, road: Bool,
                       gapAt: Int? = nil, laps: [Int] = []) -> Activity {
    var recorder = RideRecorder(startDate: Date(timeIntervalSince1970: 1_798_416_000 + Double(rng.int(0...86_400))))
    var watts = Double(rng.int(120...220)), metres = 0.0, height = Double(rng.int(0...400))
    for second in 0..<seconds {
      if second == gapAt { recorder.resume(at: recorder.startDate.addingTimeInterval(Double(second + rng.int(30...900)))) }
      watts = max(0, min(900, watts + Double(rng.int(-25...25))))
      let coasting = rng.chance(0.03)
      recorder.record(power: coasting ? 0 : watts, heartRate: heart ? Double(rng.int(110...175)) : nil,
                      cadence: cadence ? (coasting ? 0 : Double(rng.int(70...100))) : nil)
      if road {
        metres += 6 + rng.unit() * 6
        height += (rng.unit() - 0.45) * 0.8
        recorder.record(distanceM: metres, altitudeM: height)
      }
    }
    var activity = recorder.activity(name: "Golden ride", sessionID: nil, ftp: 250, profile: AthleteProfile(maxHeartRate: 190))
    if !laps.isEmpty { activity.laps = recorder.laps(at: laps) }
    return activity
  }

  @Test func recordedRides() throws {
    var rng = Golden.Seeded(state: 112)
    var cases: [Golden.Case] = []
    func add(_ name: String, _ activity: Activity) throws {
      let data = FITEncoder.encode(activity)
      cases.append(Golden.Case(name, input: goldenObject(["base64": data.base64EncodedString(), "activity": activity]),
                               output: goldenObject(["messages": try Self.facts(data)])))
    }
    try add("full ride with laps", Self.recorded(&rng, seconds: 420, heart: true, cadence: true, road: true, laps: [120, 300]))
    try add("power only", Self.recorded(&rng, seconds: 200, heart: false, cadence: false, road: false))
    try add("resumed ride", Self.recorded(&rng, seconds: 300, heart: true, cadence: true, road: true, gapAt: 140, laps: [200]))
    try add("short ride", Self.recorded(&rng, seconds: 20, heart: true, cadence: false, road: true))
    let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("Fixtures/WorkoutImport")
    for file in ["intervals.fit", "nested.fit", "running.fit"] {
      let data = try Data(contentsOf: fixtures.appendingPathComponent(file))
      cases.append(Golden.Case("fixture \(file)", input: goldenObject(["fixture": file]),
                               output: goldenObject(["messages": try Self.facts(data)])))
    }
    try Golden.check("fit/activities", cases)
  }
}
