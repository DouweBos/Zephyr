// Mocks/PreviewConnection.swift
// Zephyr
//
// A provider with a fixed status, for previews of the cards that show one; it asks nothing of anyone.

import Foundation
import Observation
import ZephyrKit

@MainActor
@Observable
final class PreviewConnection: ActivitySource, WorkoutDestination, CalendarDestination {
    let providerID: ProviderID
    let capabilities: Set<ConnectionCapability>
    private(set) var status: ConnectionStatus

    init(_ provider: ProviderID, connected: Bool = true) {
        providerID = provider
        capabilities = provider == .intervals ? [.activities, .workouts, .rideUploads, .calendar] : [.activities, .workouts]
        status = connected ? .connected(athlete: "Sam Rider", since: .now.addingTimeInterval(-86_400 * 60)) : .disconnected
    }

    func authorizationURL() async throws -> URL { throw ConnectionError.unavailable("A preview.") }
    func completeAuthorization(callback: URL) async throws {}
    func refreshStatus() async {}
    func disconnect() async throws { status = .disconnected }
    func fetchActivities(since: Date) async throws -> [Activity] { [] }
}
