import Foundation
import ZephyrKit
@testable import Zephyr

/// The mock app with its backend in reach, to read what the backend sent each mock provider.
@MainActor
struct BackendApp {
    let app: AppSession
    let transport: MockBackendTransport

    init(onboarded: Bool = true) {
        final class Box: @unchecked Sendable { var transport: MockBackendTransport? }
        let box = Box()
        let app = AppSession.mock(onboarded: onboarded, signedIn: true, transport: { inner in
            box.transport = inner as? MockBackendTransport
            return inner
        })
        self.app = app
        transport = box.transport!
    }

    var connections: ConnectionsStore { app.connections }

    /// A Connections store over the same backend writing to `folder`, as the Mac writes to Zwift's.
    func connections(folder: URL, defaults: UserDefaults? = nil) -> ConnectionsStore {
        ConnectionsStore(providers: app.connections.providers, training: app.training, zwiftDirectory: { folder }, defaults: defaults)
    }

    func providerLog() throws -> [MockProviderEvent] { try transport.backend.providerLog(backend: transport.id) }

    func sent(to provider: ProviderID, _ kind: String = "workouts") throws -> [MockProviderEvent] {
        try providerLog().filter { $0.provider == provider.rawValue && $0.kind == kind }
    }

    /// Statuses and the account's delivery settings, as the app loads them at launch.
    func loaded() async -> BackendApp {
        await app.connections.refreshStatuses()
        return self
    }
}

extension AppSession {
    /// Weeks put straight into the mock backend's plan, then refreshed: for plans no op makes.
    func putWeeks(_ weeks: [TrainingWeek]) async {
        guard let backend = mockBackend else { return }
        try? backend.backend.putWeeks(backend: backend.id, userID: backend.userID, weeks: weeks, now: training.now())
        await training.refresh()
    }
}
