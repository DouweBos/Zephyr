import Foundation
import Observation

/// A provider whose OAuth, tokens and API calls live in the Worker; the app only opens the authorize URL and asks
/// the Worker for activities. The backend builds and sends workouts and keeps calendars itself. Strava, Garmin, Zwift and intervals.icu are all this, with different capabilities.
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

  public func uploadPastRides(days: Int) async throws -> RideBackfillResult {
    guard capabilities.contains(.rideUploads) else { throw ConnectionError.unavailable("\(providerID.name) doesn't take rides.") }
    guard status.isConnected else { throw ConnectionError.notConnected }
    return try await api.backfillRides(providerID, days: days)
  }
}
