import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// The Mac's ride summary: its finish still and where the upload stands.
@MainActor
@Suite(.serialized)
struct RideSummaryTests {
    func finishedRide(_ app: AppSession) throws -> ZephyrRideSession {
        let trainer = try #require(app.trainer as? MockTrainer)
        app.startZephyrRide(route: try #require(EngineRoutes.route(id: "polder-loop")))
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        trainer.simulate(power: 200)
        ride.start()
        for _ in 1...1_200 { ride.tick(dt: 0.1) }
        ride.finish()
        return ride
    }

    @Test func theSummaryAsksForAFinishStillOnce() throws {
        let app = AppSession.mock()
        let ride = try finishedRide(app)
        #expect(ride.savedActivity != nil)
        _ = ride.gallery.takeRequests()
        ride.snapFinish()
        ride.snapFinish()
        let finishes = ride.gallery.takeRequests().filter { $0.moment.kind == .finish }
        #expect(finishes.count == 1)
        #expect(finishes.first?.moment.caption == "The finish")
    }

    @Test func theUploadStatusFollowsTheServersAnswer() async throws {
        let app = AppSession.mock()
        let ride = try finishedRide(app)
        #expect(app.lastRideUpload == .unsaved)
        app.saveRide()
        #expect(app.lastRideUpload == .sending)
        #expect(app.judgedActivity(of: ride) == nil)
        await app.rideUpload?.value
        #expect(app.lastRideUpload == .saved)
        #expect(app.lastRideProgress != nil)
        #expect(app.judgedActivity(of: ride)?.id == ride.savedActivity?.id)
    }
}
