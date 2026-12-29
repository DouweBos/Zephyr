import Foundation
import Synchronization
import Testing
@testable import ZephyrKit

/// The route builder's routing over the recorded tiles round Huy: four zoom-14 tiles meeting at one corner.
struct RoadRouterTests {
  static let tiles = [(8430, 5519), (8431, 5519), (8430, 5520), (8431, 5520)]
  /// Where the four tiles meet.
  static let corner = MapTile(z: 14, x: 8431, y: 5520).latLon(u: 0, v: 0)

  static func point(_ x: Int, _ y: Int, u: Double, v: Double) -> RoadRouter.Point {
    let ll = MapTile(z: 14, x: x, y: y).latLon(u: u, v: v)
    return RoadRouter.Point(lat: ll.lat, lon: ll.lon)
  }

  static func lines() throws -> [RoadLine] {
    try tiles.flatMap { x, y in
      let data = try Data(contentsOf: ImportFixtures.folder.appendingPathComponent("tiles/openfreemap/14/\(x)/\(y).pbf"))
      return RoadLine.lines(in: MapTile(z: 14, x: x, y: y), try VectorTile(data, layers: ["transportation"]))
    }
  }

  static func router(_ transport: any HTTPTransport = FixtureTransport()) -> RoadRouter {
    RoadRouter(source: MapTileSource(transport: transport))
  }

  @Test func roadsJoinAcrossTileEdgesWithinTwoMetres() throws {
    let frame = GeoFrame(lat: Self.corner.lat, lon: Self.corner.lon), lines = try Self.lines()
    func borderEnds(_ graph: RoadGraph) -> Int {
      graph.deadEnds.filter { n in
        let p = graph.point(n)
        return (abs(p.x) < 1 || abs(p.y) < 1) && abs(p.x) < 1500 && abs(p.y) < 1500
      }.count
    }
    // Cut exactly at the tiles' edges, a road's two halves end within the tiles' grid rounding of each other.
    #expect(borderEnds(RoadGraph(frame: frame, lines: lines, joinM: 0, sideJoinM: 0)) > 40)
    #expect(borderEnds(RoadGraph(frame: frame, lines: lines, joinM: 0.5, sideJoinM: 0)) <= 1)
    #expect(borderEnds(RoadGraph(frame: frame, lines: lines)) <= 1)
    // Roads ending against another's side join it there.
    let plain = RoadGraph(frame: frame, lines: lines, sideJoinM: 0), joined = RoadGraph(frame: frame, lines: lines)
    #expect(joined.deadEnds.count < plain.deadEnds.count * 3 / 4)
  }

  @Test func theRouteFollowsTheMappedRoadsAcrossTiles() async throws {
    let a = Self.point(8430, 5519, u: 0.4, v: 0.4), b = Self.point(8431, 5520, u: 0.6, v: 0.6)
    let leg = try await Self.router().route(from: a, to: b)
    let frame = GeoFrame(lat: Self.corner.lat, lon: Self.corner.lon)
    let graph = RoadGraph(frame: frame, lines: try Self.lines())
    let straight = hypot(frame.xy(lat: b.lat, lon: b.lon).x - frame.xy(lat: a.lat, lon: a.lon).x,
                         frame.xy(lat: b.lat, lon: b.lon).y - frame.xy(lat: a.lat, lon: a.lon).y)
    #expect(leg.lengthM > straight && leg.lengthM < straight * 2)
    // Every point is on a mapped road, and the route crosses both tile edges.
    var copy = graph
    for p in leg.points {
      let xy = frame.xy(lat: p.lat, lon: p.lon)
      #expect(copy.attach(x: xy.x, y: xy.y, within: 1.5) != nil)
    }
    let xs = leg.points.map { frame.xy(lat: $0.lat, lon: $0.lon) }
    #expect(xs.contains { $0.x < 0 } && xs.contains { $0.x > 0 } && xs.contains { $0.y < 0 } && xs.contains { $0.y > 0 })
  }

