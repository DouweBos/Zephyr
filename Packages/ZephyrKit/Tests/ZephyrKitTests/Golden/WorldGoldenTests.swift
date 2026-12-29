import Foundation
import Testing
@testable import ZephyrKit

/// Aeolia as Swift builds it, written as JSON for the Rust world crate's parity tests (spec/composites/ride-engine.md).
/// `ZEPHYR_WRITE_GOLDENS=1` rewrites `ride-engine/tests/golden/world/`; otherwise each test checks the committed file.
@Suite(.serialized)
struct WorldGoldenTests {
  @Test func noise() throws {
    var points: [[String: Any]] = []
    for i in 0..<60 {
      let x = Double(i) * 37.31 - 900.5, y = Double(i * i % 97) * 11.7 - 400.25
      points.append(["x": x, "y": y, "value": Noise.value(x / 50, y / 50, seed: UInt64(i % 4)),
                     "fbm": Noise.fbm(x / 400, y / 400, octaves: 1 + i % 6, seed: 7),
                     "ridged": Noise.ridged(x / 900, y / 900, octaves: 4, seed: 0xAE0_11B)])
    }
    var rng = SeededRandom(seed: 0xC0FFEE)
    var draws: [[String: Any]] = []
    for i in 0..<40 {
      draws.append(["u64": String(rng.next()), "half": Double.random(in: -3..<5, using: &rng),
                    "closed": Double.random(in: 0...1, using: &rng), "int": Int.random(in: -4..<(9 + i), using: &rng),
                    "intClosed": Int.random(in: 0...i, using: &rng), "bool": Bool.random(using: &rng)])
    }
    try WorldGolden.check("noise", ["points": points, "random": draws])
  }

  @Test func land() throws {
    let land = AeoliaLand.shared
    var points: [[String: Any]] = []
    for y in stride(from: -12_363.0, to: 12_500, by: 500) {
      for x in stride(from: -13_863.0, to: 13_500, by: 500) {
        let ground = land.ground(x: x, y: y)
        var p: [String: Any] = ["x": x, "y": y, "height": land.height(x: x, y: y), "ground": ground,
                                "inland": land.inland(x: x, y: y), "seaCliff": land.seaCliff(x: x, y: y),
                                "forest": land.forest(x: x, y: y, elevationM: ground),
                                "biomes": Biome.allCases.map { land.biome($0, x: x, y: y) }]
        p["water"] = land.waterLevel(x: x, y: y) ?? NSNull()
        points.append(p)
      }
    }
    try WorldGolden.check("land", ["points": points])
  }

  @Test func roads() throws {
    let map = WorldGolden.map
    let junctions = map.junctions.map { ["id": $0.id, "name": $0.name, "x": $0.x, "y": $0.y, "elevationM": $0.elevationM] }
    let roads: [[String: Any]] = map.roads.map { road in
      let picked = road.samples.indices.filter { $0 % 4 == 0 || $0 == road.samples.count - 1 }
      return ["id": road.id, "name": road.name, "from": road.from, "to": road.to, "class": road.roadClass.rawValue,
              "halfWidth": road.halfWidth, "reachM": road.reachM, "count": road.samples.count,
              "bridges": road.bridges.map { [$0.lowerBound, $0.upperBound] },
              "surfaces": road.surfaces.map(WorldGolden.stretch),
              "samples": picked.map { i in [Double(i), road.samples[i].x, road.samples[i].y, road.samples[i].elevationM] }]
    }
    let decks = map.decks.keys.sorted().map { ["road": $0, "kind": map.decks[$0]!.rawValue] as [String: Any] }
    try WorldGolden.check("roads", ["junctions": junctions, "roads": roads, "decks": decks])
  }

  @Test func world() throws {
    let map = WorldGolden.map
    var points: [(Double, Double)] = []
    for y in stride(from: -12_211.0, to: 12_500, by: 1_000) {
      for x in stride(from: -13_711.0, to: 13_500, by: 1_000) { points.append((x, y)) }
    }
    for road in map.roads {
      for i in stride(from: 7, to: road.samples.count - 1, by: 31) {
        let a = road.samples[i], b = road.samples[i + 1]
        let len = max(hypot(b.x - a.x, b.y - a.y), 1e-9), nx = -(b.y - a.y) / len, ny = (b.x - a.x) / len
        for offset in [0.0, 3.3, 7.9, 13.1, 24.7, 61.0] { points.append((a.x + nx * offset, a.y + ny * offset)) }
      }
    }
    let rows: [[String: Any]] = points.map { x, y in
      var p: [String: Any] = ["x": x, "y": y, "height": map.height(x: x, y: y), "terrain": map.terrain(x: x, y: y),
                              "ditch": map.roadsideDitch(x: x, y: y)]
      if let hit = map.nearestRoad(x: x, y: y) {
        p["road"] = ["distanceM": hit.distanceM, "elevationM": hit.elevationM, "side": hit.side, "heading": hit.heading,
                     "road": hit.road, "halfWidth": hit.halfWidth, "surface": Int(hit.surface.rawValue),
                     "bridge": hit.bridge, "alongM": hit.alongM] as [String: Any]
      }
      p["island"] = map.island(x: x, y: y)?.id ?? NSNull()
      return p
    }
    try WorldGolden.check("world", ["points": rows])
  }

