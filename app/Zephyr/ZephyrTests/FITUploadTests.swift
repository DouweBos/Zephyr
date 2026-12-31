import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// A Zephyr ride leaves as the engine's FIT: shared from the summary, and uploaded beside its record when signed in.
@MainActor
struct FITUploadTests {
    private func rideAndFinish(_ app: AppSession, seconds: Int = 120) throws -> (activity: Activity, fit: Data) {
        let trainer = try #require(app.trainer as? MockTrainer)
        app.startZephyrRide(route: AppSession.freeRideStart.route)
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        trainer.simulate(power: 200)
        ride.start()
        var clock = Date.now
        for _ in 0..<(seconds * 10) {
            clock = clock.addingTimeInterval(0.1)
            ride.tick(dt: 0.1)
        }
        ride.finish()
        app.saveRide()
        return (try #require(ride.savedActivity), try #require(ride.savedFIT))
    }

    @Test func aFinishedRideGoesUpAsFITWithTheNextSync() async throws {
        let transport = FITTransport()
        let app = AppSession.mock(signedIn: true) { transport.forwarding($0) }
        app.settle = { _ in }
        await app.account.load()
        let (activity, fit) = try rideAndFinish(app)
        await app.rideUpload?.value
        await app.autoSync?.value
        // The road is in the streams, so the file carries distance and altitude.
        #expect(activity.streams?.distance?.count == activity.durationSec)
        #expect((activity.streams?.distance?.last ?? 0) > 100)
        let data = try #require(transport.uploadedFIT[activity.id])
        #expect(data == fit)
        #expect(transport.putActivityIDs.contains(activity.id))
        #expect(Array(data[8..<12]) == Array(".FIT".utf8))
        // Fourteen bytes a record a second at least.
        #expect(data.count > activity.durationSec * 14)
        #expect(app.account.pendingFIT.isEmpty)
    }

    @Test func signedOutTheFileWaitsAndTheSummaryStillShares() throws {
        let transport = FITTransport()
        let app = AppSession.mock(signedIn: false) { transport.forwarding($0) }
        let (activity, fit) = try rideAndFinish(app, seconds: 90)
        #expect(app.account.pendingFIT[activity.id] == fit)
        #expect(transport.uploadedFIT.isEmpty)
        let directory = FileManager.default.temporaryDirectory.appending(path: "zephyr-fit-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = try FITFile(activity: activity, data: fit).write(to: directory)
        #expect(url.pathExtension == "fit" && url.lastPathComponent.contains(activity.name))
        #expect(try Data(contentsOf: url) == fit)
    }

    @Test func aWaitingFITSurvivesARelaunchAndARetry() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "zephyr-pending-fit-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let offline = AppSession.mock(signedIn: false, fitDirectory: directory)
        let (activity, fit) = try rideAndFinish(offline, seconds: 90)
        let file = directory.appending(path: "\(activity.id).fit")
        #expect(FileManager.default.fileExists(atPath: file.path))
        // Relaunched signed in: the file is read back; a failed upload keeps it for the next sync.
        let transport = FITTransport()
        transport.failsFIT = true
        let app = AppSession.mock(signedIn: true, transport: { transport.forwarding($0) }, fitDirectory: directory)
        #expect(app.account.pendingFIT[activity.id] == fit)
        await app.account.sync(app.training)
        #expect(transport.uploadedFIT[activity.id] == nil)
        #expect(FileManager.default.fileExists(atPath: file.path))
        transport.failsFIT = false
        await app.account.sync(app.training)
        #expect(transport.uploadedFIT[activity.id] == fit)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(app.account.pendingFIT.isEmpty)
    }
}
