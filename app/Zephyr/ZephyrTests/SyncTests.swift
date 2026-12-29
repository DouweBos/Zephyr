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

    @Test func localChangesSyncAfterTheyCalmDown() async throws {
        let transport = SyncTransport()
        let app = AppSession.mock(signedIn: true, transport: transport)
        let gate = SyncGate()
        app.settle = gate.wait
        await app.account.load()
        app.training.replanTired()
        app.training.dismissChanges()
        let ride = try #require(app.training.activities.last)
        app.deleteActivity(ride)
        await Task.yield()
        // Still settling: nothing goes up until the debounce lets go.
        #expect(transport.pushes == 0)
        gate.open()
        await app.autoSync?.value
        #expect(transport.pushes == 1)
        #expect(transport.pushedIDs.contains(ride.id))
    }

    @Test func signedOutChangesStayLocal() async throws {
        let transport = SyncTransport()
        let app = AppSession.mock(signedIn: false, transport: transport)
        app.settle = { _ in }
        app.training.replanTired()
        #expect(app.autoSync == nil)
        await app.autoSync?.value
        #expect(transport.pushes == 0)
    }
}

/// Stands in for the sync debounce: every wait holds until `open()`, and returns at once after it.
@MainActor
final class SyncGate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait(_: Duration) async {
        guard !isOpen else { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        waiters.forEach { $0.resume() }
        waiters = []
    }
}

/// Serves `/api/sync`: accepts every push and pulls nothing.
final class SyncTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var pushed: [[String]] = []
    private var fits: [String: Data] = [:]
    private var failing = false

    /// FIT uploads answer 500 while set.
    var failsFIT: Bool {
        get { lock.withLock { failing } }
        set { lock.withLock { failing = newValue } }
    }

    var pushes: Int { lock.withLock { pushed.count } }
    var pushedIDs: [String] { lock.withLock { pushed.flatMap(\.self) } }
    var uploadedFIT: [String: Data] { lock.withLock { fits } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        guard let url = request.url else { throw URLError(.badURL) }
        if url.path.contains("/api/fit/"), request.httpMethod == "PUT" {
            if failsFIT {
                return (Data("{\"error\":\"unavailable\"}".utf8), HTTPURLResponse(url: url, statusCode: 500, httpVersion: nil, headerFields: nil)!)
            }
            lock.withLock { fits[url.lastPathComponent] = request.httpBody ?? Data() }
            return (Data("{}".utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        guard url.path.hasSuffix("/api/sync") else { throw URLError(.notConnectedToInternet) }
        let body: Data
        if request.httpMethod == "PUT" {
            struct Push: Decodable { var records: [SyncRecord] }
            let records = try JSONDecoder.zephyr.decode(Push.self, from: request.httpBody ?? Data()).records
            lock.withLock { pushed.append(records.map(\.id)) }
            body = try JSONSerialization.data(withJSONObject: ["accepted": records.count])
        } else {
            body = try JSONSerialization.data(withJSONObject: ["records": [], "now": Date.now.timeIntervalSince1970 * 1000])
        }
        return (body, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}
