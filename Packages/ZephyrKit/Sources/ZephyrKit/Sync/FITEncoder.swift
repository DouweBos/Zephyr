import Foundation

/// Writes a ride as a FIT activity file (Garmin's FIT protocol 2.0): what Strava, Garmin Connect, TrainingPeaks and
/// intervals.icu take as an upload. One record a second with power, heart rate, cadence, distance and altitude when
/// recorded, a lap per lap marked (one for the whole ride otherwise), a cycling session and the activity. Virtual gear
/// changes go in as rear gear change events, the gear as the rear gear number with no tooth count (virtual gears have none).
/// The power source and every other trainer and sensor the ride used are device info messages: Bluetooth devices by name. A ride resumed after
/// the app closed is one file: its timer stops at the last sample before the gap and starts again at the first after it.
public enum FITEncoder {
  /// FIT time counts from 1989-12-31 00:00 UTC.
  static let epochOffset: TimeInterval = 631_065_600

  public static func encode(_ activity: Activity) -> Data {
    var writer = Writer()
    let start = timestamp(activity.startDate)
    let streams = activity.streams
    let time = streams?.time ?? []
    let seconds = max(activity.durationSec, (time.last ?? -1) + 1, time.count)
    let timer = activity.movingSec ?? seconds
    let end = start + UInt32(seconds)
    // Sample index to seconds since the start: the same until a resumed ride's gap.
    func clock(_ index: Int) -> UInt32 {
      guard !time.isEmpty else { return UInt32(max(0, index)) }
      return index < time.count ? UInt32(time[max(0, index)]) : UInt32(time[time.count - 1] + 1 + index - time.count)
    }
    let distance = streams?.distance
    let totalDistance = activity.distanceM ?? distance?.last

    writer.define(.fileID, [(0, .enumeration), (1, .uint16), (2, .uint16), (3, .uint32z), (4, .uint32)])
    writer.data(.fileID, [.u8(4), .u16(255), .u16(1), .u32(1), .u32(start)])
    writer.define(.event, [(253, .uint32), (0, .enumeration), (1, .enumeration)])
    writer.data(.event, [.u32(start), .u8(0), .u8(0)])

    let devices = deviceInfos(activity)
    if !devices.isEmpty {
      writer.define(.deviceInfo, [(253, .uint32), (0, .uint8), (1, .uint8), (2, .uint16), (25, .enumeration), (27, .string)])
    }
    for (index, device) in devices.enumerated() {
      writer.data(.deviceInfo, [.u32(start), .u8(UInt8(index + 1)), .u8(bleType(device.kind)), .u16(255), .u8(3), .text(device.name)])
    }

    writer.define(.record, [(253, .uint32), (7, .uint16), (3, .uint8), (4, .uint8), (5, .uint32), (2, .uint16)])
    // Event 43 (rear_gear_change), type 3 (marker); data packs rear_gear_num in its low byte, the other gear bytes 0 (invalid).
    let gears = Dictionary((activity.gearChanges ?? []).map { ($0.second, $0.gear) }, uniquingKeysWith: { _, last in last })
    if !gears.isEmpty { writer.define(.event, [(253, .uint32), (0, .enumeration), (1, .enumeration), (3, .uint32)], local: gearLocal) }
    for second in 0..<time.count {
      if second > 0, time[second] - time[second - 1] > 1 {
        writer.data(.event, [.u32(start + UInt32(time[second - 1] + 1)), .u8(0), .u8(4)])
        writer.data(.event, [.u32(start + UInt32(time[second])), .u8(0), .u8(0)])
      }
      if let gear = gears[second] {
        writer.data(.event, [.u32(start + clock(second)), .u8(43), .u8(3), .u32(UInt32(min(255, max(1, gear))))], local: gearLocal)
      }
      writer.data(.record, [
        .u32(start + UInt32(time[second])),
        .u16(value(streams?.power, second)),
        .u8(value(streams?.heartRate, second)),
        .u8(value(streams?.cadence, second)),
        .u32(value(distance, second, scale: 100)),
        .u16(value(streams?.altitude, second, scale: 5, offset: 500))
      ])
    }
    writer.data(.event, [.u32(end), .u8(0), .u8(4)])

    let laps = activity.laps.isEmpty ? [Lap(startSec: 0, durationSec: max(time.count, timer), avgPower: activity.avgPower,
                                            avgHeartRate: activity.avgHeartRate)] : activity.laps
    writer.define(.lap, [(254, .uint16), (253, .uint32), (2, .uint32), (7, .uint32), (8, .uint32), (9, .uint32), (19, .uint16),
                         (15, .uint8), (0, .enumeration), (1, .enumeration), (25, .enumeration)])
    for (index, lap) in laps.enumerated() {
      let lapEnd = lap.startSec + lap.durationSec
      let metres = distance.map { lapDistance($0, from: lap.startSec, to: lapEnd) } ?? (laps.count == 1 ? totalDistance : nil)
      let lapStart = clock(lap.startSec), lapStop = lapEnd > 0 ? clock(lapEnd - 1) + 1 : lapStart
      writer.data(.lap, [.u16(UInt16(index)), .u32(start + lapStop), .u32(start + lapStart),
                         .u32((lapStop - lapStart) * 1000), .u32(UInt32(lap.durationSec * 1000)),
                         .u32(scaled(metres, by: 100)), .u16(scaled(lap.avgPower)), .u8(scaled(lap.avgHeartRate)),
                         .u8(9), .u8(1), .u8(2)])
    }

    writer.define(.session, [(254, .uint16), (253, .uint32), (2, .uint32), (7, .uint32), (8, .uint32), (9, .uint32),
                             (5, .enumeration), (6, .enumeration), (20, .uint16), (34, .uint16), (35, .uint16), (16, .uint8),
                             (17, .uint8), (18, .uint8), (22, .uint16), (25, .uint16), (26, .uint16), (0, .enumeration),
                             (1, .enumeration)])
    let average = activity.avgPower ?? streams?.power.map { $0.reduce(0, +) / Double(max($0.count, 1)) }
    writer.data(.session, [
      .u16(0), .u32(end), .u32(start), .u32(UInt32(seconds * 1000)), .u32(UInt32(timer * 1000)),
      .u32(scaled(totalDistance, by: 100)), .u8(2), .u8(activity.sport == .virtualRide ? 58 : 0),
      .u16(scaled(average)), .u16(scaled(activity.normalizedPower)), .u16(scaled(activity.tss, by: 10)),
      .u8(scaled(activity.avgHeartRate)), .u8(scaled(activity.maxHeartRate)), .u8(scaled(activity.avgCadence)),
      .u16(scaled(activity.elevationM)), .u16(0), .u16(UInt16(laps.count)), .u8(8), .u8(1)
    ])

    writer.define(.activity, [(253, .uint32), (0, .uint32), (1, .uint16), (2, .enumeration), (3, .enumeration), (4, .enumeration),
                              (5, .uint32)])
    let local = end &+ UInt32(bitPattern: Int32(TimeZone.current.secondsFromGMT(for: activity.startDate)))
    writer.data(.activity, [.u32(end), .u32(UInt32(timer * 1000)), .u16(1), .u8(0), .u8(26), .u8(1), .u32(local)])
    return writer.file()
  }

