import Foundation
import Testing
@testable import ZephyrKit

/// What the app rides of imports and the route builder, as Swift runs it, frozen for the ride engine before the Swift
/// goes (`ride-engine/crates/world/tests/parity/rides.rs`): imported islands moored and ridden, free rides grown turn by
/// turn, the tiles a build downloads and caches, and the route builder's edits.
@Suite(.serialized)
struct ImportRidesGoldenTests {
  static func route(_ route: Route) -> [String: Any] {
    let climb = { (c: Climb) -> [Double] in [c.startM, c.lengthM, c.averageGrade, c.maxGrade] }
    return ["id": route.id, "name": route.name, "style": route.style.rawValue, "isLoop": route.isLoop,
            "count": route.points.count, "lengthM": route.lengthM, "gainM": route.gainM,
            "climbs": route.climbs.map(climb), "steady": route.steadySections.map(climb),
            "traversals": route.traversals.map { [$0.road, $0.forward ? 1 : 0] },
            "surfaces": route.surfaces.map(WorldGolden.stretch),
            "segments": route.segments.map { ["id": $0.segment.id, "startM": $0.startM, "endM": $0.endM] },
            "junctionsM": route.junctionsM, "turnaroundsM": route.turnaroundsM,
            "roomRight": route.roomRight.indices.filter { $0 % 50 == 0 }.map { Double(route.roomRight[$0]) },
            "roomLeft": route.roomLeft.indices.filter { $0 % 50 == 0 }.map { Double(route.roomLeft[$0]) },
            "points": route.points.indices.filter { $0 % 20 == 0 }.map { i in
              let p = route.points[i]
              return [p.distanceM, p.x, p.y, p.elevationM, p.grade, p.heading]
            }]
  }

  /// The three GPX files and the drawn loop moored off Aeolia in that order, their islands and their routes.
  @Test func rides() async throws {
    var climbs: [ClimbData] = []
    for name in ImportGoldenTests.tracks { climbs.append(try await ImportFixtures.build(name).climb) }
    let drawn = try ImportFixtures.drawn("builder-loop")
    climbs.append(try await ImportFixtures.builder().build(drawn.track(name: ""), name: "Drawn", plan: drawn.plan(name: "Huy")).climb)
    let world = WorldMap(imported: climbs)
    let islands: [[String: Any]] = world.islands.filter(\.climb.isImported).map { i in
      ["id": i.id, "name": i.climb.name, "isLoop": i.climb.isLoop, "foot": [i.footX, i.footY], "shift": i.elevationShift,
       "bounds": [i.minX, i.minY, i.maxX, i.maxY], "footJunction": i.footJunction, "topJunction": i.topJunction]
    }
    let routes = ImportedRoutes.all(in: world)
    #expect(routes.count == climbs.count)
    try WorldGolden.check("import-rides", ["islands": islands, "routes": routes.map(Self.route),
                                           "ids": climbs.map(\.id)])
  }

  /// Free rides from Market Square and from a remembered spot, grown at each junction by a fixed run of turns.
  @Test func freeRides() throws {
    let world = WorldGolden.map
    let turns: [Turn] = [.left, .right, .straight, .right, .left, .left, .straight, .right, .right, .left, .straight, .left]
    func ride(from spot: FreeRideSpot) -> [String: Any] {
      var (ride, startM) = spot.freeRide(world: world)
      var growths: [[String: Any]] = [], k = 0
      ride.turn = turns[0]
      for d in stride(from: startM, through: startM + 25_000, by: 50) {
        if ride.extendIfNeeded(at: d, world: world) {
          k += 1
          ride.turn = turns[k % turns.count]
          let next = ride.nextJunction(world: world)
          growths.append(["at": d, "traversals": ride.traversals.map { [$0.road, $0.forward ? 1 : 0] },
                          "lengthM": ride.route.lengthM, "junctionsM": ride.route.junctionsM,
                          "next": next.map { [$0.id, $0.name] as [Any] } ?? NSNull(),
                          "toJunction": ride.metresToJunction(from: d)])
        }
      }
      let spots = stride(from: startM, to: ride.route.lengthM, by: 1_337).map { d -> [Any] in
        let s = ride.spot(at: d)
        return [d, s.traversal.road, s.traversal.forward ? 1 : 0, s.metres]
      }
      let resumed = FreeRide(traversals: ride.traversals, world: world)
      #expect(resumed.route.lengthM == ride.route.lengthM)
      let turnRoad = Array(world.samples(world.next(after: ride.traversals.last!, turn: .left)).prefix(60))
      return ["start": [spot.traversal.road, spot.traversal.forward ? 1 : 0, spot.metres], "startM": startM,
              "road": spot.roadName(world: world) ?? NSNull(), "growths": growths, "spots": spots,
              "route": Self.route(ride.route), "turnRoad": turnRoad.map { [$0.x, $0.y, $0.elevationM] }]
    }
    let market = FreeRideSpot.marketSquare(world: world)
    let canal = FreeRideSpot(traversal: Traversal(road: 7, forward: false), metres: 99_999)
    let mid = FreeRideSpot(traversal: Traversal(road: 30, forward: true), metres: 120)
    try WorldGolden.check("free-rides", ["market": ride(from: market), "far": ride(from: canal), "mid": ride(from: mid),
                                         "fresh": Self.route(FreeRide(start: market.traversal, world: world).route)])
  }

