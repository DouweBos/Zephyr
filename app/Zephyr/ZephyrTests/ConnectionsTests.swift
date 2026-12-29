import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

@MainActor
struct ConnectionsTests {
    private func store(folder: URL, defaults: UserDefaults? = nil) -> (ConnectionsStore, TrainingStore) {
        let training = TrainingStore(store: MemoryLocalStore(LocalSnapshot(
            profile: Fixtures.athlete, onboarded: true, plan: nil, activities: Fixtures.activities(), changes: [:])))
        let providers: [ProviderConnection] = [MockConnection(.strava), MockConnection(.garmin), MockConnection(.zwift, connected: false)]
        return (ConnectionsStore(providers: providers, training: training, zwiftDirectory: { folder }, defaults: defaults), training)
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

    @Test func eachRidersWorkoutsGoIntoTheirOwnZwiftProfileFolder() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("zephyr-zwift-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        for id in ["111", "222"] {
            try FileManager.default.createDirectory(at: root.appendingPathComponent(id), withIntermediateDirectories: true)
        }
        let samSuite = "zwift-sam-\(UUID().uuidString)", alexSuite = "zwift-alex-\(UUID().uuidString)"
        let samDefaults = try #require(UserDefaults(suiteName: samSuite)), alexDefaults = try #require(UserDefaults(suiteName: alexSuite))
        defer {
            samDefaults.removePersistentDomain(forName: samSuite)
            alexDefaults.removePersistentDomain(forName: alexSuite)
        }
        let (sam, _) = store(folder: root, defaults: samDefaults)
        let (alex, _) = store(folder: root, defaults: alexDefaults)
        #expect(sam.zwiftProfiles == ["111", "222"])
        sam.chooseZwiftProfile("111")
        alex.chooseZwiftProfile("222")
        let template = try #require(WorkoutLibrary.all.first)
        #expect(sam.saveToZwiftFolder(template)?.deletingLastPathComponent().lastPathComponent == "111")
        #expect(alex.saveToZwiftFolder(template)?.deletingLastPathComponent().lastPathComponent == "222")
        sam.syncZwiftFolder()
        alex.syncZwiftFolder()
        guard case .synced(let samFolder, _, _) = sam.zwiftFolder, case .synced(let alexFolder, _, _) = alex.zwiftFolder else {
            Issue.record("not synced")
            return
        }
        #expect(samFolder.lastPathComponent == "111" && alexFolder.lastPathComponent == "222")
        // The choice is the rider's, kept in their own settings.
        let (samAgain, _) = store(folder: root, defaults: samDefaults)
        #expect(samAgain.zwiftProfile == "111")
        #expect(samAgain.riderZwiftDirectory()?.lastPathComponent == "111")
        // A folder without Zwift's profiles is written as is.
        let (plain, _) = store(folder: root.appendingPathComponent("111"))
        #expect(plain.riderZwiftDirectory()?.lastPathComponent == "111")
    }

    @Test func zwoShareFileIsWritten() throws {
        let (connections, training) = store(folder: FileManager.default.temporaryDirectory)
        let ride = try #require(training.plan.weeks.flatMap(\.sessions).first { $0.kind.isRide })
        let url = try #require(connections.zwoFile(for: ride))
        let xml = try String(contentsOf: url, encoding: .utf8)
        #expect(xml.contains("<workout_file>"))
    }
}
