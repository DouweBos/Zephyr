import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

private struct CatalogTransport: HTTPTransport {
    let body: Data?
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        guard let body else { throw URLError(.notConnectedToInternet) }
        let headers = ["ETag": "\"v1\""]
        return (body, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: headers)!)
    }
}

@MainActor
struct CatalogTests {
    private func api(_ body: Data?) -> ZephyrAPI {
        ZephyrAPI(baseURL: URL(string: "https://zephyr.test")!, transport: CatalogTransport(body: body)) { nil }
    }

    @Test func fetchedCatalogIsCachedAndAnnounced() async throws {
        let catalog = try #require(MockCatalog.catalog)
        let cache = FileManager.default.temporaryDirectory.appendingPathComponent("catalog-\(UUID()).json")
        let store = CatalogStore(api: api(try catalog.encoded()), cacheURL: cache)
        var announced = false
        store.onChange = { announced = true }
        await store.refresh()
        #expect(store.phase == .ready && announced)
        #expect(try WorkoutCatalog.decode(Data(contentsOf: cache)).workouts.count == catalog.workouts.count)
    }

    @Test func offlineWithACopyStaysReady() async throws {
        let store = CatalogStore(api: api(nil), cacheURL: nil, cached: MockCatalog.catalog)
        await store.refresh()
        #expect(store.phase == .ready && WorkoutLibrary.isLoaded)
    }
}
