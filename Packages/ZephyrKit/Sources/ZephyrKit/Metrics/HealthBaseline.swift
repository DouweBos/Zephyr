import Foundation

/// One health marker compared with the rider's own normal range. What syncs: a daily summary, never the raw readings.
public struct HealthMarker: Codable, Hashable, Sendable, Identifiable {
  public enum Kind: String, Codable, CaseIterable, Sendable, Identifiable {
    case hrv, restingHeartRate, sleep

    public var id: String { rawValue }

    public var title: String {
      switch self {
      case .hrv: "HRV"
      case .restingHeartRate: "Resting HR"
      case .sleep: "Sleep"
      }
    }

    public func format(_ value: Double) -> String {
      switch self {
      case .hrv: "\(Int(value.rounded())) ms"
      case .restingHeartRate: "\(Int(value.rounded())) bpm"
      case .sleep: Self.hours(value)
      }
    }

    /// "52–61 ms"; sleep spells out both ends.
    public func range(_ low: Double, _ high: Double) -> String {
      switch self {
      case .hrv, .restingHeartRate: "\(Int(low.rounded()))–\(format(high))"
      case .sleep: "\(Self.hours(low))–\(Self.hours(high))"
      }
    }

    static func hours(_ value: Double) -> String {
      let minutes = Int((value * 60).rounded())
      return "\(minutes / 60)h \(String(format: "%02d", minutes % 60))m"
    }
  }

  public enum Status: String, Codable, Sendable {
    case low, normal, high
  }

  public var id: Kind { kind }
  public let kind: Kind
  /// HRV and resting HR: the recent days' mean. Sleep: last night, in hours.
  public let value: Double
  public let normalLow: Double
  public let normalHigh: Double
  public let status: Status
  /// Last night's deep and REM sleep in hours, when the source records stages. Shown, never scored.
  public var deep: Double?
  public var rem: Double?
  /// HRV: the source the baseline was built from, when Health named one.
  public var source: String?
  /// Sleep: nights in a row under seven hours, ending last night; nil when last night wasn't short.
  public var shortNights: Int?

  public init(kind: Kind, value: Double, normalLow: Double, normalHigh: Double, status: Status,
              deep: Double? = nil, rem: Double? = nil, source: String? = nil, shortNights: Int? = nil) {
    self.kind = kind
    self.value = value
    self.normalLow = normalLow
    self.normalHigh = normalHigh
    self.status = status
    self.deep = deep
    self.rem = rem
    self.source = source
    self.shortNights = shortNights
  }

  /// The side of normal that signals strain: low HRV, raised resting HR, short sleep (under seven hours counts too).
  /// Above-normal HRV is ambiguous and counts only beside other signs, which `Readiness` weighs.
  public var isStrain: Bool {
    switch (kind, status) {
    case (.hrv, .low), (.restingHeartRate, .high), (.sleep, .low): true
    case (.sleep, _): value < HealthBaseline.enoughSleepHours
    default: false
    }
  }

  /// "below normal".
  public var statusText: String {
    switch status {
    case .low: "below normal"
    case .normal: "normal"
    case .high: "above normal"
    }
  }

  /// "48 ms, normal 52–61"; sleep adds "3 short nights" when they run together.
  public var detail: String {
    let nights = (shortNights ?? 0) > 1 ? ", \(shortNights!) short nights" : ""
    return "\(kind.format(value)), normal \(kind.range(normalLow, normalHigh))\(nights)"
  }
}

/// What the backend says of each marker against the rider's rolling baseline (`GET /api/today`'s `health`): HRV and
/// resting HR as a 7-day mean, sleep as last night, each against the four weeks before the recent week.
public enum HealthBaseline {
  /// What one marker can say today.
  public enum Reading: Codable, Hashable, Sendable {
    /// Nothing from Health for this marker.
    case noData
    /// Some history, not yet enough for a normal range: days so far.
    case learning(days: Int)
    /// A baseline, but nothing recent to compare with it.
    case notRecent
    case ready(HealthMarker)

    public var marker: HealthMarker? {
      if case let .ready(marker) = self { marker } else { nil }
    }

    private enum CodingKeys: String, CodingKey { case state, days, marker }

    public init(from decoder: any Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      switch try c.decode(String.self, forKey: .state) {
      case "learning": self = .learning(days: try c.decode(Int.self, forKey: .days))
      case "notRecent": self = .notRecent
      case "ready": self = .ready(try c.decode(HealthMarker.self, forKey: .marker))
      default: self = .noData
      }
    }

    public func encode(to encoder: any Encoder) throws {
      var c = encoder.container(keyedBy: CodingKeys.self)
      switch self {
      case .noData: try c.encode("noData", forKey: .state)
      case let .learning(days):
        try c.encode("learning", forKey: .state)
        try c.encode(days, forKey: .days)
      case .notRecent: try c.encode("notRecent", forKey: .state)
      case let .ready(marker):
        try c.encode("ready", forKey: .state)
        try c.encode(marker, forKey: .marker)
      }
    }
  }

  /// The days the backend's baseline reads: the recent week and the four weeks before it.
  public static let recentDays = 7
  public static let baselineDays = 28
  public static let minimumBaselineDays = 14
  /// Under seven hours is short sleep for athletes.
  public static let enoughSleepHours = 7.0

  /// The named sources that wrote HRV, latest first: what the rider can pick from before the days go up.
  public static func hrvSources(_ readings: HealthReadings) -> [String] {
    let latest = Dictionary(grouping: readings.hrv.filter { $0.source != nil }) { $0.source! }
      .mapValues { $0.map(\.date).max() ?? .distantPast }
    return latest.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map(\.key)
  }
}