  @Test func quietRoadsArePreferredAndMotorwaysAndFootpathsAreNotRidden() {
    let frame = GeoFrame(lat: 50, lon: 5)
    func line(_ points: [(Double, Double)], _ tags: [String: String]) -> RoadLine? {
      let feature = VectorTile.Feature(kind: .line, tags: tags.mapValues { .string($0) }, geometry: [])
      return RoadCost.factor(feature).map { factor in
        RoadLine(points: points.map { frame.latLon(x: $0.0, y: $0.1) }, factor: factor)
      }
    }
    #expect(line([(0, 0), (1, 0)], ["class": "motorway"]) == nil)
    #expect(line([(0, 0), (1, 0)], ["class": "path", "subclass": "footway"]) == nil)
    #expect(line([(0, 0), (1, 0)], ["class": "minor", "bicycle": "no"]) == nil)
    #expect(line([(0, 0), (1, 0)], ["class": "path", "subclass": "cycleway"]) != nil)
    // A main road straight across, and a lane 8% longer round the side: the lane is ridden.
    let roads = [line([(0, 0), (1000, 0)], ["class": "primary"]), line([(0, 0), (500, 200), (1000, 0)], ["class": "minor"])]
    var graph = RoadGraph(frame: frame, lines: roads.compactMap { $0 })
    let from = graph.attach(x: 0, y: 0, within: 5)!, to = graph.attach(x: 1000, y: 0, within: 5)!
    let path = graph.path(from: from, to: to)!.map(graph.point)
    #expect(path.contains { abs($0.x - 500) < 1 && abs($0.y - 200) < 1 })
    // A motorway shortcut isn't there to take: the trunk road round is.
    let motorway = [line([(0, 0), (1000, 0)], ["class": "motorway"]), line([(0, 0), (500, 900), (1000, 0)], ["class": "trunk"])]
    var round = RoadGraph(frame: frame, lines: motorway.compactMap { $0 })
    let a = round.attach(x: 0, y: 0, within: 5)!, b = round.attach(x: 1000, y: 0, within: 5)!
    #expect(round.path(from: a, to: b)!.map(round.point).contains { abs($0.y - 900) < 1 })
  }

  @Test func aClickedPointMovesOntoTheNearestRoad() async throws {
    let router = Self.router()
    let click = Self.point(8430, 5520, u: 0.5, v: 0.3)
    let snapped = try await router.snap(click)
    let frame = GeoFrame(lat: click.lat, lon: click.lon), q = frame.xy(lat: snapped.lat, lon: snapped.lon)
    #expect(hypot(q.x, q.y) < RoadRouter.snapM)
    var graph = RoadGraph(frame: frame, lines: try Self.lines())
    #expect(graph.attach(x: q.x, y: q.y, within: 1) != nil)
    // Off the recorded map there's no road at all.
    await #expect(throws: RouteBuildError.noRoad) { try await router.snap(RoadRouter.Point(lat: 50.2, lon: 5.6)) }
  }

