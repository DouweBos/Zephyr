import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

@MainActor
struct SyncTests {
    @Test func deletingAnActivityLeavesATombstone() throws {
        let app = AppSession.mock()
        let ride = try #require(app.training.activities.last { $0.strength == nil })
        app.deleteActivity(ride)
        #expect(app.training.activity(id: ride.id) == nil)
        let record = try #require(app.training.records(changedSince: .distantPast).first { $0.id == ride.id })
        #expect(record.kind == .workout)
        #expect(record.deleted)
        // A provider re-import doesn't bring it back.
        app.training.addActivities([ride])
        #expect(app.training.activity(id: ride.id) == nil)
    }

    @Test func strengthTombstonesKeepTheirKind() throws {
        let app = AppSession.mock()
        let lift = try #require(app.training.activities.last { $0.strength != nil })
        app.training.deleteActivity(id: lift.id)
        let record = try #require(app.training.records(changedSince: .distantPast).first { $0.id == lift.id })
        #expect(record.kind == .strength)
        #expect(record.deleted)
    }

    @Test func pulledDeleteRemovesTheActivity() throws {
        let app = AppSession.mock()
        let ride = try #require(app.training.activities.last)
        let kind: SyncRecord.Kind = ride.strength == nil ? .workout : .strength
        app.training.apply([SyncRecord(kind: kind, id: ride.id, updatedAt: .now, deleted: true, payload: .null)])
        #expect(app.training.activity(id: ride.id) == nil)
        // Stamped with the record's time, so it isn't pushed straight back.
        #expect(app.training.records(changedSince: .now.addingTimeInterval(1)).isEmpty)
    }

    @Test func newerLocalEditBeatsAPulledDelete() throws {
        let app = AppSession.mock()
        var ride = Fixtures.recordedRide(on: .now)
        ride.id = "local-ride"
        app.training.addActivities([ride])
        #expect(app.training.activity(id: ride.id) != nil)
        let stale = Date.now.addingTimeInterval(-3_600)
        app.training.apply([SyncRecord(kind: .workout, id: ride.id, updatedAt: stale, deleted: true, payload: .null)])
        #expect(app.training.activity(id: ride.id) != nil)
    }

    @Test func pulledActivitiesAreNotEchoed() throws {
        let app = AppSession.mock()
        var ride = Fixtures.recordedRide(on: .now)
        ride.id = "other-device-ride"
        ride.streams = nil
        // Whole seconds: records carry milliseconds.
        let sent = Date(timeIntervalSince1970: (Date.now.timeIntervalSince1970 - 60).rounded())
        try app.training.apply([SyncRecord(kind: .workout, id: ride.id, updatedAt: sent, payload: JSONValue(encoding: ride))])
        #expect(app.training.activity(id: ride.id) != nil)
        #expect(!app.training.records(changedSince: sent).contains { $0.id == ride.id })
    }
}
