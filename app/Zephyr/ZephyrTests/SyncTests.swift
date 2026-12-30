import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// The apps ask the backend and cache its answers: rides wait offline, planning needs a connection.
@MainActor
struct SyncTests {
    @Test func aDeletedActivityStaysDeleted() async throws {
        let app = AppSession.mock()
        let ride = try #require(app.training.activities.last { $0.strength == nil })
        await app.deleteActivity(ride)
        #expect(app.training.activity(id: ride.id) == nil)
        // A provider re-import doesn't bring it back.
        await app.training.addActivities([ride])
        await app.training.refresh()
        #expect(app.training.activity(id: ride.id) == nil)
    }

    @Test func aRideRecordedOfflineWaitsThenGoesUp() async throws {
        let network = FITTransport()
        let app = AppSession.mock(signedIn: true) { network.forwarding($0) }
        network.isOffline = true
        var ride = Fixtures.recordedRide(on: .now)
        ride.id = "offline-ride"
        await app.training.addActivities([ride])
        // Shown at once, kept for later.
        #expect(app.training.activity(id: ride.id) != nil)
        #expect(app.training.pending.count == 1)
        #expect(app.training.isOffline)

        network.isOffline = false
        await app.training.refresh()
        #expect(app.training.pending.isEmpty)
        #expect(!app.training.isOffline)
        #expect(network.putActivityIDs.contains(ride.id))
        #expect(app.training.activity(id: ride.id) != nil)
    }

    @Test func planningOfflineNeedsAConnection() async throws {
        let network = FITTransport()
        let app = AppSession.mock(signedIn: true) { network.forwarding($0) }
        let before = app.training.plan
        network.isOffline = true
        await app.training.replanTired()
        #expect(app.training.lastRefusal == TrainingStore.needsConnection)
        #expect(app.training.plan == before)
    }

    @Test func localChangesSyncAfterTheyCalmDown() async throws {
        let app = AppSession.mock(signedIn: true)
        let gate = SyncGate()
        app.settle = gate.wait
        await app.account.load()
        await app.training.replanTired()
        await Task.yield()
        // Still settling: nothing syncs until the debounce lets go.
        #expect(app.account.lastSync == nil)
        gate.open()
        await app.autoSync?.value
        #expect(app.account.lastSync != nil)
    }

    @Test func signedOutPlanningIsRefused() async throws {
        let app = AppSession.mock(signedIn: false)
        app.settle = { _ in }
        let before = app.training.plan
        await app.training.replanTired()
        #expect(app.training.lastRefusal == TrainingStore.needsConnection)
        #expect(app.training.plan == before)
        #expect(app.autoSync == nil)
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

/// Wraps the mock backend: keeps FIT uploads, notes rides sent, and drops off the network on request.
final class FITTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var backend: (any HTTPTransport)?
    private var fits: [String: Data] = [:]
    private var rides: [String] = []
    private var failing = false
    private var offline = false

    /// FIT uploads answer 500 while set.
    var failsFIT: Bool {
        get { lock.withLock { failing } }
        set { lock.withLock { failing = newValue } }
    }

    /// Every request fails as with no network while set.
    var isOffline: Bool {
        get { lock.withLock { offline } }
        set { lock.withLock { offline = newValue } }
    }

    var uploadedFIT: [String: Data] { lock.withLock { fits } }
    var putActivityIDs: [String] { lock.withLock { rides } }

    func forwarding(_ backend: any HTTPTransport) -> FITTransport {
        lock.withLock { self.backend = backend }
        return self
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        guard let url = request.url else { throw URLError(.badURL) }
        if isOffline { throw URLError(.notConnectedToInternet) }
        if url.path.contains("/api/fit/"), request.httpMethod == "PUT" {
            if failsFIT {
                return (Data("{\"error\":\"unavailable\"}".utf8), HTTPURLResponse(url: url, statusCode: 500, httpVersion: nil, headerFields: nil)!)
            }
            lock.withLock { fits[url.lastPathComponent] = request.httpBody ?? Data() }
            return (Data("{}".utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        if url.path.hasPrefix("/api/activities/"), request.httpMethod == "PUT" {
            lock.withLock { rides.append(url.lastPathComponent) }
        }
        guard let backend = lock.withLock({ backend }) else { throw URLError(.notConnectedToInternet) }
        return try await backend.send(request)
    }
}
