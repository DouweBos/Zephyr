import Foundation

public enum ProviderID: String, Codable, CaseIterable, Sendable, Identifiable {
  case strava, garmin, zwift

  public var id: String { rawValue }

  public var name: String {
    switch self {
    case .strava: "Strava"
    case .garmin: "Garmin Connect"
    case .zwift: "Zwift"
    }
  }

  public var symbol: String {
    switch self {
    case .strava: "figure.outdoor.cycle"
    case .garmin: "applewatch.radiowaves.left.and.right"
    case .zwift: "bicycle"
    }
  }

  public var blurb: String {
    switch self {
    case .strava: "Imports your rides as they upload."
    case .garmin: "Imports rides and sends planned workouts to your Garmin device."
    case .zwift: "Imports Zwift rides and keeps the next 7 days of indoor sessions in Zwift."
    }
  }
}

public enum ConnectionCapability: String, Codable, Sendable, CaseIterable {
  case activities, workouts, webhooks, fileExport

  public var title: String {
    switch self {
    case .activities: "Imports activities"
    case .workouts: "Sends workouts"
    case .webhooks: "Live updates"
    case .fileExport: "Workout files"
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
