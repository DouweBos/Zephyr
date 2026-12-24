import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

@MainActor
struct ConnectionsTests {
    private func store(folder: URL) -> (ConnectionsStore, TrainingStore) {
        let training = TrainingStore(store: MemoryLocalStore(LocalSnapshot(
            profile: Fixtures.athlete, onboarded: true, plan: nil, activities: Fixtures.activities(), changes: [:])))
        let providers: [ProviderConnection] = [MockConnection(.strava), MockConnection(.garmin), MockConnection(.zwift, connected: false)]
        return (ConnectionsStore(providers: providers, training: training, zwiftDirectory: { folder }), training)
    }

    @Test func callbackConnectsTheProvider() async throws {
        let (connections, _) = store(folder: FileManager.default.temporaryDirectory)
        let url = try #require(await connections.authorizationURL(for: .zwift))
        await connections.handleCallback(url)
        #expect(connections.provider(.zwift)?.status.isConnected == true)
    }

    @Test func disconnectDropsTheConnection() async {
        let (connections, _) = store(folder: FileManager.default.temporaryDirectory)
        await connections.disconnect(.strava)
        #expect(connections.provider(.strava)?.status.isConnected == false)
    }

    @Test func zwiftFolderGetsTheIndoorWeek() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zephyr-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let (connections, _) = store(folder: folder)
        connections.syncZwiftFolder()
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        #expect(files.allSatisfy { $0.hasPrefix("Zephyr-") && $0.hasSuffix(".zwo") })
        #expect(files.count == connections.upcomingRides(indoorOnly: true).count)
    }

    @Test func zwoShareFileIsWritten() throws {
        let (connections, training) = store(folder: FileManager.default.temporaryDirectory)
        let ride = try #require(training.plan.weeks.flatMap(\.sessions).first { $0.kind.isRide })
        let url = try #require(connections.zwoFile(for: ride))
        let xml = try String(contentsOf: url, encoding: .utf8)
        #expect(xml.contains("<workout_file>"))
    }
}