  /// The downloads a cold build makes into an empty cache, what the cache keeps, and what a warm build asks again.
  @Test func fetches() async throws {
    let cache = FileManager.default.temporaryDirectory.appendingPathComponent("zephyr-fetches-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: cache) }
    var out: [String: Any] = [:]
    for name in ImportGoldenTests.tracks {
      try? FileManager.default.removeItem(at: cache)
      let cold = FixtureTransport(), warm = FixtureTransport()
      let a = try await ImportFixtures.builder(cold, cache: cache).build(ImportFixtures.gpx(name), name: name)
      let kept = try ImportGoldenTests.files(in: cache).map { path -> [Any] in
        [path, (try? Data(contentsOf: cache.appendingPathComponent(path)).count) ?? -1]
      }
      let b = try await ImportFixtures.builder(warm, cache: cache).build(ImportFixtures.gpx(name), name: name)
      #expect(a.json == b.json)
      out[name] = ["cold": cold.requests.map(\.absoluteString).sorted(), "kept": kept,
                   "warm": warm.requests.map(\.absoluteString).sorted()]
    }
    try WorldGolden.check("import-fetches", out)
  }

  /// The route builder's edits as its model makes them, each followed by closing a loop that needs it.
  @Test func drawing() async throws {
    let router = RoadRouterTests.router()
    let p = RoadRouterTests.point
    var drawn = DrawnRoute(), states: [[String: Any]] = []
    func closeIfNeeded() async throws {
      guard drawn.needsClosing, let last = drawn.waypoints.last, let first = drawn.waypoints.first else { return }
      drawn.close(with: try await router.route(from: last, to: first))
    }
    func record(_ op: String) async throws {
      try await closeIfNeeded()
      states.append(["op": op, "waypoints": drawn.waypoints.map { [$0.lat, $0.lon] },
                     "legs": drawn.legs.map { [Double($0.points.count), $0.lengthM] },
                     "closing": drawn.closing.map { [Double($0.points.count), $0.lengthM] } ?? NSNull(),
                     "line": drawn.line.count, "lineLat": drawn.line.reduce(0) { $0 + $1.lat },
                     "drawnM": drawn.drawnM, "lapM": drawn.lapM, "canBuild": drawn.canBuild,
                     "needsClosing": drawn.needsClosing, "resampled": drawn.resampled.count,
                     "shape": drawn.shape.rawValue])
    }
    drawn.start(at: try await router.snap(p(8430, 5519, 0.4, 0.4)))
    try await record("start")
    for target in [p(8431, 5520, 0.6, 0.6), p(8431, 5519, 0.3, 0.8)] {
      drawn.add(try await router.route(from: drawn.waypoints.last!, to: target))
      try await record("add")
    }
    drawn.shape = .loop
    try await record("loop")
    do {
      let w = drawn.waypoints, to = p(8431, 5520, 0.3, 0.3)
      let arriving = try await router.route(from: w[0], to: to)
      let leaving = try await router.route(from: arriving.points.last!, to: w[2])
      drawn.move(1, to: arriving.points.last!, arriving: arriving, leaving: leaving)
      try await record("move")
    }
    do {
      let w = drawn.waypoints
      let arriving = try await router.route(from: w[2], to: p(8430, 5520, 0.5, 0.3))
      let leaving = try await router.route(from: arriving.points.last!, to: w[0])
      drawn.insert(at: 3, arriving: arriving, leaving: leaving)
      try await record("insert-closing")
    }
    do {
      let w = drawn.waypoints
      drawn.remove(1, joining: try await router.route(from: w[0], to: w[2]))
      try await record("remove")
    }
    do {
      let w = drawn.waypoints, to = p(8430, 5519, 0.7, 0.7)
      let snapped = try await router.snap(to)
      let leaving = try await router.route(from: snapped, to: w[1])
      drawn.move(0, to: snapped, arriving: nil, leaving: leaving)
      try await record("move-first")
    }
    drawn.undo()
    try await record("undo")
    drawn.shape = .outAndBack
    try await record("out-and-back")
    let plan = drawn.plan(name: "  Huy  ")
    let track = drawn.track(name: "Huy")
    let heights = try await router.heights(drawn.resampled)
    let profile = drawn.profile(heights: heights)
    let tail: [String: Any] = [
      "plan": ["points": plan.points.map { [$0.lat, $0.lon] }, "shape": plan.shape.rawValue, "name": plan.name ?? NSNull() as Any],
      "track": ["name": track.name ?? NSNull(), "count": track.points.count, "lengthM": track.lengthM, "isLoop": track.isLoop],
      "heights": heights, "lapGainM": drawn.lapGainM(heights: heights),
      "profile": profile.map { ["lengthM": $0.lengthM, "gainM": $0.gainM, "count": $0.points.count, "isLoop": $0.isLoop] }
        ?? NSNull(),
    ]
    drawn.remove(drawn.waypoints.count - 1, joining: nil)
    try await record("remove-last")
    drawn.clear()
    try await record("clear")
    try WorldGolden.check("import-drawing", ["states": states, "end": tail])
  }
}
