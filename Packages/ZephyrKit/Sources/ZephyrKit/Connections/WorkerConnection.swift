import Foundation
import Observation

/// A provider whose OAuth, tokens and API calls live in the Worker; the app only opens the authorize URL and asks
/// the Worker for activities and deliveries. Strava, Garmin, Zwift and intervals.icu are all this, with different capabilities.
@MainActor
@Observable
public final class WorkerConnection: ActivitySource, WorkoutDestination, CalendarDestination, RideBackfilling {
  public let providerID: ProviderID
  public let capabilities: Set<ConnectionCapability>
  public private(set) var status: ConnectionStatus = .disconnected
  @ObservationIgnored private let api: ZephyrAPI

  public init(_ provider: ProviderID, api: ZephyrAPI) {
    providerID = provider
    self.api = api
    capabilities = switch provider {
    case .strava: [.activities, .webhooks, .rideUploads]
    case .garmin: [.activities, .workouts, .webhooks]
    case .zwift: [.activities, .workouts, .fileExport]
    case .intervals: [.activities, .workouts, .rideUploads, .calendar]
    }
  }

  public func authorizationURL() async throws -> URL {
    status = .connecting
    do {
      return try await api.authorize(providerID)
    } catch {
      status = providerID == .zwift
        ? .unavailable("Zwift needs partner approval. Workouts still go to Zwift as files.")
        : .needsAttention(error.localizedDescription)
      throw error
    }
  }

  public func completeAuthorization(callback: URL) async throws {
    let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
    guard items.first(where: { $0.name == "status" })?.value == "connected" else {
      let reason = items.first(where: { $0.name == "reason" })?.value ?? "cancelled"
      status = .disconnected
      throw ConnectionError.denied(reason)
    }
    await refreshStatus()
  }

  public func refreshStatus() async {
    do {
      let state = try await api.providers().first { $0.id == providerID.rawValue }
      if let state, state.connected {
        status = .connected(athlete: state.athleteName, since: state.connectedAt.map { Date(timeIntervalSince1970: $0 / 1000) })
      } else {
        status = .disconnected
      }
    } catch APIError.signedOut {
      status = .unavailable("Sign in to connect \(providerID.name).")
    } catch {
      status = .needsAttention(error.localizedDescription)
    }
  }

  public func disconnect() async throws {
    try await api.disconnect(providerID)
    status = .disconnected
  }

  public func fetchActivities(since: Date) async throws -> [Activity] {
    guard status.isConnected else { throw ConnectionError.notConnected }
    return try await api.activities(providerID, after: since)
  }

  public func send(_ workouts: [PlannedWorkout]) async throws -> [WorkoutDeliveryResult] {
    guard capabilities.contains(.workouts) else {
      return workouts.map { WorkoutDeliveryResult(id: $0.id, status: .unsupported) }
    }
    guard status.isConnected else { throw ConnectionError.notConnected }
    return try await api.sendWorkouts(providerID, workouts)
  }

  public func syncCalendar(_ workouts: [PlannedWorkout], from: Date, to: Date) async throws -> CalendarSyncResult {
    guard capabilities.contains(.calendar) else { throw ConnectionError.unavailable("\(providerID.name) has no calendar.") }
    guard status.isConnected else { throw ConnectionError.notConnected }
    return try await api.syncCalendar(providerID, from: from, to: to, workouts: workouts)
  }

  public func uploadPastRides(days: Int) async throws -> RideBackfillResult {
    guard capabilities.contains(.rideUploads) else { throw ConnectionError.unavailable("\(providerID.name) doesn't take rides.") }
    guard status.isConnected else { throw ConnectionError.notConnected }
    return try await api.backfillRides(providerID, days: days)
  }
}

/// A provider that works without a network, for previews, tests and `-ZephyrMock YES`.
@MainActor
@Observable
public final class MockConnection: ActivitySource, WorkoutDestination, CalendarDestination, RideBackfilling {
  public let providerID: ProviderID
  public let capabilities: Set<ConnectionCapability>
  public private(set) var status: ConnectionStatus
  public private(set) var sent: [PlannedWorkout] = []
  /// What the mock calendar holds, by session id, after the last sync.
  public private(set) var calendar: [String: PlannedWorkout] = [:]
  @ObservationIgnored public var activities: [Activity]
  /// The windows past rides were asked for, in days.
  public private(set) var backfills: [Int] = []
  /// How many past rides the mock server holds.
  @ObservationIgnored public var pastRides = 12

  public init(_ provider: ProviderID, connected: Bool = true, activities: [Activity] = []) {
    providerID = provider
    capabilities = switch provider {
    case .strava: [.activities, .webhooks, .rideUploads]
    case .intervals: [.activities, .workouts, .rideUploads, .calendar]
    default: [.activities, .workouts, .webhooks]
    }
    status = connected ? .connected(athlete: "Sam Rider", since: .now.addingTimeInterval(-86_400 * 60)) : .disconnected
    self.activities = activities
  }

  public func authorizationURL() async throws -> URL {
    status = .connecting
    return URL(string: "zephyr://connections/\(providerID.rawValue)?status=connected")!
  }

  public func completeAuthorization(callback: URL) async throws {
    status = .connected(athlete: "Sam Rider", since: .now)
  }

  public func refreshStatus() async {}

  public func disconnect() async throws { status = .disconnected }

  public func fetchActivities(since: Date) async throws -> [Activity] {
    activities.filter { $0.startDate >= since }
  }

  public func send(_ workouts: [PlannedWorkout]) async throws -> [WorkoutDeliveryResult] {
    sent += workouts
    return workouts.map { WorkoutDeliveryResult(id: $0.id, externalId: "mock-\($0.id.prefix(6))", status: .sent) }
  }

  public func uploadPastRides(days: Int) async throws -> RideBackfillResult {
    guard capabilities.contains(.rideUploads) else { throw ConnectionError.unavailable("\(providerID.name) doesn't take rides.") }
    backfills.append(days)
    return RideBackfillResult(rides: pastRides, sent: pastRides)
  }

  public func syncCalendar(_ workouts: [PlannedWorkout], from: Date, to: Date) async throws -> CalendarSyncResult {
    guard capabilities.contains(.calendar) else { throw ConnectionError.unavailable("\(providerID.name) has no calendar.") }
    let window = ISO8601.day(from)...ISO8601.day(to)
    let stale = calendar.values.filter { window.contains($0.date) && !workouts.map(\.id).contains($0.id) }
    for workout in stale { calendar[workout.id] = nil }
    for workout in workouts { calendar[workout.id] = workout }
    return CalendarSyncResult(results: workouts.map { WorkoutDeliveryResult(id: $0.id, externalId: "mock-\($0.id.prefix(6))", status: .sent) },
                              removed: stale.count)
  }
}