  @Test func pointsTooFarApartAskForOneInBetween() async throws {
    let transport = FixtureTransport()
    let a = Self.point(8430, 5519, u: 0.4, v: 0.4)
    await #expect(throws: RouteBuildError.tooFar) {
      try await Self.router(transport).route(from: a, to: RoadRouter.Point(lat: a.lat + 0.6, lon: a.lon + 0.6))
    }
    #expect(transport.requests.isEmpty)
  }

  @Test func downloadsStayWithinFourAtATimeAndTheSessionsTileLimit() async throws {
    let transport = CountingTransport()
    let router = Self.router(transport)
    _ = try await router.route(from: Self.point(8430, 5519, u: 0.4, v: 0.4), to: Self.point(8431, 5520, u: 0.6, v: 0.6))
    #expect(transport.peak <= MapTileSource.parallel && transport.peak > 1)
    #expect(transport.agents == [MapTileSource.userAgent])
    // The map and the routing share one budget: past OpenFreeMap's limit, nothing more is fetched.
    let quick = Self.router()
    _ = try await quick.route(from: Self.point(8430, 5519, u: 0.4, v: 0.4), to: Self.point(8431, 5520, u: 0.6, v: 0.6))
    let used = await quick.tilesUsed
    #expect(used > 4)
    for x in 0..<(MapTileSource.maxTiles - used) { _ = try await quick.mapTile(MapTile(z: 14, x: x, y: 0)) }
    await #expect(throws: RouteBuildError.tooManyTiles) { try await quick.mapTile(MapTile(z: 14, x: 9999, y: 1)) }
    #expect(await quick.tilesUsed == MapTileSource.maxTiles)
  }

  @Test func theOpenSetPopsCheapestFirst() {
    var heap = BinaryHeap<Int>()
    for v in [5, 3, 9, 1, 7, 3, 0, 8] { heap.push(v, priority: Double(v)) }
    var out: [Int] = []
    while let next = heap.pop() { out.append(next.element) }
    #expect(out == [0, 1, 3, 3, 5, 7, 8, 9])
  }

  @Test func undoClearAndTheLoopShapeTheDrawnLine() {
    let p = (0..<4).map { RoadRouter.Point(lat: 50, lon: 5 + Double($0) * 0.01) }
    func leg(_ a: Int, _ b: Int) -> RoadRouter.Leg { RoadRouter.Leg(points: [p[a], p[b]], lengthM: 700) }
    var route = DrawnRoute()
    route.start(at: p[0])
    route.add(leg(0, 1))
    route.add(leg(1, 2))
    #expect(route.line == [p[0], p[1], p[2]] && route.drawnM == 1400 && route.lapM == 2800)
    route.shape = .loop
    #expect(route.needsClosing && !route.canBuild)
    route.close(with: leg(2, 0))
    #expect(route.line == [p[0], p[1], p[2], p[0]] && route.lapM == 2100 && route.canBuild)
    route.undo()
    #expect(route.waypoints == [p[0], p[1]] && route.needsClosing)
    route.clear()
    #expect(route.isEmpty && route.shape == .loop)
    route.start(at: p[3])
    #expect(route.waypoints == [p[3]] && route.shape == .loop)
    #expect(DrawnRoute().lapGainM(heights: [0, 10, 5]) == 15)
  }

  @Test func aDrawnRouteBuildsItsIslandThroughTheImportPath() async throws {
    let router = Self.router()
    var drawn = DrawnRoute()
    drawn.start(at: try await router.snap(Self.point(8430, 5519, u: 0.7, v: 0.7)))
    for (x, y, u, v) in [(8431, 5519, 0.3, 0.8), (8431, 5520, 0.3, 0.3)] {
      drawn.add(try await router.route(from: drawn.waypoints.last!, to: Self.point(x, y, u: u, v: v)))
    }
    let heights = try await router.heights(drawn.resampled)
    #expect(heights.count == drawn.resampled.count)
    #expect((50...300).contains(heights.min()!))
    let profile = try #require(drawn.profile(heights: heights))
    #expect(abs(profile.lengthM - drawn.drawnM) < 20)
    let out = try await ImportFixtures.builder().build(drawn.track(name: "Huy hills"), name: "Drawn")
    #expect(out.climb.name == "Huy hills" && out.climb.isImported && !out.climb.isLoop)
    drawn.shape = .loop
    drawn.close(with: try await router.route(from: drawn.waypoints.last!, to: drawn.waypoints[0]))
    let loop = try await ImportFixtures.builder().build(drawn.track(name: ""), name: "Drawn loop")
    #expect(loop.climb.isLoop && loop.climb.name == "Drawn loop")
  }
}

/// The recorded tiles, each answered after a pause, counting how many are in flight at once.
private final class CountingTransport: HTTPTransport {
  private let inner = FixtureTransport()
  private let state = Mutex<(now: Int, peak: Int, agents: Set<String>)>((0, 0, []))
  var peak: Int { state.withLock { $0.peak } }
  var agents: Set<String> { state.withLock { $0.agents } }

  func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    state.withLock {
      $0.now += 1
      $0.peak = max($0.peak, $0.now)
      $0.agents.insert(request.value(forHTTPHeaderField: "User-Agent") ?? "")
    }
    try await Task.sleep(for: .milliseconds(5))
    defer { state.withLock { $0.now -= 1 } }
    return try await inner.send(request)
  }
}
