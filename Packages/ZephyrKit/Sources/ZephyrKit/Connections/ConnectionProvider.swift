import Foundation

public enum ProviderID: String, Codable, CaseIterable, Sendable, Identifiable {
  case strava, garmin, zwift, intervals

  public var id: String { rawValue }

  public var name: String {
    switch self {
    case .strava: "Strava"
    case .garmin: "Garmin Connect"
    case .zwift: "Zwift"
    case .intervals: "intervals.icu"
    }
  }

  public var symbol: String {
    switch self {
    case .strava: "figure.outdoor.cycle"
    case .garmin: "applewatch.radiowaves.left.and.right"
    case .zwift: "bicycle"
    case .intervals: "chart.xyaxis.line"
    }
  }

  public var blurb: String {
    switch self {
    case .strava: "Imports your rides as they upload."
    case .garmin: "Imports rides and sends planned workouts to your Garmin device."
    case .zwift: "Imports Zwift rides and keeps the next 7 days of indoor sessions in Zwift."
    case .intervals: "Uploads every ride you finish in Zephyr, imports rides from your other devices and can keep your plan on its calendar."
    }
  }
}

public enum ConnectionCapability: String, Codable, Sendable, CaseIterable {
  case activities, workouts, webhooks, fileExport, rideUploads, calendar

  public var title: String {
    switch self {
    case .activities: "Imports activities"
    case .workouts: "Sends workouts"
    case .webhooks: "Live updates"
    case .fileExport: "Workout files"
    case .rideUploads: "Uploads rides"
    case .calendar: "Plan on its calendar"
    }
  }
}

public enum ConnectionStatus: Hashable, Sendable {
  case disconnected
  case connecting
  case connected(athlete: String?, since: Date?)
  case needsAttention(String)
  /// Can't be used here, with the reason (e.g. partner approval pending).
  case unavailable(String)

  public var isConnected: Bool {
    if case .connected = self { return true }
    return false
  }
}

/// A service Zephyr talks to: sign in, status, what it can do. More providers plug in behind this.
@MainActor
public protocol ConnectionProvider: AnyObject {
  var providerID: ProviderID { get }
  var capabilities: Set<ConnectionCapability> { get }
  var status: ConnectionStatus { get }
  /// Where to send the rider to approve access; the callback comes back through `zephyr://connections/<id>`.
  func authorizationURL() async throws -> URL
  /// Handles the `zephyr://connections/<id>?status=…` redirect.
  func completeAuthorization(callback: URL) async throws
  func refreshStatus() async
  func disconnect() async throws
}

/// Completed activities, fetched on demand or pushed by the provider through the Worker.
@MainActor
public protocol ActivitySource: ConnectionProvider {
  func fetchActivities(since: Date) async throws -> [Activity]
}

public struct WorkoutDeliveryResult: Codable, Hashable, Sendable {
  public enum Status: String, Codable, Sendable { case sent, unsupported, failed }
  public var id: String
  public var externalId: String?
  public var status: Status
  public var message: String?

  public init(id: String, externalId: String? = nil, status: Status, message: String? = nil) {
    self.id = id
    self.externalId = externalId
    self.status = status
    self.message = message
  }
}

/// Somewhere planned sessions can be sent: a device, an app, or a folder of files.
@MainActor
public protocol WorkoutDestination: ConnectionProvider {
  func send(_ workouts: [PlannedWorkout]) async throws -> [WorkoutDeliveryResult]
}

/// A calendar Zephyr keeps in step with the plan: its own entries in a window are made to match exactly what's planned.
@MainActor
public protocol CalendarDestination: ConnectionProvider {
  /// `workouts` are every planned ride from `from` to `to` (inclusive days); Zephyr's entries no longer planned go.
  func syncCalendar(_ workouts: [PlannedWorkout], from: Date, to: Date) async throws -> CalendarSyncResult
}

/// A service that takes finished rides: past ones can be sent once, as offered on connecting.
@MainActor
public protocol RideBackfilling: ConnectionProvider {
  /// Sends the Zephyr rides of the last `days` the server holds as FIT.
  func uploadPastRides(days: Int) async throws -> RideBackfillResult
}

public struct RideBackfillResult: Codable, Hashable, Sendable {
  /// Rides in the window with a FIT.
  public var rides: Int
  public var sent: Int
  /// Already there from an earlier upload.
  public var already: Int
  public var rejected: Int
  public var failed: Int

  public init(rides: Int, sent: Int, already: Int = 0, rejected: Int = 0, failed: Int = 0) {
    self.rides = rides
    self.sent = sent
    self.already = already
    self.rejected = rejected
    self.failed = failed
  }
}

public struct CalendarSyncResult: Codable, Hashable, Sendable {
  public var results: [WorkoutDeliveryResult]
  public var removed: Int

  public init(results: [WorkoutDeliveryResult], removed: Int) {
    self.results = results
    self.removed = removed
  }
}

public enum ConnectionError: LocalizedError, Equatable {
  case denied(String)
  case notConnected
  case unavailable(String)

  public var errorDescription: String? {
    switch self {
    case .denied(let reason): "The connection wasn't approved (\(reason))."
    case .notConnected: "Connect this service first."
    case .unavailable(let reason): reason
    }
  }
}