  @Test func routes() throws {
    let routes: [[String: Any]] = RouteLibrary.all.map { route in
      let climb = { (c: Climb) -> [Double] in [c.startM, c.lengthM, c.averageGrade, c.maxGrade] }
      return ["id": route.id, "name": route.name, "style": route.style.rawValue, "isLoop": route.isLoop,
              "count": route.points.count, "lengthM": route.lengthM,
              "climbs": route.climbs.map(climb), "steady": route.steadySections.map(climb),
              "traversals": route.traversals.map { [$0.road, $0.forward ? 1 : 0] },
              "surfaces": route.surfaces.map(WorldGolden.stretch),
              "segments": route.segments.map { ["id": $0.segment.id, "startM": $0.startM, "endM": $0.endM] },
              "junctionsM": route.junctionsM,
              "points": route.points.indices.filter { $0 % 20 == 0 }.map { i in
                let p = route.points[i]
                return [p.distanceM, p.x, p.y, p.elevationM, p.grade, p.heading]
              }]
    }
    try WorldGolden.check("routes", ["routes": routes])
  }

  @Test func signs() throws {
    var boards: [String: Any] = [:], wind: [String: Any] = [:]
    for route in RouteLibrary.all {
      boards[route.id] = stride(from: 0.0, to: route.lengthM, by: 250).map { d -> Any in
        guard let k = route.climbKilometre(at: d) else { return NSNull() }
        return [k.startM, k.endM, Double(k.kmToGo), k.grade]
      }
      wind[route.id] = route.points.indices.filter { $0 % 50 == 0 }.map { i in
        SummitWind.extra(x: route.points[i].x, y: route.points[i].y, elevationM: route.points[i].elevationM, map: WorldGolden.map)
      }
    }
    try WorldGolden.check("signs", ["boards": boards, "wind": wind])
  }

  @Test func features() throws {
    let map = WorldGolden.map
    let segments: [[String: Any]] = map.segments.map {
      ["id": $0.id, "name": $0.name, "kind": $0.kind.rawValue, "road": $0.road, "startM": $0.startM, "endM": $0.endM,
       "gainM": $0.gainM, "averageGrade": $0.averageGrade, "surface": Int($0.surface.rawValue)]
    }
    let towns = Town.aeolia.map { ["junction": $0.junction, "kind": $0.kind.rawValue] }
    let landmarks: [[String: Any]] = LandmarkLayout.place(on: map).map {
      ["kind": $0.kind.rawValue, "name": $0.name, "x": $0.x, "y": $0.y, "heading": $0.heading, "spanM": $0.spanM,
       "metresToGo": $0.metresToGo, "grade": $0.grade]
    }
    let life = LifeLayout.place(on: map).map(WorldGolden.spot)
    var animals: [[String: Any]] = []
    for (x, y) in [(-2_000.0, 1_000.0), (3_000.0, -4_000.0), (-6_000.0, -2_000.0), (500.0, 5_000.0), (7_000.0, 2_000.0)] {
      animals.append(["minX": x, "minY": y, "size": 1_500.0,
                      "spots": LifeLayout.animals(minX: x, minY: y, size: 1_500, map: map).map(WorldGolden.spot)])
    }
    let islands: [[String: Any]] = map.islands.map { island in
      var heights: [Any] = []
      let sx = (island.maxX - island.minX) / 23, sy = (island.maxY - island.minY) / 23
      for j in 0...23 {
        for i in 0...23 {
          let x = island.minX + Double(i) * sx + 0.37, y = island.minY + Double(j) * sy + 0.61
          heights.append([x, y, island.height(x: x, y: y) ?? NSNull(), island.groundHeight(x: x, y: y) ?? NSNull(),
                          Int(island.cover(x: x, y: y).rawValue)])
        }
      }
      let road = island.road
      return ["id": island.id, "bridgehead": island.bridgehead, "bridge": island.bridge.rawValue,
              "bridgeName": island.bridgeName, "footX": island.footX, "footY": island.footY,
              "elevationShift": island.elevationShift, "bounds": [island.minX, island.minY, island.maxX, island.maxY],
              "road": road.indices.filter { $0 % 10 == 0 }.map { [road[$0].x, road[$0].y, road[$0].elevationM] },
              "heights": heights]
    }
    try WorldGolden.check("features", ["segments": segments, "towns": towns, "landmarks": landmarks, "life": life,
                                       "animals": animals, "islands": islands])
  }
}

nonisolated enum WorldGolden {
  static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent("../../../../../ride-engine/tests/golden/world").standardizedFileURL
  /// Aeolia without imported islands, whatever other suites moor.
  static let map = WorldMap(imported: [])

  static func stretch(_ s: SurfaceStretch) -> [String: Any] {
    ["startM": s.startM, "endM": s.endM, "surface": Int(s.surface.rawValue), "name": s.name ?? NSNull(),
     "halfWidth": s.halfWidth]
  }

  static func spot(_ s: LifeSpot) -> [String: Any] {
    ["kind": s.kind.rawValue, "x": s.x, "y": s.y, "heading": s.heading, "variant": s.variant,
     "pose": s.pose.rawValue, "spanM": s.spanM, "crowd": s.crowd]
  }

  static func check(_ file: String, _ value: [String: Any], sourceLocation: SourceLocation = #_sourceLocation) throws {
    let data = try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes])
    let url = root.appendingPathComponent("\(file).json")
    if ProcessInfo.processInfo.environment["ZEPHYR_WRITE_GOLDENS"] == "1" {
      try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
      try data.write(to: url)
      return
    }
    let committed = try? Data(contentsOf: url)
    #expect(committed == data, "ride-engine/tests/golden/world/\(file).json is stale: rerun with ZEPHYR_WRITE_GOLDENS=1",
            sourceLocation: sourceLocation)
  }
}
