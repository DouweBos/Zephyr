import CoreGraphics
import Foundation
import Testing
@testable import Zephyr
import ZephyrKit

/// The route builder over the recorded tiles round Huy, routed and built by the ride engine, in a world of its own.
@MainActor
struct RouteBuilderTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zephyr-builder-\(UUID().uuidString)")

    private func store(_ transport: any HTTPTransport = RecordedTiles()) -> ImportedRouteStore {
        ImportedRouteStore(directory: folder.appendingPathComponent("Routes"), tileCache: nil, transport: transport, moor: { _ in })
    }

    /// A point inside one of the recorded zoom-14 tiles.
    static func point(_ x: Int, _ y: Int, u: Double, v: Double) -> GeoPoint {
        let ll = MapTile(z: 14, x: x, y: y).latLon(u: u, v: v)
        return GeoPoint(lat: ll.lat, lon: ll.lon)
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
        #expect(abs(model.lapM - Self.length([model.drawn.line]) * 2) < 0.01 * model.lapM)
        model.setName("Huy hills")
        let route = try #require(await store.build(model))
        #expect(route.name == "Huy hills" && store.routes.map(\.id) == [route.id])
        // Unnamed, it's named after the town it starts from; the same line rebuilds in place.
        model.setName(" ")
        #expect(await store.build(model)?.name == "Huy")
        #expect(store.routes.count == 1)
    }

    @Test func aPointThatCantBeRoutedSaysWhyAndAddsNothing() async {
        let model = RouteBuilderModel(store: store(), search: MockPlaceSearch())
        await model.plot([GeoPoint(lat: 50.2, lon: 5.6)], shape: .outAndBack)
        #expect(model.errorMessage?.hasPrefix("There's no road Zephyr can ride near there") == true && model.drawn.isEmpty && !model.canBuild)
        let offline = RouteBuilderModel(store: store(OfflineTransport()), search: MockPlaceSearch())
        await offline.plot([Self.points[0]], shape: .outAndBack)
        #expect(offline.errorMessage?.hasPrefix("Couldn't download the map") == true && offline.drawn.isEmpty)
    }

    @Test func aLoopRoutesBackToItsStart() async {
        let model = RouteBuilderModel(store: store(), search: MockPlaceSearch())
        await model.plot(Self.points, shape: .loop)
        #expect(model.drawn.closing != nil && model.drawn.line.first == model.drawn.line.last && model.canBuild)
        #expect(abs(model.lapM - Self.length([model.drawn.line])) < 0.01 * model.lapM)
    }

    /// Legs join up: each leg runs from its point to the next, within the router's snapping.
    private func joined(_ drawn: DrawnState) -> Bool {
        drawn.legs.indices.allSatisfy { k in
            Self.metres(drawn.legs[k][drawn.legs[k].count - 1], drawn.waypoints[k + 1]) < 2
                && Self.metres(drawn.legs[k][0], drawn.waypoints[k]) < 2
        }
    }

    /// Ground distance, flat over the few kilometres a test spans.
    static func metres(_ a: GeoPoint, _ b: GeoPoint) -> Double {
        let r = 6_371_000.0, k = Double.pi / 180
        return hypot((b.lon - a.lon) * k * cos(a.lat * k), (b.lat - a.lat) * k) * r
    }

    static func length(_ legs: [[GeoPoint]]) -> Double {
        legs.reduce(0) { sum, leg in sum + zip(leg, leg.dropFirst()).reduce(0) { $0 + metres($1.0, $1.1) } }
    }

    @Test func draggingAPointMovesItOntoTheRoadThereAndRoutesItsLegsAgain() async {
        let model = RouteBuilderModel(store: store(), search: MockPlaceSearch())
        let size = CGSize(width: 900, height: 700)
        await model.plot(Self.points, shape: .outAndBack)
        model.frame(in: size)
        let before = model.drawn
        // The second point is found under a click on it, and dragged elsewhere it moves there along the roads.
        #expect(model.waypoint(at: model.camera.point(before.waypoints[1], in: size), in: size) == 1)
        model.move(1, to: Self.point(8431, 5519, u: 0.6, v: 0.5))
        await model.settle()
        #expect(model.errorMessage == nil && model.drawn.waypoints.count == 3 && model.selected == 1)
        #expect(Self.metres(model.drawn.waypoints[1], before.waypoints[1]) > 200)
        #expect(model.drawn.waypoints[0] == before.waypoints[0] && model.drawn.waypoints[2] == before.waypoints[2])
        #expect(joined(model.drawn) && model.drawn.lapM != before.lapM && model.profile != nil)
    }

    @Test func clickingTheLineInsertsAPointThere() async throws {
        let model = RouteBuilderModel(store: store(), search: MockPlaceSearch())
        let size = CGSize(width: 900, height: 700)
        await model.plot(Array(Self.points.prefix(2)), shape: .outAndBack)
        model.frame(in: size)
        let leg = model.drawn.legs[0], middle = leg[leg.count / 2]
        let click = model.camera.point(middle, in: size)
        #expect(model.waypoint(at: click, in: size) == nil)
        let hit = try #require(model.leg(at: click, in: size))
        #expect(hit == 0)
        model.insert(model.camera.location(at: click, in: size), onLeg: hit)
        await model.settle()
        #expect(model.drawn.waypoints.count == 3 && model.drawn.legs.count == 2 && model.selected == 1)
        #expect(Self.metres(model.drawn.waypoints[1], middle) < 30 && joined(model.drawn))
    }

    @Test func draggingTheLinePullsANewPointOutOfIt() async throws {
        let model = RouteBuilderModel(store: store(), search: MockPlaceSearch())
        let size = CGSize(width: 900, height: 700)
        await model.plot(Array(Self.points.prefix(2)), shape: .outAndBack)
        model.frame(in: size)
        let leg = model.drawn.legs[0], middle = model.camera.point(leg[leg.count / 2], in: size)
        // A drag from the line takes hold of it, from a point the point, from anywhere else the map.
        #expect(model.hold(at: middle, in: size) == .line(0))
        #expect(model.hold(at: model.camera.point(model.drawn.waypoints[1], in: size), in: size) == .point(1))
        #expect(model.hold(at: CGPoint(x: 2, y: 2), in: size) == .map)
        let drop = Self.point(8431, 5519, u: 0.6, v: 0.5)
        model.pullLine(0, to: drop)
        await model.settle()
        // Let go off the line, a new point pulls out to the road there, reached and left along the roads.
        #expect(model.errorMessage == nil && model.drawn.waypoints.count == 3 && model.selected == 1)
        #expect(Self.metres(model.drawn.waypoints[1], drop) < 60)
        #expect(leg.allSatisfy { Self.metres($0, model.drawn.waypoints[1]) > 100 })
        #expect(joined(model.drawn))
    }

    @Test func removingAPointJoinsItsNeighboursAlongTheRoads() async {
        let model = RouteBuilderModel(store: store(), search: MockPlaceSearch())
        await model.plot(Self.points, shape: .loop)
        let first = model.drawn.waypoints[0], last = model.drawn.waypoints[2]
        model.select(1)
        model.removeSelected()
        await model.settle()
        #expect(model.drawn.waypoints == [first, last] && model.drawn.legs.count == 1 && joined(model.drawn))
        // A loop still closes once its points change.
        #expect(model.drawn.closing != nil && model.selected == nil && model.canBuild)
    }

    @Test func editRouteReopensTheBuilderOnItsPointsAndReplacesTheRoute() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = store()
        let drawing = RouteBuilderModel(store: store, search: MockPlaceSearch())
        await drawing.plot(Self.points, shape: .loop)
        drawing.setName("Huy hills")
        let route = try #require(await store.build(drawing))
        let plan = try #require(store.climb(for: route)?.plan)
        #expect(plan.shape == .loop && plan.name == "Huy hills" && plan.points.count == 3)
        // Reopened, the builder routes the same points again under the same name and shape.
        let editing = RouteBuilderModel(store: store, search: MockPlaceSearch(), editing: route, plan: plan)
        await editing.reopen(in: CGSize(width: 900, height: 700))
        #expect(editing.editing == route.id && editing.name == "Huy hills" && editing.drawn.shape == .loop)
        #expect(zip(editing.drawn.waypoints, drawing.drawn.waypoints).allSatisfy { Self.metres($0, $1) < 2 })
        #expect(abs(editing.lapM - drawing.lapM) < 20)
        // Edited and built, it takes the old route's place.
        editing.remove(1)
        await editing.settle()
        let edited = try #require(await store.build(editing, replacing: editing.editing))
        #expect(edited.id != route.id && store.routes.map(\.id) == [edited.id] && edited.name == "Huy hills")
        #expect(store.climb(for: edited)?.plan?.points.count == 2)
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
        #expect(launch.points == [GeoPoint(lat: 50.5186, lon: 5.24), GeoPoint(lat: 50.505, lon: 5.21)])
        #expect(launch.shape == .loop && launch.build)
        let plain = try #require(RouteBuilderLaunch("50.5,5.2"))
        #expect(plain.shape == .outAndBack && !plain.build)
        #expect(RouteBuilderLaunch("loop") == nil)
    }

    @Test func theMapsCameraFindsPointsAndTilesAndFramesARoute() throws {
        let size = CGSize(width: 900, height: 600)
        var camera = MapCamera(lat: 50.5, lon: 5.2, zoom: 13.4)
        let p = GeoPoint(lat: 50.51, lon: 5.23), back = camera.location(at: camera.point(p, in: size), in: size)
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
