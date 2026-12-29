import Foundation
import Synchronization
import Testing
@testable import Zephyr
import ZephyrKit

/// A route imported on one Mac reaches the rider's other Mac through the Worker, and goes from both when deleted.
@MainActor
struct RouteSyncAppTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zephyr-route-sync-\(UUID().uuidString)")

    private func mac(_ name: String) -> ImportedRouteStore {
        ImportedRouteStore(directory: folder.appendingPathComponent(name), tileCache: nil, transport: RecordedTiles(), moor: { _ in },
                           routes: { ImportedRoutes.all(in: WorldMap(imported: $0)) })
    }

    @Test func routesImportedOnOneMacSyncToTheOther() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let worker = RouteWorker(), api = ZephyrAPI(baseURL: URL(string: "https://zephyr.test/")!, transport: worker, token: { "t" })
        let home = mac("Home"), office = mac("Office")
        var changed = 0
        home.onChange = { changed += 1 }
        let route = try #require(await home.importGPX(from: ImportedRouteStoreTests.fixtures.appendingPathComponent("out-and-back.gpx")))
        #expect(changed == 1)
        try await RouteSync.sync(home, api: api)
        try await RouteSync.sync(office, api: api)
        await office.loading?.value
        // The office Mac rides the same island, kept on its disk too.
        #expect(office.routes.map(\.id) == [route.id] && office.routes.first?.name == "Mur de Huy")
        #expect(office.routeFile(id: route.id) == home.routeFile(id: route.id))
        #expect(mac("Office").routeStamps == home.routeStamps)
        // Deleted at home, it goes from the office.
        home.delete(route)
        try await RouteSync.sync(home, api: api)
        try await RouteSync.sync(office, api: api)
        await office.loading?.value
        #expect(office.routes.isEmpty && office.routeFile(id: route.id) == nil)
    }
}

/// The Worker's `/api/routes` in memory, last write wins as it does.
final class RouteWorker: HTTPTransport {
    private let state = Mutex<(entries: [String: RouteSync.Entry], files: [String: Data])>(([:], [:]))

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = try #require(request.url), parts = url.pathComponents
        let stamp = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "updatedAt" }
            .flatMap { Double($0.value ?? "") } ?? 0
        let body: Data? = state.withLock { s in
            switch (request.httpMethod, parts.count) {
            case ("GET", 3): return try? JSONEncoder().encode(["routes": s.entries.values.sorted { $0.updatedAt < $1.updatedAt }])
            case ("GET", 4): return s.files[parts[3]]
            case ("PUT", 4), ("DELETE", 4):
                let id = parts[3], newer = stamp > (s.entries[id]?.updatedAt ?? 0), deleted = request.httpMethod == "DELETE"
                if newer {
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
