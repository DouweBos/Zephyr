import Foundation
import Testing
@testable import ZephyrKit

final class StubTransport: HTTPTransport, @unchecked Sendable {
  var responses: [String: (Int, String)] = [:]
  private(set) var requests: [URLRequest] = []

  func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    requests.append(request)
    let key = "\(request.httpMethod ?? "GET") \(request.url!.path)"
    let (status, body) = responses[key] ?? (404, #"{"error":"not_found"}"#)
    return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
  }
}

struct ConnectionTests {
  init() { TestCatalog.load() }

  @Test func catalogIsFetchedWithoutATokenAndSkippedWhenUnchanged() async throws {
    let stub = StubTransport()
    let json = String(decoding: try WorkoutLibrary.catalog.encoded(), as: UTF8.self)
    stub.responses["GET /api/catalog"] = (200, json)
    let api = ZephyrAPI(baseURL: URL(string: "https://zephyr.test")!, transport: stub) { nil }
    let fetched = try #require(try await api.catalog(etag: nil))
    #expect(fetched.catalog.workouts.count == WorkoutLibrary.catalog.workouts.count)
    #expect(stub.requests[0].value(forHTTPHeaderField: "Authorization") == nil)
    stub.responses["GET /api/catalog"] = (304, "")
    #expect(try await api.catalog(etag: "\"abc\"") == nil)
    #expect(stub.requests[1].value(forHTTPHeaderField: "If-None-Match") == "\"abc\"")
  }

  static let workerActivity = """
    {"activities":[{"id":"strava-1","source":"strava","externalId":"1","name":"Morning Ride","sport":"ride",
    "startDate":"2026-12-20T08:00:00Z","durationSec":3600,"movingSec":3500,"distanceM":30000,"elevationM":300,
    "avgPower":200,"normalizedPower":215,"avgHeartRate":140,"maxHeartRate":170,"avgCadence":88,"kilojoules":720,
    "streams":{"time":[0,1,2],"power":[200,210,190],"heartRate":null,"cadence":null,"latlng":[[52.1,5.1],[52.1,5.2],[52.2,5.2]]},
    "laps":[{"startSec":0,"durationSec":3600,"avgPower":200,"avgHeartRate":null}]}]}
    """

  func api(_ transport: StubTransport, token: String? = "tok") -> ZephyrAPI {
    ZephyrAPI(baseURL: URL(string: "https://zephyr.houwert.dev/")!, transport: transport, token: { token })
  }

  @Test func decodesTheWorkersActivityShape() async throws {
    let transport = StubTransport()
    transport.responses["GET /api/providers/strava/activities"] = (200, Self.workerActivity)
    let activities = try await api(transport).activities(.strava, after: .distantPast)
    #expect(activities.count == 1)
    #expect(activities[0].streams?.latlng?.count == 3)
    #expect(activities[0].laps.first?.avgPower == 200)
    #expect(transport.requests[0].value(forHTTPHeaderField: "Authorization") == "Bearer tok")
  }

  @Test func errorsCarryTheServerCode() async {
    let transport = StubTransport()
    transport.responses["POST /api/providers/zwift/authorize"] = (502, #"{"error":"provider_error"}"#)
    await #expect(throws: APIError.server(status: 502, code: "provider_error")) { try await api(transport).authorize(.zwift) }
    await #expect(throws: APIError.signedOut) { try await api(transport, token: nil).providers() }
  }

  @MainActor @Test func workerConnectionTracksStatus() async throws {
    let transport = StubTransport()
    transport.responses["GET /api/providers"] = (200, #"[{"id":"garmin","connected":true,"athleteName":"Sam","connectedAt":1766000000000}]"#)
    let garmin = WorkerConnection(.garmin, api: api(transport))
    try await garmin.completeAuthorization(callback: URL(string: "zephyr://connections/garmin?status=connected")!)
    #expect(garmin.status.isConnected)
    await #expect(throws: ConnectionError.self) {
      try await garmin.completeAuthorization(callback: URL(string: "zephyr://connections/garmin?status=error&reason=access_denied")!)
    }
  }

  @Test func theBackendSendsThePlanAndKeepsTheCalendar() async throws {
    let transport = StubTransport()
    transport.responses["POST /api/plan/send"] =
      (200, #"{"deliveries":[{"provider":"garmin","sent":1,"failed":false,"results":[{"id":"s1","externalId":"g1","status":"sent","message":null}]}]}"#)
    transport.responses["PUT /api/plan/calendar/intervals"] = (200, #"{"sent":4,"removed":2}"#)
    transport.responses["PATCH /api/delivery"] =
      (200, #"{"autoSend":false,"pastRidesOffered":[],"destinations":[{"provider":"intervals","calendar":true,"lastSentAt":null,"lastCalendarAt":1}]}"#)
    let client = api(transport)
    let answer = try await client.sendPlan(to: .garmin, sessionIDs: ["s1"])
    #expect(answer.deliveries.first?.results.first?.status == .sent)
    let sentBody = try #require(transport.requests.last?.httpBody)
    let body = try #require(try JSONSerialization.jsonObject(with: sentBody) as? [String: Any])
    #expect(body["provider"] as? String == "garmin" && body["sessionIds"] as? [String] == ["s1"])
    #expect(try await client.setCalendar(.intervals, on: true).removed == 2)
    let state = try await client.updateDelivery(autoSend: false)
    #expect(!state.autoSend && state.destination(.intervals)?.calendar == true)
  }

  @Test func aRefusalCarriesTheBackendsReason() async {
    let transport = StubTransport()
    transport.responses["POST /api/workouts/import"] = (400, #"{"error":"bad_request","reason":"That file has no steps to ride."}"#)
    await #expect(throws: APIError.refused("That file has no steps to ride.")) {
      try await api(transport).importWorkout(Data("x".utf8), fileName: "empty.zwo")
    }
  }

  @Test func zwoFolderStaysInStep() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let sync = ZwoFolderSync(directory: dir)
    let a = ZwoFile(name: "Zephyr-2027-01-08-Sweet-spot.zwo", sessionId: "a", xml: "<workout_file>a</workout_file>")
    let b = ZwoFile(name: "Zephyr-2027-01-09-VO2.zwo", sessionId: "b", xml: "<workout_file>b</workout_file>")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try "keep".write(to: dir.appendingPathComponent("Mine.zwo"), atomically: true, encoding: .utf8)
    #expect(try sync.sync([a, b]).written.count == 2)
    #expect(try sync.sync([a, b]).written.isEmpty)
    var changed = a
    changed.xml = "<workout_file>a at 270 W</workout_file>"
    let result = try sync.sync([changed])
    #expect(result.written.count == 1 && result.removed.count == 1)
    #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("Mine.zwo").path))
    // A name from the server never writes outside the folder.
    #expect(try sync.sync([ZwoFile(name: "../escape.zwo", xml: "x")]).written.isEmpty)
  }

  @Test func jsonValueRoundTrips() throws {
    let profile = Fixtures.athlete
    let value = try JSONValue(encoding: profile)
    #expect(try value.decode(AthleteProfile.self).focus == profile.focus)
  }
}
