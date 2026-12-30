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

/// Compares recent health readings with the rider's rolling baseline: HRV and resting HR as a 7-day mean, sleep as
/// last night, each against the four weeks before the recent week.
public enum HealthBaseline {
  /// What one marker can say today.
  public enum Reading: Hashable, Sendable {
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
  }

  public static let recentDays = 7
  public static let minimumRecentDays = 3
  public static let baselineDays = 28
  public static let minimumBaselineDays = 14
  /// Half-width of the normal range, in standard deviations of the baseline's daily values.
  static let hrvBand = 0.5
  static let restingBand = 1.0
  static let sleepBand = 1.0
  /// The narrowest a normal range gets, so a very steady baseline doesn't flag every wobble.
  static let hrvFloor = 0.03
  static let restingFloor = 2.0
  static let sleepFloor = 0.25
  /// Six hours or less costs performance whatever the rider's normal.
  static let shortSleepHours = 6.0
  /// Under seven hours is short sleep for athletes; it counts, less than six hours or less.
  public static let enoughSleepHours = 7.0

  /// `excluding` names days (`YYYY-MM-DD`) the rider marked sick, injured or away: they're left out of the baseline,
  /// which would otherwise learn an ill rider's numbers as normal. `hrvSource` is the rider's pick; nil, or a source
  /// with no readings, takes the one with the latest reading.
  public static func assess(_ readings: HealthReadings, on date: Date, excluding: Set<String> = [], hrvSource: String? = nil,
                            calendar: Calendar = .training) -> [HealthMarker.Kind: Reading] {
    let today = calendar.startOfDay(for: date)
    let days = { (date: Date) in calendar.days(from: date, to: today) }
    // Excluded days get an index past both windows, so they count in neither the baseline nor the recent week's mean
    // when they're older than it.
    let index = { (date: Date) in
      let offset = days(date)
      return offset >= recentDays && excluding.contains(ISO8601.day(date, calendar: calendar)) ? Int.max : offset
    }
    let source = preferredHRVSource(readings, picked: hrvSource)
    let samples = readings.hrv.filter { $0.value > 0 && $0.source == source }
    let hrv = daily(samples, index: index, hourOfDay: { calendar.component(.hour, from: $0) })
    let resting = daily(readings.restingHeartRate.filter { $0.value > 0 }, index: index)
    var result: [HealthMarker.Kind: Reading] = [:]
    // HRV is log-normal, so it's averaged and ranged as ln(SDNN).
    result[.hrv] = compare(hrv.mapValues(log), band: hrvBand, floor: hrvFloor, kind: .hrv, map: exp)
    if case var .ready(marker) = result[.hrv] {
      marker.source = source
      result[.hrv] = .ready(marker)
    }
    result[.restingHeartRate] = compare(resting, band: restingBand, floor: restingFloor, kind: .restingHeartRate) { $0 }
    result[.sleep] = sleep(readings.sleep, index: index)
    return result
  }

  /// The markers ready to count today.
  public static func markers(_ readings: HealthReadings, on date: Date, excluding: Set<String> = [], hrvSource: String? = nil,
                             calendar: Calendar = .training) -> [HealthMarker] {
    let assessed = assess(readings, on: date, excluding: excluding, hrvSource: hrvSource, calendar: calendar)
    return HealthMarker.Kind.allCases.compactMap { assessed[$0]?.marker }
  }

  /// The named sources that wrote HRV, latest first: what the rider can pick from.
  public static func hrvSources(_ readings: HealthReadings) -> [String] {
    let latest = Dictionary(grouping: readings.hrv.filter { $0.source != nil }) { $0.source! }
      .mapValues { $0.map(\.date).max() ?? .distantPast }
    return latest.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map(\.key)
  }