  /// The local message type gear events are defined under, beside the plain start and stop events.
  static let gearLocal: UInt8 = 6

  static func timestamp(_ date: Date) -> UInt32 { UInt32(max(0, date.timeIntervalSince1970 - epochOffset)) }

  private static func lapDistance(_ distance: [Double], from start: Int, to end: Int) -> Double? {
    guard !distance.isEmpty else { return nil }
    let last = distance[min(max(end - 1, 0), distance.count - 1)]
    let first = start > 0 ? distance[min(start - 1, distance.count - 1)] : 0
    return max(0, last - first)
  }

  private static func value<T: FixedWidthInteger & UnsignedInteger>(_ stream: [Double]?, _ index: Int, scale: Double = 1,
                                                                    offset: Double = 0) -> T {
    guard let stream, index < stream.count else { return T.max }
    return scaled(stream[index] + offset, by: scale)
  }

  /// A value in the field's units, or the field's invalid value when there's none or it doesn't fit.
  private static func scaled<T: FixedWidthInteger & UnsignedInteger>(_ value: Double?, by scale: Double = 1) -> T {
    guard let value, value.isFinite, value >= 0 else { return T.max }
    let raw = (value * scale).rounded()
    return raw < Double(T.max) ? T(raw) : T.max
  }
}

