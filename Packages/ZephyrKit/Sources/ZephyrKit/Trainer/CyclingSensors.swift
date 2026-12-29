import Foundation

/// A crank revolution count and the time of the last revolution, as Cycling Power and Cycling Speed and Cadence send them.
/// Both wrap at 65536; the time counts 1/1024 s.
nonisolated public struct CrankEvent: Hashable, Sendable {
  public var revolutions: UInt16
  public var eventTime: UInt16

  public init(revolutions: UInt16, eventTime: UInt16) {
    self.revolutions = revolutions
    self.eventTime = eventTime
  }
}

/// Cycling Power (0x1818): a power meter's measurement.
nonisolated public enum CyclingPower {
  public static let service = "1818"
  public static let measurement = "2A63"
  /// Cycling Power Control Point: op codes written, answered by indication with op code 0x20 (GATT Specification
  /// Supplement 3.73).
  public static let controlPoint = "2A66"
  /// Start Offset Compensation (0x0C): the meter zeroes itself with the cranks unloaded.
  public static let startOffsetCompensation = Data([0x0C])
  /// A meter that hasn't answered by then isn't going to.
  public static let calibrationTimeoutS = 15.0

  /// A zero-offset calibration: under way, done with the meter's raw offset when it gives one, or why it failed.
  public enum Calibration: Hashable, Sendable {
    case running
    case done(offset: Int?)
    case failed(CalibrationFailure)
  }

  public enum CalibrationFailure: Hashable, Sendable {
    /// No control point, or op code not supported: the meter calibrates only in its own app.
    case notSupported
    /// Invalid operand or operation failed: usually the cranks moved or were loaded.
    case refused
    case timedOut
  }

  /// The answer to Start Offset Compensation: 0x20, the request's op code, the result (1 success, 2 not supported,
  /// 3 invalid operand, 4 failed), then on success the raw force (N) or torque (1/32 Nm) as a sint16.
  public static func parseCalibration(_ data: Data) -> Calibration? {
    let bytes = [UInt8](data)
    guard bytes.count >= 3, bytes[0] == 0x20, bytes[1] == 0x0C else { return nil }
    switch bytes[2] {
    case 0x01:
      let offset = bytes.count >= 5 ? Int(Int16(bitPattern: UInt16(bytes[3]) | UInt16(bytes[4]) << 8)) : nil
      return .done(offset: offset)
    case 0x02: return .failed(.notSupported)
    default: return .failed(.refused)
    }
  }

  public struct Measurement: Hashable, Sendable {
    public var power: Double
    public var crank: CrankEvent?

    public init(power: Double, crank: CrankEvent? = nil) {
      self.power = power
      self.crank = crank
    }
  }

  /// Cycling Power Measurement (0x2A63): flags, instantaneous power, then optional fields in spec order; crank data
  /// (flag bit 5) follows pedal balance (bit 0), accumulated torque (bit 2) and wheel data (bit 4).
  public static func parse(_ data: Data) -> Measurement? {
    let bytes = [UInt8](data)
    guard bytes.count >= 4 else { return nil }
    let flags = UInt16(bytes[0]) | UInt16(bytes[1]) << 8
    let power = Double(Int16(bitPattern: UInt16(bytes[2]) | UInt16(bytes[3]) << 8))
    var offset = 4
    if flags & 0x0001 != 0 { offset += 1 }
    if flags & 0x0004 != 0 { offset += 2 }
    if flags & 0x0010 != 0 { offset += 6 }
    var crank: CrankEvent?
    if flags & 0x0020 != 0, offset + 4 <= bytes.count {
      crank = CrankEvent(revolutions: UInt16(bytes[offset]) | UInt16(bytes[offset + 1]) << 8,
                         eventTime: UInt16(bytes[offset + 2]) | UInt16(bytes[offset + 3]) << 8)
    }
    return Measurement(power: power, crank: crank)
  }
}

/// Cycling Speed and Cadence (0x1816): a cadence (or speed) sensor's measurement.
nonisolated public enum CyclingSpeedCadence {
  public static let service = "1816"
  public static let measurement = "2A5B"

  public struct Measurement: Hashable, Sendable {
    /// Absent on a speed-only sensor.
    public var crank: CrankEvent?

    public init(crank: CrankEvent?) {
      self.crank = crank
    }
  }

  /// CSC Measurement (0x2A5B): flags, wheel data (bit 0: 32-bit revolutions, 16-bit time), crank data (bit 1).
  public static func parse(_ data: Data) -> Measurement? {
    let bytes = [UInt8](data)
    guard let flags = bytes.first else { return nil }
    let offset = flags & 0x01 != 0 ? 7 : 1
    guard flags & 0x02 != 0 else { return Measurement(crank: nil) }
    guard offset + 4 <= bytes.count else { return nil }
    return Measurement(crank: CrankEvent(revolutions: UInt16(bytes[offset]) | UInt16(bytes[offset + 1]) << 8,
                                         eventTime: UInt16(bytes[offset + 2]) | UInt16(bytes[offset + 3]) << 8))
  }
}

/// Cadence from crank events: revolutions over the time between the last two events, across the counters' wrap. A
/// sensor repeating the same event means no new revolution; past `coastAfterS` of that, the cranks have stopped.
nonisolated public struct CrankCadence: Hashable, Sendable {
  /// No new revolution for this long reads as 0 rpm: below 20 rpm nobody is riding.
  public static let coastAfterS = 3.0
  /// Faster than this is a glitch (a counter reset), not pedalling.
  public static let maxRPM = 220.0

  private var last: CrankEvent?
  private var lastNewAt: TimeInterval?
  public private(set) var rpm: Double?

  public init() {}

  /// One measurement, received at `time` (seconds on any steady clock).
  public mutating func add(_ event: CrankEvent, at time: TimeInterval) {
    defer { last = event }
    guard let last else {
      lastNewAt = time
      return
    }
    let revolutions = event.revolutions &- last.revolutions
    let ticks = event.eventTime &- last.eventTime
    guard revolutions > 0, ticks > 0 else { return }
    let value = Double(revolutions) / (Double(ticks) / 1024) * 60
    lastNewAt = time
    guard value <= Self.maxRPM else { return }
    rpm = value
  }

  /// The cadence at `time`: the last one measured, or 0 once the cranks have stood still for `coastAfterS`.
  public func value(at time: TimeInterval) -> Double? {
    guard let lastNewAt else { return nil }
    return time - lastNewAt > Self.coastAfterS ? 0 : rpm
  }
}
