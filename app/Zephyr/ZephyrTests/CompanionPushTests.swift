import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// With the rider's phone off the companion's link, the Mac keeps its Live Activity current through the Worker.
@MainActor
struct CompanionPushAppTests {
    private final class PushTransport: HTTPTransport, @unchecked Sendable {
        private let lock = NSLock()
        private var bodies: [[String: Any]] = []
        private var answer = 200
        var pushes: [[String: Any]] { lock.withLock { bodies } }
        var status: Int {
            get { lock.withLock { answer } }
            set { lock.withLock { answer = newValue } }
        }

        func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            let url = try #require(request.url)
            var code = 200
            if url.path == "/api/push/activity" {
                let body = try JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any] ?? [:]
                code = lock.withLock {
                    bodies.append(body)
                    return answer
                }
            }
            let data = Data((code == 200 ? "{}" : #"{"error":"gone"}"#).utf8)
            return (data, try #require(HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: nil)))
        }
    }

    @Test func withThePhoneAwayTheMacPushesItsRideUntilTheTokenIsGone() async throws {
        let transport = PushTransport()
        let app = AppSession.mock(signedIn: true, transport: transport)
        app.account.readSession()
        let trainer = try #require(app.trainer as? MockTrainer)
        app.startZephyrRide(route: AppSession.freeRideStart.route)
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        let now = Date.now
        // No phone has given a token: nothing goes.
        app.pushCompanionWhileAway(now: now)
        app.rideRemoteHost.activityToken = "abc123"
        app.pushCompanionWhileAway(now: now)
        app.pushCompanionWhileAway(now: now.addingTimeInterval(1))
        for _ in 0..<100 where transport.pushes.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(transport.pushes.count == 1)
        #expect(transport.pushes.first?["token"] as? String == "abc123" && transport.pushes.first?["event"] as? String == "update")

        // The activity ended on the phone: the Worker says gone and the Mac forgets the token.
        transport.status = 410
        trainer.simulate(power: 200)
        ride.start()
        app.pushCompanionWhileAway(now: now.addingTimeInterval(2))
        for _ in 0..<100 where app.rideRemoteHost.activityToken != nil { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(transport.pushes.count == 2 && transport.pushes.last?["urgent"] as? Bool == true)
        #expect(app.rideRemoteHost.activityToken == nil)
    }
}
