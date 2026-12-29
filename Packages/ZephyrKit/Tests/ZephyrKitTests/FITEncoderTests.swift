import Foundation
import Testing
@testable import ZephyrKit

/// A ride written as a FIT activity: a valid file whose records, laps and session carry the ride.
struct FITEncoderTests {
  /// Just enough of a FIT reader to check what was written: messages by global number, fields by number.
  struct Reader {
    var messages: [(global: UInt16, fields: [UInt8: UInt64])] = []

    init(_ data: Data) throws {
      let bytes = [UInt8](data)
      #expect(bytes[0] == 14 && String(decoding: bytes[8..<12], as: UTF8.self) == ".FIT")
      #expect(FITEncoder.crc(Data(bytes[0..<12])) == UInt16(bytes[12]) | UInt16(bytes[13]) << 8)
      let size = Int(bytes[4]) | Int(bytes[5]) << 8 | Int(bytes[6]) << 16 | Int(bytes[7]) << 24
      #expect(bytes.count == 14 + size + 2)
      #expect(FITEncoder.crc(Data(bytes[0..<(14 + size)])) == UInt16(bytes[14 + size]) | UInt16(bytes[15 + size]) << 8)
      var definitions: [UInt8: (UInt16, [(UInt8, Int)])] = [:]
      var at = 14
      while at < 14 + size {
        let header = bytes[at]; at += 1
        let local = header & 0x0F
        if header & 0x40 != 0 {
          let global = UInt16(bytes[at + 2]) | UInt16(bytes[at + 3]) << 8
          let count = Int(bytes[at + 4]); at += 5
          definitions[local] = (global, (0..<count).map { (bytes[at + $0 * 3], Int(bytes[at + $0 * 3 + 1])) })
          at += count * 3
        } else {
          let (global, fields) = try #require(definitions[local])
          var values: [UInt8: UInt64] = [:]
          for (number, size) in fields {
            values[number] = (0..<size).reduce(UInt64(0)) { $0 | UInt64(bytes[at + $1]) << (8 * $1) }
            at += size
          }
          messages.append((global, values))
        }
      }
    }

    func all(_ global: UInt16) -> [[UInt8: UInt64]] { messages.filter { $0.global == global }.map(\.fields) }
  }

  func ride() -> Activity {
    let power = (0..<600).map { $0 < 300 ? 180.0 : 260.0 }
    let streams = ActivityStreams(time: Array(0..<600), power: power, heartRate: power.map { $0 / 2 }, cadence: power.map { _ in 90 },
                                  distance: (0..<600).map { Double($0 + 1) * 9 }, altitude: (0..<600).map { 4 + Double($0) / 100 })
    var activity = Activity(id: "zephyr-1", source: .zephyr, name: "Zephyr Ride", sport: .virtualRide,
                            startDate: Date(timeIntervalSince1970: 1_767_000_000), durationSec: 600, distanceM: 5400,
                            elevationM: 6, avgPower: 220, normalizedPower: 225, avgHeartRate: 110, maxHeartRate: 130,
                            avgCadence: 90, streams: streams)
    activity.tss = 14.2
    activity.laps = [Lap(startSec: 0, durationSec: 300, avgPower: 180), Lap(startSec: 300, durationSec: 300, avgPower: 260)]
    return activity
  }

  @Test func aRideBecomesAValidActivityFileWithItsRecordsLapsAndSession() throws {
    let data = FITEncoder.encode(ride())
    if let out = ProcessInfo.processInfo.environment["ZEPHYR_FIT_OUT"] { try data.write(to: URL(fileURLWithPath: out)) }
    let file = try Reader(data)
    #expect(file.all(0).first?[0] == 4)
    let records = file.all(20)
    #expect(records.count == 600)
    let start = UInt64(FITEncoder.timestamp(Date(timeIntervalSince1970: 1_767_000_000)))
    #expect(records[0][253] == start && records[599][253] == start + 599)
    #expect(records[0][7] == 180 && records[400][7] == 260 && records[400][3] == 130 && records[400][4] == 90)
    #expect(records[599][5] == 540_000 && records[0][2] == (4 + 500) * 5)
    let laps = file.all(19)
    #expect(laps.count == 2 && laps[1][19] == 260 && laps[1][7] == 300_000 && laps[1][9] == 270_000)
    let session = try #require(file.all(18).first)
    #expect(session[5] == 2 && session[6] == 58 && session[9] == 540_000 && session[34] == 225 && session[35] == 142)
    #expect(session[26] == 2 && file.all(34).first?[1] == 1)
  }

