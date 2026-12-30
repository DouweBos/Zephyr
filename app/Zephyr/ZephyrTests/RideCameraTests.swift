import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// The ride's camera choice and clean view as the app keeps them; the engine frames each camera (`ride_core::live::camera`).
@MainActor
@Suite(.serialized)
struct RideCameraTests {
    @Test func theScriptChangesTheCamera() {
        var script = RideScript("10 camera first; 20 camera drone; 30 camera roadside; 40 camera orbit")
        #expect(script.due(at: 40) == [.camera(.firstPerson), .camera(.drone), .camera(.roadside)])
    }

    @Test func theCleanViewTogglesAndEndsWithTheRide() throws {
        let app = AppSession.mock()
        app.startZephyrRide(route: try #require(RouteLibrary.route(id: "polder-loop")))
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        ride.start()
        ride.toggleCleanView()
        #expect(ride.isCleanView && ride.cleanViewSince != nil)
        ride.setCamera(.drone)
        #expect(ride.isCleanView, "it stays through a change of camera")
        ride.toggleCleanView()
        #expect(!ride.isCleanView && ride.cleanViewSince == nil)
        ride.setCleanView(true)
        ride.finish()
        #expect(!ride.isCleanView, "the summary always shows")
        ride.setCleanView(true)
        #expect(!ride.isCleanView)
        var script = RideScript("10 clean on; 20 clean off; 30 clean maybe")
        #expect(script.due(at: 30) == [.clean(true), .clean(false)])
        ride.setCamera(.chase)
    }

    @Test func theSummaryHidesTheNamesOverTheRiders() throws {
        let app = AppSession.mock()
        app.startZephyrRide(route: try #require(RouteLibrary.route(id: "polder-loop")))
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        ride.start()
        #expect(ride.showsWorldOverlays)
        ride.setCleanView(true)
        #expect(!ride.showsWorldOverlays)
        ride.setCleanView(false)
        ride.finish()
        #expect(ride.phase == .finished && !ride.showsWorldOverlays, "no name pokes out above the summary card")
    }

    @Test func cAndTheCommandsChangeTheRidesCamera() throws {
        let app = AppSession.mock()
        app.startZephyrRide(route: try #require(RouteLibrary.route(id: "polder-loop")))
        let ride = try #require(app.zephyrRide)
        ride.setCamera(.chase)
        ride.cycleCamera()
        #expect(ride.camera == .firstPerson)
        ride.perform(.cycleCamera)
        #expect(ride.camera == .roadside && ride.remoteStatus.camera == .roadside)
        ride.perform(.camera(.drone))
        #expect(ride.camera == .drone)
        #expect(ZephyrPreferences.rideCamera() == .drone, "kept for the next ride")
        ride.setCamera(.chase)
    }
}
