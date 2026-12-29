import Foundation
import Synchronization
import Testing
@testable import ZephyrKit

/// The companion's Live Activity pushed through the Worker while the phone's link to the Mac is down.
struct CompanionPushTests {
  private let now = Date(timeIntervalSince1970: 1_800_000_000)

  private func riding(elapsed: Int = 600, left: Int = 90, label: String = "Over 105%", power: Int = 268) -> RideRemoteStatus {
    RideRemoteStatus(title: "Over-unders", phase: .riding, power: power, distance: 9_400, elapsedSec: elapsed,
                     interval: .init(label: label, targetWatts: 273, secondsLeft: left, next: "Under 90%", zone: 4, index: 3), isErg: true)
  }

  @Test func theMacPushesANewIntervalAtOnceNumbersEveryFifteenSecondsAndEndsOnce() throws {
    var schedule = CompanionPushSchedule()
    let first = schedule.next(CompanionLiveState(status: riding(), now: now), now: now)
    guard case .update(_, urgent: true) = try #require(first) else {
      Issue.record("The first push goes at once")
      return
    }
    // Five seconds on with new power: the numbers wait for fifteen.
    let five = now.addingTimeInterval(5)
    let early = schedule.next(CompanionLiveState(status: riding(elapsed: 605, left: 85, power: 290), now: five), now: five)
    #expect(early == nil)
    let fifteen = now.addingTimeInterval(15)
    let numbers = schedule.next(CompanionLiveState(status: riding(elapsed: 615, left: 75, power: 290), now: fifteen), now: fifteen)
    guard case .update(let state, urgent: false) = try #require(numbers) else { Issue.record("Numbers go at low priority"); return }
    #expect(state.power == 290)
    // A new interval goes straight away, urgently.
    let sixteen = now.addingTimeInterval(16)
    let next = schedule.next(CompanionLiveState(status: riding(elapsed: 616, left: 120, label: "Under 90%"), now: sixteen), now: sixteen)
    guard case .update(_, urgent: true) = try #require(next) else { Issue.record("A new interval is urgent"); return }
    var finished = riding()
    finished.phase = .finished
    let end = schedule.next(CompanionLiveState(status: finished, now: sixteen), now: sixteen)
    guard case .end = try #require(end) else {
      Issue.record("A finished ride ends the activity"); return
    }
    let again = schedule.next(CompanionLiveState(status: finished, now: sixteen), now: sixteen.addingTimeInterval(60))
    #expect(again == nil)
  }

  @Test func thePushCarriesActivityKitsOwnEncodingOfTheState() async throws {
    let transport = RecordingTransport()
    let api = ZephyrAPI(baseURL: URL(string: "https://zephyr.test/")!, transport: transport, token: { "token" })
    let state = CompanionLiveState(status: riding(), now: now)
    try await api.pushCompanion(token: "abc123", end: false, state: state, date: now.addingTimeInterval(60), urgent: true)
    try await api.registerPushToken("abc123", kind: .activity, environment: .sandbox)
    let requests = transport.requests.withLock { $0 }
    #expect(requests.map(\.url?.path) == ["/api/push/activity", "/api/push/tokens"])
    let data = try #require(requests[0].httpBody)
    let body = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    #expect(body["token"] as? String == "abc123" && body["event"] as? String == "update" && body["urgent"] as? Bool == true)
    #expect(body["staleDate"] as? Double == now.timeIntervalSince1970 + 60)
    // The phone decodes the content state with a default decoder, as ActivityKit does.
    let raw = try #require(body["contentState"])
    let contentState = try JSONSerialization.data(withJSONObject: raw)
    #expect(try JSONDecoder().decode(CompanionLiveState.self, from: contentState) == state)
  }
}

private final class RecordingTransport: HTTPTransport {
  let requests = Mutex<[URLRequest]>([])

  func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    requests.withLock { $0.append(request) }
    let response = HTTPURLResponse(url: try #require(request.url), statusCode: 200, httpVersion: nil, headerFields: nil)!
    return (Data("{}".utf8), response)
  }
}
