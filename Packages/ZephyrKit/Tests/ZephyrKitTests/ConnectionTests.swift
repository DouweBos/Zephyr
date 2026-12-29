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

  @MainActor @Test func workerConnectionTracksStatusAndSendsWorkouts() async throws {
    let transport = StubTransport()
    transport.responses["GET /api/providers"] = (200, #"[{"id":"garmin","connected":true,"athleteName":"Sam","connectedAt":1766000000000}]"#)
    transport.responses["POST /api/providers/garmin/workouts"] = (200, #"{"results":[{"id":"s1","externalId":"g1","status":"sent","message":null}]}"#)
    let garmin = WorkerConnection(.garmin, api: api(transport))
    try await garmin.completeAuthorization(callback: URL(string: "zephyr://connections/garmin?status=connected")!)
    #expect(garmin.status.isConnected)
    let template = WorkoutLibrary.template(id: "thr-2x20")!
    let session = PlannedSession(id: "s1", date: .now, kind: .ride(templateID: template.id, variant: .outdoor), plannedTSS: 80, durationMinutes: 80, isKey: true)
    let results = try await garmin.send([PlannedWorkout(session: session, template: template, ftp: 260)])
    #expect(results.first?.status == .sent)
    await #expect(throws: ConnectionError.self) {
      try await garmin.completeAuthorization(callback: URL(string: "zephyr://connections/garmin?status=error&reason=access_denied")!)
    }
  }

  @MainActor @Test func intervalsSyncsItsCalendarThroughTheWorker() async throws {
    let transport = StubTransport()
    transport.responses["GET /api/providers"] = (200, #"[{"id":"intervals","connected":true,"athleteName":"Sam","connectedAt":1766000000000}]"#)
    transport.responses["PUT /api/providers/intervals/calendar"] =
      (200, #"{"results":[{"id":"s1","externalId":"901","status":"sent","message":null}],"removed":2}"#)
    let intervals = WorkerConnection(.intervals, api: api(transport))
    #expect(intervals.capabilities == [.activities, .workouts, .rideUploads, .calendar])
    await #expect(throws: ConnectionError.notConnected) { try await intervals.syncCalendar([], from: .now, to: .now) }
    await intervals.refreshStatus()
    let template = try #require(WorkoutLibrary.template(id: "thr-2x20"))
    let day = try #require(Calendar.training.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 12)))
    let session = PlannedSession(id: "s1", date: day, kind: .ride(templateID: template.id, variant: .indoor), plannedTSS: 80,
                                 durationMinutes: 80, isKey: true)
    let result = try await intervals.syncCalendar([PlannedWorkout(session: session, template: template, ftp: 260)],
                                                  from: day, to: day.addingTimeInterval(6 * 86_400))
    #expect(result.removed == 2 && result.results.first?.externalId == "901")
    let body = try #require(transport.requests.last?.httpBody)
    let sent = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
    #expect(sent["from"] as? String == "2026-12-30" && sent["to"] as? String == "2027-01-05")
    #expect((sent["workouts"] as? [[String: Any]])?.first?["id"] as? String == "s1")
  }

  @MainActor @Test func onlyCalendarProvidersTakeACalendarSync() async {
    let garmin = MockConnection(.garmin)
    await #expect(throws: ConnectionError.self) { try await garmin.syncCalendar([], from: .now, to: .now) }
  }

  @MainActor @Test func mockCalendarDropsWhatsNoLongerPlanned() async throws {
    let intervals = MockConnection(.intervals)
    let template = try #require(WorkoutLibrary.template(id: "ss-2x20"))
    let today = Calendar.training.startOfDay(for: .now)
    let workouts = (0..<2).map { day in
      PlannedWorkout(session: PlannedSession(id: "s\(day)", date: today.addingTimeInterval(Double(day) * 86_400),
                                             kind: .ride(templateID: template.id, variant: .indoor), plannedTSS: 1, durationMinutes: 1, isKey: true),
                     template: template, ftp: 260)
    }
    let end = today.addingTimeInterval(6 * 86_400)
    _ = try await intervals.syncCalendar(workouts, from: today, to: end)
    let result = try await intervals.syncCalendar([workouts[0]], from: today, to: end)
    #expect(result.removed == 1 && intervals.calendar.keys.sorted() == ["s0"])
  }

  @Test func plannedWorkoutUsesAbsoluteWatts() {
    let template = WorkoutLibrary.template(id: "thr-2x20")!
    let session = PlannedSession(date: .now, kind: .ride(templateID: template.id, variant: .indoor), plannedTSS: 80, durationMinutes: 80, isKey: true)
    let workout = PlannedWorkout(session: session, template: template, ftp: 260)
    let interval = workout.steps.first { $0.kind == "active" }!
    #expect(interval.targetWattsLow == 247 && interval.targetWattsHigh == 260)
    #expect(workout.durationSec == template.durationSec(for: .indoor))
  }

  @Test func allOutStepsGoOutWithAnOpenTarget() throws {
    let template = try #require(WorkoutLibrary.template(id: "test-ftp20"))
    let session = PlannedSession(date: .now, kind: .ride(templateID: template.id, variant: .indoor), plannedTSS: 60, durationMinutes: 58, isKey: true)
    let workout = PlannedWorkout(session: session, template: template, ftp: 260)
    #expect(workout.steps.contains { $0.durationSec == 1200 && $0.targetWattsHigh == 0 })
    #expect(ZwoWriter.xml(for: template, ftp: 260).contains("<FreeRide Duration=\"1200\"/>"))
  }

  @Test func zwoCarriesFtpOverrideAndBlocks() {
    let template = WorkoutLibrary.template(id: "ss-2x20")!
    let xml = ZwoWriter.xml(for: template, ftp: 265)
    #expect(xml.contains("<ftpOverride>265</ftpOverride>"))
    #expect(xml.contains("<Warmup Duration=\"720\""))
    #expect(xml.contains("<SteadyState Duration=\"1200\" Power=\"0.905\""))
    #expect(xml.contains("<Cooldown"))
  }

  @Test func zwoFolderStaysInStep() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let sync = ZwoFolderSync(directory: dir)
    let a = WorkoutLibrary.template(id: "ss-2x20")!, b = WorkoutLibrary.template(id: "vo2-5x4")!
    let sa = PlannedSession(date: .now, kind: .ride(templateID: a.id, variant: .indoor), plannedTSS: 1, durationMinutes: 1, isKey: true)
    let sb = PlannedSession(date: .now.addingTimeInterval(86_400), kind: .ride(templateID: b.id, variant: .indoor), plannedTSS: 1, durationMinutes: 1, isKey: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try "keep".write(to: dir.appendingPathComponent("Mine.zwo"), atomically: true, encoding: .utf8)
    #expect(try sync.sync(sessions: [(sa, a), (sb, b)], ftp: 260).written.count == 2)
    #expect(try sync.sync(sessions: [(sa, a), (sb, b)], ftp: 260).written.isEmpty)
    let result = try sync.sync(sessions: [(sa, a)], ftp: 270)
    #expect(result.written.count == 1 && result.removed.count == 1)
    #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("Mine.zwo").path))
  }

  @MainActor @Test func syncEnginePushesThenPulls() async throws {
    final class Store: SyncStore {
      var applied: [SyncRecord] = []
      func records(changedSince: Date) -> [SyncRecord] {
        [SyncRecord(kind: .settings, id: "settings", updatedAt: .now, payload: .object(["focus": .string("climbing")]))]
      }
      func apply(_ records: [SyncRecord]) { applied += records }
    }
    let transport = StubTransport()
    transport.responses["PUT /api/sync"] = (200, #"{"accepted":1,"now":5}"#)
    transport.responses["GET /api/sync"] = (200, #"{"records":[{"kind":"plan","id":"plan","updatedAt":3,"deleted":false,"payload":{"a":1}}],"now":10}"#)
    let defaults = UserDefaults(suiteName: UUID().uuidString)!
    let engine = SyncEngine(api: api(transport), defaults: defaults)
    let store = Store()
    let result = try await engine.sync(store)
    #expect(result == .init(pushed: 1, pulled: 1))
    #expect(store.applied.first?.kind == .plan)
    #expect(engine.cursor == 10)
  }

  @Test func jsonValueRoundTrips() throws {
    let profile = Fixtures.athlete
    let value = try JSONValue(encoding: profile)
    #expect(try value.decode(AthleteProfile.self).focus == profile.focus)
  }
}
