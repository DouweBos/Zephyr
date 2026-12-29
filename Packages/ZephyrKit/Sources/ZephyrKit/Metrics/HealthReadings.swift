import Foundation

/// One dated reading from Health: HRV in milliseconds (SDNN, what Health stores) or resting heart rate in bpm.
public struct HealthSample: Hashable, Sendable {
  public let date: Date
  public let value: Double
  /// The app or device that wrote it ("Apple Watch", "Oura"); watches and rings disagree on HRV, so it's kept apart.
  public let source: String?

  public init(date: Date, value: Double, source: String? = nil) {
    self.date = date
    self.value = value
    self.source = source
  }
}

/// A night's sleep, dated by the morning it ended.
public struct SleepNight: Hashable, Sendable {
  public let date: Date
  public let asleep: TimeInterval
  /// Deep and REM sleep, when the source records stages.
  public let deep: TimeInterval?
  public let rem: TimeInterval?

  public init(date: Date, asleep: TimeInterval, deep: TimeInterval? = nil, rem: TimeInterval? = nil) {
    self.date = date
    self.asleep = asleep
    self.deep = deep
    self.rem = rem
  }
}

/// Everything read from Health over a span of days. Any list may be empty.
public struct HealthReadings: Hashable, Sendable {
  public var hrv: [HealthSample]
  public var restingHeartRate: [HealthSample]
  public var sleep: [SleepNight]

  public init(hrv: [HealthSample] = [], restingHeartRate: [HealthSample] = [], sleep: [SleepNight] = []) {
    self.hrv = hrv
    self.restingHeartRate = restingHeartRate
    self.sleep = sleep
  }

  public static let empty = HealthReadings()
}

/// Where health readings come from: HealthKit on iPhone, fixtures in the mock. Plain values only; ZephyrKit does the maths.
public protocol HealthReadingsSource: AnyObject {
  /// Whether this device can read health data at all.
  var isAvailable: Bool { get }
  /// Asks the rider for read access. Health never says whether reading was refused: a refusal just reads as no data.
  func requestAccess() async throws
  func readings(from start: Date, to end: Date) async throws -> HealthReadings
}
