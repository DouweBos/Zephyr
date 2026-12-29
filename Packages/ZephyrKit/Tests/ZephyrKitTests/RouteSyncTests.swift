import Foundation
import Synchronization
import Testing
@testable import ZephyrKit

/// Imported routes kept the same on each of the rider's Macs through the Worker.
@MainActor
struct RouteSyncTests {
  @Test func routesImportedOnOneMacSyncToAnother() async throws {
    let worker = FakeRouteWorker(), api = worker.api
    let home = FakeMac(), office = FakeMac()
    home.add("gpx-huy", at: 1000)
    home.add("gpx-alpe", at: 2000)
    try await RouteSync.sync(home, api: api)
    let first = try await RouteSync.sync(office, api: api)
    // Signed in on another Mac, it takes both islands in, oldest first.
    #expect(first.download == ["gpx-huy", "gpx-alpe"])
    #expect(office.files == home.files && office.routeStamps == home.routeStamps)
    // A route rebuilt at the office replaces the one at home; deleted at home, it goes at the office.
    office.add("gpx-huy", at: 3000, body: "rebuilt")
    try await RouteSync.sync(office, api: api)
    home.delete("gpx-alpe", at: 3500)
    try await RouteSync.sync(home, api: api)
    #expect(home.files["gpx-huy"] == office.files["gpx-huy"] && home.routeStamps["gpx-huy"] == 3000)
    try await RouteSync.sync(office, api: api)
    #expect(office.files.keys.sorted() == ["gpx-huy"])
    // Nothing left to do once both agree.
    #expect(try await RouteSync.sync(home, api: api) == RouteSync.Plan())
    #expect(try await RouteSync.sync(office, api: api) == RouteSync.Plan())
  }

  @Test func theNewerSideWinsEachRoute() {
    let remote = [RouteSync.Entry(id: "a", name: "A", updatedAt: 10, deleted: false),
                  RouteSync.Entry(id: "b", name: "B", updatedAt: 10, deleted: true),
                  RouteSync.Entry(id: "c", name: "C", updatedAt: 10, deleted: false),
                  RouteSync.Entry(id: "d", name: "D", updatedAt: 10, deleted: false)]
    let plan = RouteSync.plan(local: ["a": 20, "b": 5, "e": 1], tombstones: ["c": 30, "d": 5], remote: remote)
    // a is newer here, b was deleted there since, c deleted here since, d deleted here before it changed there.
    #expect(plan.upload == ["a", "e"] && plan.drop == ["b"] && plan.deleteRemote == ["c"] && plan.download == ["d"])
  }
}

/// One Mac's routes in memory.
@MainActor
final class FakeMac: RouteSyncStore {
  var files: [String: Data] = [:]
  var routeStamps: [String: Double] = [:]
  var routeTombstones: [String: Double] = [:]

  func add(_ id: String, at stamp: Double, body: String? = nil) {
    files[id] = try? JSONEncoder().encode(["id": id, "body": body ?? id])
    routeStamps[id] = stamp
    routeTombstones[id] = nil
  }

  func delete(_ id: String, at stamp: Double) {
    files[id] = nil
    routeStamps[id] = nil
    routeTombstones[id] = stamp
  }

  func routeFile(id: String) -> Data? { files[id] }

  func takeRoute(_ json: Data, stamp: Double) async {
    guard let id = (try? JSONDecoder().decode([String: String].self, from: json))?["id"] else { return }
    files[id] = json
    routeStamps[id] = stamp
  }

  func dropRoute(id: String, stamp: Double) {
    files[id] = nil
    routeStamps[id] = nil
  }
}

/// The Worker's `/api/routes` in memory, last write wins as it does.
final class FakeRouteWorker: HTTPTransport {
  private let state = Mutex<(entries: [String: RouteSync.Entry], files: [String: Data])>(([:], [:]))

  var api: ZephyrAPI { ZephyrAPI(baseURL: URL(string: "https://zephyr.test/")!, transport: self, token: { "token" }) }

  func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    let url = try #require(request.url), parts = url.pathComponents
    let stamp = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "updatedAt" }
      .flatMap { Double($0.value ?? "") } ?? 0
    let body: Data? = state.withLock { s in
      switch (request.httpMethod, parts.count) {
      case ("GET", 3): return try? JSONEncoder().encode(["routes": s.entries.values.sorted { $0.updatedAt < $1.updatedAt }])
      case ("GET", 4): return s.files[parts[3]]
      case ("PUT", 4), ("DELETE", 4):
        let id = parts[3], newer = stamp > (s.entries[id]?.updatedAt ?? 0)
        if newer {
          let deleted = request.httpMethod == "DELETE"
          s.entries[id] = RouteSync.Entry(id: id, name: id, updatedAt: stamp, deleted: deleted)
          s.files[id] = deleted ? nil : request.httpBody
        }
        return try? JSONEncoder().encode(["accepted": newer])
      default: return nil
      }
    }
    return (body ?? Data(), HTTPURLResponse(url: url, statusCode: body == nil ? 404 : 200, httpVersion: nil, headerFields: nil)!)
  }
}
