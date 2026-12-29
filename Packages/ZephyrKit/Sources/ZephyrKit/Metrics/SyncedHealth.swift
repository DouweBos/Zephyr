import Foundation

/// What the Mac knows of the iPhone's Health markers: the daily summaries the profile synced, for the last week.
public struct SyncedHealth: Equatable, Sendable {
  /// One marker's week, oldest day first; nil where the iPhone sent nothing that day.
  public struct Week: Equatable, Sendable, Identifiable {
    public var kind: HealthMarker.Kind
    public var days: [(day: Date, marker: HealthMarker?)]
    public var id: HealthMarker.Kind { kind }

    /// The newest marker this week.
    public var latest: (day: Date, marker: HealthMarker)? {
      days.last { $0.marker != nil }.map { ($0.day, $0.marker!) }
    }
    public var strainDays: Int { days.filter { $0.marker?.isStrain == true }.count }
    public var syncedDays: Int { days.filter { $0.marker != nil }.count }

    public static func == (lhs: Week, rhs: Week) -> Bool {
      lhs.kind == rhs.kind && lhs.days.map(\.day) == rhs.days.map(\.day) && lhs.days.map(\.marker) == rhs.days.map(\.marker)
    }
  }

  public static let days = 7

  /// The last day anything arrived from the iPhone; nil when nothing ever did.
  public var lastSynced: Date?
  public var weeks: [Week]

  public init(profile: AthleteProfile, today: Date, calendar: Calendar = .training) {
    let start = calendar.startOfDay(for: today)
    let days = (0..<Self.days).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: start) }
    weeks = HealthMarker.Kind.allCases.map { kind in
      Week(kind: kind, days: days.map { day in (day, profile.healthMarkers(on: day, calendar: calendar).first { $0.kind == kind }) })
    }
    lastSynced = profile.health?.filter { !$0.value.isEmpty }.keys.max()
      .flatMap { key in
        let parts = key.split(separator: "-").compactMap { Int($0) }
        return parts.count == 3 ? calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) : nil
      }
  }

  public var isEmpty: Bool { lastSynced == nil }
  /// Whether today's summary has arrived, which readiness scores.
  public func isCurrent(today: Date, calendar: Calendar = .training) -> Bool {
    lastSynced.map { calendar.isDate($0, inSameDayAs: today) } ?? false
  }
}