extension FITEncoder {
  /// The power source first, then the other devices the ride was recorded with.
  static func deviceInfos(_ activity: Activity) -> [RideDevice] {
    let source = activity.powerSource.map(RideDevice.init)
    return (source.map { [$0] } ?? []) + (activity.devices ?? []).filter { $0 != source }
  }

  /// FIT's ble_device_type: heart rate 1, bike power 2, bike cadence 5, bike trainer 7.
  static func bleType(_ kind: RideDevice.Kind) -> UInt8 {
    switch kind {
    case .heartRate: 1
    case .powerMeter: 2
    case .cadence: 5
    case .trainer: 7
    }
  }

  enum Message: UInt16 {
    case fileID = 0, session = 18, lap = 19, record = 20, event = 21, deviceInfo = 23, activity = 34
    var local: UInt8 {
      switch self {
      case .fileID: 0
      case .event: 1
      case .record: 2
      case .lap: 3
      case .session: 4
      case .activity: 5
      case .deviceInfo: 7
      }
    }
  }

  enum BaseType: UInt8 {
    /// Strings are written in a fixed 20 bytes, null-padded.
    case enumeration = 0x00, uint8 = 0x02, uint16 = 0x84, uint32 = 0x86, uint32z = 0x8C, string = 0x07
    var size: UInt8 {
      switch self {
      case .string: 20
      case .enumeration, .uint8: 1
      case .uint16: 2
      case .uint32, .uint32z: 4
      }
    }
  }

  enum Value {
    case u8(UInt8), u16(UInt16), u32(UInt32), text(String)
  }

  struct Writer {
    private var body = Data()

    mutating func define(_ message: Message, _ fields: [(number: UInt8, type: BaseType)], local: UInt8? = nil) {
      body.append(0x40 | (local ?? message.local))
      body.append(contentsOf: [0, 0])
      append(message.rawValue)
      body.append(UInt8(fields.count))
      for field in fields { body.append(contentsOf: [field.number, field.type.size, field.type.rawValue]) }
    }

    mutating func data(_ message: Message, _ values: [Value], local: UInt8? = nil) {
      body.append(local ?? message.local)
      for value in values {
        switch value {
        case .u8(let v): body.append(v)
        case .u16(let v): append(v)
        case .u32(let v): append(v)
        case .text(let v):
          // Whole characters only, leaving room for the terminating null.
          var utf8: [UInt8] = []
          for character in v {
            guard utf8.count + character.utf8.count <= 19 else { break }
            utf8 += Array(character.utf8)
          }
          body.append(contentsOf: utf8 + Array(repeating: 0, count: 20 - utf8.count))
        }
      }
    }

    private mutating func append<T: FixedWidthInteger>(_ value: T) {
      withUnsafeBytes(of: value.littleEndian) { body.append(contentsOf: $0) }
    }

    func file() -> Data {
      var header = Data([14, 0x20])
      withUnsafeBytes(of: UInt16(2132).littleEndian) { header.append(contentsOf: $0) }
      withUnsafeBytes(of: UInt32(body.count).littleEndian) { header.append(contentsOf: $0) }
      header.append(contentsOf: Array(".FIT".utf8))
      withUnsafeBytes(of: FITEncoder.crc(header).littleEndian) { header.append(contentsOf: $0) }
      var file = header + body
      withUnsafeBytes(of: FITEncoder.crc(file).littleEndian) { file.append(contentsOf: $0) }
      return file
    }
  }

  private static let crcTable: [UInt16] = [0x0000, 0xCC01, 0xD801, 0x1400, 0xF001, 0x3C00, 0x2800, 0xE401,
                                           0xA001, 0x6C00, 0x7800, 0xB401, 0x5000, 0x9C01, 0x8801, 0x4400]

  /// FIT's CRC-16, over the header's first 12 bytes and over the whole file.
  static func crc(_ bytes: Data) -> UInt16 {
    var crc: UInt16 = 0
    for byte in bytes {
      var tmp = crcTable[Int(crc & 0xF)]
      crc = (crc >> 4) & 0x0FFF
      crc = crc ^ tmp ^ crcTable[Int(byte & 0xF)]
      tmp = crcTable[Int(crc & 0xF)]
      crc = (crc >> 4) & 0x0FFF
      crc = crc ^ tmp ^ crcTable[Int((byte >> 4) & 0xF)]
    }
    return crc
  }
}
