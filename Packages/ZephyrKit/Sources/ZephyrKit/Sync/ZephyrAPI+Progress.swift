import Foundation

/// Everything Progress and the dashboard show, as the backend's engine computed it (`GET /api/progress?range=all`).
public struct ProgressAnswer: Codable, Hashable, Sendable {
  public struct EFTPWeek: Codable, Hashable, Sendable {
    public var date: Date
    public var eftp: Double
  }

  public struct LoadWeek: Codable, Hashable, Sendable {
    /// `YYYY-MM-DD`, the week's Monday.
    public var start: String
    public var tss: Double
    public var plannedTSS: Double
  }

  public var fitness: [FitnessPoint]
  public var forecast: [FitnessPoint]
  public var trend: FitnessTrend?
  public var fatigueDays: Double
  public var fittedFatigueDays: Double?
  public var powerCurve90: [Int: Double]
  public var powerCurveAllTime: [Int: Double]
  public var riderProfile: RiderProfile
  public var ftp: Double
  public var estimate: CriticalPowerEstimate
  /// A year of weekly estimates, oldest first.
  public var ftpHistory: [EFTPWeek]
  public var prediction: FTPPrediction?
  /// Nine weeks done, this one and two ahead.
  public var weeklyLoad: [LoadWeek]
  public var weekStreak: Int
  /// The dashboard's windows by days: 7, 28 and 365.
  public var totalsByDays: [String: ActivityTotals]
  public var zones28: [Int: Double]
  public var heartRateZones28: [Int: Double]
  public var records28: [PowerRecord]
}

/// What changed on the backend after a cursor (`GET /api/changes`), so a device refreshes only its stale caches.
public struct ChangesAnswer: Codable, Hashable, Sendable {
  public struct Change: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable { case profile, plan, checkin, health, activity, workout, progress, delivery }
    public var seq: Int
    public var kind: Kind
    public var id: String
  }

  public var changes: [Change]
  public var cursor: Int
}

extension ZephyrAPI {
  public func progress() async throws -> ProgressAnswer { try await get("api/progress?range=all") }

  public func achievements() async throws -> Progression { try await get("api/achievements") }

  /// Changes after `since`; nil asks only for the latest cursor.
  public func changes(since: Int?) async throws -> ChangesAnswer {
    try await get(since.map { "api/changes?since=\($0)" } ?? "api/changes")
  }

  /// A page this long means there may be more: refresh everything instead.
  public static let changesPage = 500
}