  @Test func virtualGearChangesBecomeRearGearEvents() throws {
    var activity = ride()
    activity.gearChanges = [GearChange(second: 0, gear: 12), GearChange(second: 95, gear: 14), GearChange(second: 300, gear: 9)]
    let file = try Reader(FITEncoder.encode(activity))
    let start = UInt64(FITEncoder.timestamp(activity.startDate))
    let gears = file.all(21).filter { $0[0] == 43 }
    #expect(gears.map { $0[253] } == [start, start + 95, start + 300])
    #expect(gears.map { $0[3] } == [12, 14, 9], "the gear as rear_gear_num, no teeth")
    #expect(gears.allSatisfy { $0[1] == 3 })
    // The start and stop events and every record are still there; a ride without gears writes none.
    #expect(file.all(21).filter { $0[0] == 0 }.count == 2 && file.all(20).count == 600)
    #expect(try Reader(FITEncoder.encode(ride())).all(21).allSatisfy { $0[0] == 0 })
    let decoded = try JSONDecoder().decode(Activity.self, from: JSONEncoder().encode(activity))
    #expect(decoded.gearChanges == activity.gearChanges)
  }

  @Test func missingStreamsWriteFITsInvalidValuesAndOneLap() throws {
    var activity = ride()
    activity.streams = ActivityStreams(time: Array(0..<120), power: Array(repeating: 200, count: 120))
    activity.laps = []
    activity.avgHeartRate = nil
    let file = try Reader(FITEncoder.encode(activity))
    #expect(file.all(20).first?[3] == 0xFF && file.all(20).first?[5] == 0xFFFF_FFFF)
    #expect(file.all(19).count == 1 && file.all(19).first?[15] == 0xFF)
  }
}

extension FITEncoderTests {
  @Test func thePowerSourceIsWrittenAsADeviceInfo() throws {
    var activity = ride()
    activity.powerSource = PowerSource(kind: .powerMeter, name: "Assioma DUO 4C2E")
    let data = FITEncoder.encode(activity)
    let device = try #require(try Reader(data).all(23).first)
    #expect(device[0] == 1 && device[1] == 2 && device[25] == 3, "a Bluetooth bike power meter")
    #expect(data.range(of: Data("Assioma DUO 4C2E".utf8)) != nil)
    activity.powerSource = PowerSource(kind: .trainer, name: "KICKR CORE 5A1B")
    #expect(try Reader(FITEncoder.encode(activity)).all(23).first?[1] == 7, "a Bluetooth bike trainer")
    #expect(try Reader(FITEncoder.encode(ride())).all(23).isEmpty)
    #expect(try Reader(data).all(20).count == 600)
  }

  @Test func theTrainerAndSensorsAreNamedBesideThePowerSource() throws {
    var activity = ride()
    activity.powerSource = PowerSource(kind: .powerMeter, name: "Assioma DUO 4C2E")
    activity.devices = [RideDevice(kind: .trainer, name: "KICKR CORE 5A1B"), RideDevice(kind: .powerMeter, name: "Assioma DUO 4C2E"),
                        RideDevice(kind: .cadence, name: "Wahoo CADENCE 81F0"), RideDevice(kind: .heartRate, name: "HRM-Pro")]
    let data = FITEncoder.encode(activity)
    let devices = try Reader(data).all(23)
    #expect(devices.map { $0[0] } == [1, 2, 3, 4], "each its own index, the power source first")
    #expect(devices.map { $0[1] } == [2, 7, 5, 1], "power meter, trainer, cadence sensor, heart rate")
    for name in ["Assioma DUO 4C2E", "KICKR CORE 5A1B", "Wahoo CADENCE 81F0", "HRM-Pro"] {
      #expect(data.range(of: Data(name.utf8)) != nil)
    }
    // The recorder keeps each device once, in the order it first supplied a reading.
    var recorder = RideRecorder()
    let kickr = RideDevice(kind: .trainer, name: "KICKR CORE 5A1B"), cadence = RideDevice(kind: .cadence, name: "Wahoo CADENCE 81F0")
    recorder.record(power: 200, heartRate: nil, cadence: 90, devices: [kickr])
    recorder.record(power: 200, heartRate: nil, cadence: 90, devices: [kickr, cadence])
    let saved = recorder.activity(name: "Ride", sessionID: nil, ftp: 250, profile: AthleteProfile())
    #expect(saved.devices == [kickr, cadence])
    let decoded = try JSONDecoder().decode(Activity.self, from: JSONEncoder().encode(saved))
    #expect(decoded.devices == [kickr, cadence], "it survives sync")
  }
}
