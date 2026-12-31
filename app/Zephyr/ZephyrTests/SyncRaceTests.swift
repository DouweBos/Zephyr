import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// Asks that cross on the way to the backend, as they do once its answers take real time.
@MainActor
struct SyncRaceTests {
    @Test func concurrentFlushesSendEachWaitingWriteOnce() async throws {
        let network = SlowTransport()
        let app = AppSession.mock(signedIn: true) { network.forwarding($0) }
        network.isOffline = true
        let rides = ["waiting-a", "waiting-b", "waiting-c"].enumerated().map { index, id in
            var ride = Fixtures.recordedRide(on: .now.addingTimeInterval(Double(-index) * 3_600))
            ride.id = id
            return ride
        }
        await app.training.addActivities(rides)
        #expect(app.training.pending.count == 3)

        network.isOffline = false
        network.delay = .milliseconds(30)
        async let first = app.training.send(.checkIn(day: .now, feeling: .good, soreness: nil))
        async let second = app.training.send(.checkIn(day: .now, feeling: nil, soreness: .none))
        async let third: Void = app.training.refresh()
        _ = await (first, second, third)

        #expect(app.training.pending.isEmpty)
        let sent = network.putActivityIDs
        for ride in rides { #expect(sent.filter { $0 == ride.id }.count == 1, "\(ride.id) sent \(sent)") }
        #expect(network.checkIns == 2)
    }

    @Test func aLoadFromBeforeAnAcceptedFTPDoesNotUndoIt() async throws {
        let network = SlowTransport()
        let app = AppSession.mock(signedIn: true) { network.forwarding($0) }
        let api = try #require(app.training.api)
        #expect(app.training.profile.ftpOverride != 301)
        // A refresh's profile, asked before the rider sets an FTP, answers only after the setting is on screen.
        network.hold = "/api/profile"
        async let early: Void? = try? app.training.load(.profile, from: api)
        await network.waitForHeld(1)
        async let accept: Void = app.setFTP(301)
        await network.waitForHeld(2)
        #expect(app.training.profile.ftpOverride == 301)
        network.releaseOldest()
        _ = await early
        #expect(app.training.profile.ftpOverride == 301, "the older answer came back over the rider's change")
        network.hold = nil
        network.releaseOldest()
        await accept
        #expect(app.training.profile.ftpOverride == 301 && app.training.ftp == 301)
    }

    @Test func aSettingSavedDuringARefreshShowsOnceItIsDone() async throws {
        let network = SlowTransport()
        let app = AppSession.mock(signedIn: true) { network.forwarding($0) }
        // A refresh asked what changed before the look was saved, and waits on Today.
        network.hold = "/api/today"
        async let refresh: Void = app.training.refresh()
        await network.waitForHeld(1)
        network.hold = nil
        async let save: Void = app.training.updateLook(GarageTests.garageLook)
        network.releaseOldest()
        _ = await (refresh, save)
        #expect(app.training.profile.look == GarageTests.garageLook)
    }
}

/// The mock backend at network pace: every answer after `delay`, answers for one path held on request, offline on request.
final class SlowTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var backend: (any HTTPTransport)?
    private var offline = false
    private var wait: Duration = .zero
    private var rides: [String] = []
    private var checkInCount = 0
    private var heldPath: String?
    private var held: [CheckedContinuation<Void, Never>] = []
    private var heldWaiters: [(Int, CheckedContinuation<Void, Never>)] = []

    var isOffline: Bool {
        get { lock.withLock { offline } }
        set { lock.withLock { offline = newValue } }
    }

    var delay: Duration {
        get { lock.withLock { wait } }
        set { lock.withLock { wait = newValue } }
    }

    var putActivityIDs: [String] { lock.withLock { rides } }
    var checkIns: Int { lock.withLock { checkInCount } }

    /// While set, each answer for this path waits for `releaseOldest()`.
    var hold: String? {
        get { lock.withLock { heldPath } }
        set { lock.withLock { heldPath = newValue } }
    }

    func forwarding(_ backend: any HTTPTransport) -> SlowTransport {
        lock.withLock { self.backend = backend }
        return self
    }

    func waitForHeld(_ count: Int) async {
        await withCheckedContinuation { continuation in
            lock.withLock {
                if held.count >= count { continuation.resume() } else { heldWaiters.append((count, continuation)) }
            }
        }
    }

    func releaseOldest() {
        lock.withLock { if !held.isEmpty { held.removeFirst().resume() } }
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        guard let url = request.url else { throw URLError(.badURL) }
        if isOffline { throw URLError(.notConnectedToInternet) }
        lock.withLock {
            if url.path.hasPrefix("/api/activities/"), request.httpMethod == "PUT" { rides.append(url.lastPathComponent) }
            if url.path.hasPrefix("/api/checkin"), request.httpMethod != "GET" { checkInCount += 1 }
        }
        guard let backend = lock.withLock({ backend }) else { throw URLError(.notConnectedToInternet) }
        let answer = try await backend.send(request)
        if request.httpMethod == "GET", url.path == hold {
            await withCheckedContinuation { continuation in
                lock.withLock {
                    held.append(continuation)
                    let ready = heldWaiters.filter { $0.0 <= held.count }
                    heldWaiters.removeAll { $0.0 <= held.count }
                    ready.forEach { $0.1.resume() }
                }
            }
        }
        let wait = delay
        if wait > .zero { try await Task.sleep(for: wait) }
        return answer
    }
}
