import CoreGraphics
import Foundation
import Testing
@testable import Zephyr
import ZephyrKit

/// The route builder over ZephyrKit's recorded tiles round Huy, in a world of its own.
@MainActor
struct RouteBuilderTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zephyr-builder-\(UUID().uuidString)")

    private func store(_ transport: any HTTPTransport = RecordedTiles()) -> ImportedRouteStore {
        ImportedRouteStore(directory: folder.appendingPathComponent("Routes"), tileCache: nil, transport: transport, moor: { _ in },
                           routes: { ImportedRoutes.all(in: WorldMap(imported: $0)) })
    }

    /// A point inside one of the recorded zoom-14 tiles.
    static func point(_ x: Int, _ y: Int, u: Double, v: Double) -> RoadRouter.Point {
        let ll = MapTile(z: 14, x: x, y: y).latLon(u: u, v: v)
        return RoadRouter.Point(lat: ll.lat, lon: ll.lon)
    }

    static let points = [point(8430, 5519, u: 0.7, v: 0.7), point(8431, 5519, u: 0.3, v: 0.8), point(8431, 5520, u: 0.3, v: 0.3)]

    @Test func aDrawnRouteBuildsThroughTheImportAndKeepsItsName() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = store()
        let model = RouteBuilderModel(store: store, search: MockPlaceSearch())
        await model.plot(Self.points, shape: .outAndBack)
        #expect(model.drawn.waypoints.count == 3 && model.drawn.legs.count == 2)
        #expect(model.errorMessage == nil && model.profile != nil && model.canBuild)
        #expect(try #require(model.lapGainM) > 0)
        #expect(abs(model.lapM - model.drawn.drawnM * 2) < 1)
        model.setName("Huy hills")
        let route = try #require(await store.build(model.track, name: "Drawn route"))
        #expect(route.name == "Huy hills" && store.routes.map(\.id) == [route.id])
        // Unnamed, it takes the builder's name; the same line rebuilds in place.
        model.setName(" ")
        #expect(await store.build(model.track, name: "Drawn route")?.name == "Drawn route")
        #expect(store.routes.count == 1)
    }

    @Test func aPointThatCantBeRoutedSaysWhyAndAddsNothing() async {
        let model = RouteBuilderModel(store: store(), search: MockPlaceSearch())
        await model.plot([RoadRouter.Point(lat: 50.2, lon: 5.6)], shape: .outAndBack)
        #expect(model.errorMessage == RouteBuildError.noRoad.errorDescription && model.drawn.isEmpty && !model.canBuild)
        let offline = RouteBuilderModel(store: store(OfflineTransport()), search: MockPlaceSearch())
        await offline.plot([Self.points[0]], shape: .outAndBack)
        #expect(offline.errorMessage == IslandBuildError.offline.errorDescription && offline.drawn.isEmpty)
    }

    @Test func aLoopRoutesBackToItsStart() async {
        let model = RouteBuilderModel(store: store(), search: MockPlaceSearch())
        await model.plot(Self.points, shape: .loop)
        #expect(model.drawn.closing != nil && model.drawn.line.first == model.drawn.line.last && model.canBuild)
        #expect(abs(model.lapM - model.drawn.drawnM) < 1)
    }

    @Test func searchMovesTheMapToThePlace() async {
        let model = RouteBuilderModel(store: store(), search: MockPlaceSearch())
        await model.find("Huy")
        let huy = MockPlaceSearch.places["huy"]!, size = CGSize(width: 800, height: 600)
        let middle = model.camera.location(at: CGPoint(x: 400, y: 300), in: size)
        #expect(abs(middle.lat - huy.lat) < 1e-6 && abs(middle.lon - huy.lon) < 1e-6 && model.searchMessage == nil)
        await model.find("Atlantis")
        #expect(model.searchMessage == "Couldn't find Atlantis.")
    }

    @Test func theLaunchFlagReadsItsPointsAndOptions() throws {
        let launch = try #require(RouteBuilderLaunch("50.5186,5.24; 50.505,5.21;loop;build"))
        #expect(launch.points == [RoadRouter.Point(lat: 50.5186, lon: 5.24), RoadRouter.Point(lat: 50.505, lon: 5.21)])
        #expect(launch.shape == .loop && launch.build)
        let plain = try #require(RouteBuilderLaunch("50.5,5.2"))
        #expect(plain.shape == .outAndBack && !plain.build)
        #expect(RouteBuilderLaunch("loop") == nil)
    }

    @Test func theMapsCameraFindsPointsAndTilesAndFramesARoute() throws {
        let size = CGSize(width: 900, height: 600)
        var camera = MapCamera(lat: 50.5, lon: 5.2, zoom: 13.4)
        let p = RoadRouter.Point(lat: 50.51, lon: 5.23), back = camera.location(at: camera.point(p, in: size), in: size)
        #expect(abs(back.lat - p.lat) < 1e-9 && abs(back.lon - p.lon) < 1e-9)
        // The tiles cover the view, nearest the middle first, and lie where the camera puts them.
        let tiles = camera.tiles(in: size)
        #expect(tiles.allSatisfy { $0.z == 13 } && camera.rect(of: tiles[0], in: size).contains(CGPoint(x: 450, y: 300)))
        // Zooming round a point keeps it under the pointer.
        let anchor = CGPoint(x: 200, y: 150), under = camera.location(at: anchor, in: size)
        camera.zoom(by: 1.5, from: camera, around: anchor, in: size)
        let still = camera.location(at: anchor, in: size)
        #expect(abs(still.lat - under.lat) < 1e-9 && abs(still.lon - under.lon) < 1e-9)
        let fitted = try #require(MapCamera.fitting(Self.points, in: size))
        #expect(Self.points.allSatisfy { CGRect(origin: .zero, size: size).contains(fitted.point($0, in: size)) })
    }
}
