import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// Connections over the mock backend, whose providers answer without a network.
@MainActor
struct ConnectionsTests {
    private static func scratch(_ name: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("zephyr-\(name)-\(UUID().uuidString)", isDirectory: true)
    }

    @Test func callbackConnectsTheProvider() async throws {
        let backend = await BackendApp().loaded()
        let connections = backend.connections
        #expect(connections.provider(.zwift)?.status.isConnected == false)
        let url = try #require(await connections.authorizationURL(for: .zwift))
        await connections.handleCallback(url)
        #expect(connections.provider(.zwift)?.status.isConnected == true)
    }

    @Test func disconnectDropsTheConnection() async {
        let backend = await BackendApp().loaded()
        #expect(backend.connections.provider(.strava)?.status.isConnected == true)
        await backend.connections.disconnect(.strava)
        #expect(backend.connections.provider(.strava)?.status.isConnected == false)
    }

    @Test func zwiftFolderGetsTheIndoorWeek() async throws {
        let folder = Self.scratch("zwift")
        defer { try? FileManager.default.removeItem(at: folder) }
        let backend = BackendApp()
        let connections = backend.connections(folder: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("<workout_file/>".utf8).write(to: folder.appendingPathComponent("Mine.zwo"))
        await connections.syncZwiftFolder()
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0 != "Mine.zwo" }
        let built = try await #require(backend.app.training.api).planZwo()
        #expect(!built.isEmpty)
        #expect(Set(files) == Set(built.map(\.name)))
        #expect(files.allSatisfy { $0.hasPrefix("Zephyr-") && $0.hasSuffix(".zwo") })
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("Mine.zwo").path), "only Zephyr's own files go")
    }

    @Test func eachRidersWorkoutsGoIntoTheirOwnZwiftProfileFolder() async throws {
        let root = Self.scratch("zwift-profiles")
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
        let backend = BackendApp()
        let sam = backend.connections(folder: root, defaults: samDefaults)
        let alex = backend.connections(folder: root, defaults: alexDefaults)
        #expect(sam.zwiftProfiles == ["111", "222"])
        await sam.chooseZwiftProfile("111")
        await alex.chooseZwiftProfile("222")
        let template = try #require(WorkoutLibrary.all.first)
        #expect(await sam.saveToZwiftFolder(template)?.deletingLastPathComponent().lastPathComponent == "111")
        #expect(await alex.saveToZwiftFolder(template)?.deletingLastPathComponent().lastPathComponent == "222")
        guard case .synced(let samFolder, _, _) = sam.zwiftFolder, case .synced(let alexFolder, _, _) = alex.zwiftFolder else {
            Issue.record("not synced")
            return
        }
        #expect(samFolder.lastPathComponent == "111" && alexFolder.lastPathComponent == "222")
        // The choice is the rider's, kept in their own settings.
        let samAgain = backend.connections(folder: root, defaults: samDefaults)
        #expect(samAgain.zwiftProfile == "111")
        #expect(samAgain.riderZwiftDirectory()?.lastPathComponent == "111")
        // A folder without Zwift's profiles is written as is.
        #expect(backend.connections(folder: root.appendingPathComponent("111")).riderZwiftDirectory()?.lastPathComponent == "111")
    }

    @Test func zwoShareFileIsBuiltByTheBackend() async throws {
        let backend = BackendApp()
        let ride = try #require(backend.app.training.plan.weeks.flatMap(\.sessions).first { $0.kind.isRide })
        let file = try await backend.connections.zwoFile(for: ride)
        #expect(file.xml.contains("<workout_file>"))
        #expect(file.sessionId == ride.id)
    }

    @Test func aRideFileIsImportedAndSentOnToTheConnectedServices() async throws {
        let backend = await BackendApp().loaded()
        let url = Self.fixtureGPX()
        defer { try? FileManager.default.removeItem(at: url) }
        await backend.connections.importRideFile(url)
        let message = try #require(backend.connections.message)
        #expect(message.hasPrefix("Imported "), "\(message)")
        #expect(message.contains("Sent it to") && message.contains("Strava"))
        #expect(try backend.sent(to: .strava, "upload").count == 1)
    }

    /// A short GPX ride with times and watts, written for the test.
    private static func fixtureGPX() -> URL {
        let start = Date.now.addingTimeInterval(-3 * 3600)
        let points = stride(from: 0, to: 1200, by: 2).map { i -> String in
            let time = ISO8601DateFormatter().string(from: start.addingTimeInterval(Double(i)))
            return "<trkpt lat=\"\(52.09 + Double(i) * 0.0001)\" lon=\"5.12\"><ele>2</ele><time>\(time)</time>"
                + "<extensions><power>200</power></extensions></trkpt>"
        }
        let gpx = "<?xml version=\"1.0\"?><gpx version=\"1.1\" creator=\"test\"><trk><name>Test ride</name><trkseg>"
            + points.joined() + "</trkseg></trk></gpx>"
        let url = scratch("ride").appendingPathExtension("gpx")
        try? Data(gpx.utf8).write(to: url)
        return url
    }
}