  /// One source's HRV only: devices disagree by up to a third, so mixing them moves the baseline, not the rider.
  static func preferredHRVSource(_ readings: HealthReadings, picked: String?) -> String? {
    let samples = readings.hrv.filter { $0.value > 0 }
    if let picked, samples.contains(where: { $0.source == picked }) { return picked }
    return samples.max { $0.date < $1.date }?.source
  }

  /// One value per day, keyed by days before today. HRV keeps the night and morning when there are any: daytime
  /// readings follow exercise, caffeine and posture, and overnight HRV tracks training load.
  private static func daily(_ samples: [HealthSample], index: (Date) -> Int,
                            hourOfDay: ((Date) -> Int)? = nil) -> [Int: Double] {
    Dictionary(grouping: samples) { index($0.date) }.mapValues { day in
      let rested = hourOfDay.map { hour in day.filter { hour($0.date) < 10 } } ?? []
      let pick = rested.isEmpty ? day : rested
      return pick.map(\.value).reduce(0, +) / Double(pick.count)
    }
  }

  private static func compare(_ days: [Int: Double], band: Double, floor: Double, kind: HealthMarker.Kind,
                              map: (Double) -> Double) -> Reading {
    // In day order: a dictionary's own order changes per launch, and with it the sums' last bits.
    let recent = days.filter { (0..<recentDays).contains($0.key) }.sorted { $0.key < $1.key }.map(\.value)
    let base = days.filter { (recentDays..<recentDays + baselineDays).contains($0.key) }.sorted { $0.key < $1.key }.map(\.value)
    guard !days.isEmpty else { return .noData }
    guard base.count >= minimumBaselineDays else { return .learning(days: base.count + recent.count) }
    guard recent.count >= minimumRecentDays else { return .notRecent }
    let value = mean(recent)
    let (center, spread) = (mean(base), max(sd(base) * band, floor))
    let status: HealthMarker.Status = value < center - spread ? .low : value > center + spread ? .high : .normal
    return .ready(HealthMarker(kind: kind, value: map(value), normalLow: map(center - spread),
                               normalHigh: map(center + spread), status: status))
  }

  private static func sleep(_ nights: [SleepNight], index: (Date) -> Int) -> Reading {
    let byDay = Dictionary(grouping: nights.filter { $0.asleep > 0 }) { index($0.date) }
    guard !byDay.isEmpty else { return .noData }
    let hours = byDay.mapValues { $0.map(\.asleep).reduce(0, +) / 3600 }
    let base = hours.filter { (recentDays..<recentDays + baselineDays).contains($0.key) }.sorted { $0.key < $1.key }.map(\.value)
    guard base.count >= minimumBaselineDays else { return .learning(days: hours.count) }
    guard let lastNight = hours[0], let night = byDay[0] else { return .notRecent }
    let (center, spread) = (mean(base), max(sd(base) * sleepBand, sleepFloor))
    let short = lastNight < center - spread || lastNight <= shortSleepHours
    let status: HealthMarker.Status = short ? .low : lastNight > center + spread ? .high : .normal
    let run = (0...).prefix { (hours[$0] ?? .infinity) < enoughSleepHours }.count
    let stage = { (path: KeyPath<SleepNight, TimeInterval?>) -> Double? in
      let parts = night.compactMap { $0[keyPath: path] }
      return parts.isEmpty ? nil : parts.reduce(0, +) / 3600
    }
    return .ready(HealthMarker(kind: .sleep, value: lastNight, normalLow: center - spread, normalHigh: center + spread,
                               status: status, deep: stage(\.deep), rem: stage(\.rem),
                               shortNights: run > 0 ? run : nil))
  }

  private static func mean(_ values: [Double]) -> Double { values.reduce(0, +) / Double(max(values.count, 1)) }

  private static func sd(_ values: [Double]) -> Double {
    guard values.count > 1 else { return 0 }
    let m = mean(values)
    return (values.map { ($0 - m) * ($0 - m) }.reduce(0, +) / Double(values.count - 1)).squareRoot()
  }
}
