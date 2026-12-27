import Foundation
import Testing
@testable import ZephyrKit

/// The design atlas: with `ZEPHYR_ATLAS=<folder>` set, writes Aeolia's ground, cover, water, roads, landmarks and
/// routes there for `scripts/aeolia-atlas.py` to draw as a map and profiles. Does nothing otherwise.
struct AeoliaAtlasTests {
  @Test func writeTheAtlas() throws {
    guard let folder = ProcessInfo.processInfo.environment["ZEPHYR_ATLAS"] else { return }
    let out = URL(fileURLWithPath: folder, isDirectory: true)
    try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    let map = WorldMap.aeolia
    let step = Double(ProcessInfo.processInfo.environment["ZEPHYR_ATLAS_STEP"] ?? "") ?? 25
    let e = AeoliaLand.extent
    let nx = Int((e.maxX - e.minX) / step), ny = Int((e.maxY - e.minY) / step)
    let biomes = Biome.allCases
    // Per pixel: height, water level (or -999), forest share, then the biome weights.
    let stride = 3 + biomes.count
    let buffer = UnsafeMutableBufferPointer<Float>.allocate(capacity: nx * ny * stride)
    defer { buffer.deallocate() }
    let base = SendablePointer(buffer.baseAddress!)
    DispatchQueue.concurrentPerform(iterations: ny) { j in
      let y = e.maxY - (Double(j) + 0.5) * step
      for i in 0..<nx {
        let x = e.minX + (Double(i) + 0.5) * step
        let h = map.height(x: x, y: y)
        let k = (j * nx + i) * stride
        base.pointer[k] = Float(h)
        base.pointer[k + 1] = Float(IslandTerrain.waterLevel(x: x, y: y) ?? -999)
        base.pointer[k + 2] = Float(IslandTerrain.forest(x: x, y: y, elevationM: h))
        for (b, biome) in biomes.enumerated() { base.pointer[k + 3 + b] = Float(IslandTerrain.cover(biome, x: x, y: y)) }
      }
    }
    try Data(buffer: buffer).write(to: out.appendingPathComponent("ground.f32"))

    func samples(_ s: [RoadSample]) -> [[Double]] { s.map { [$0.x.rounded(), $0.y.rounded(), ($0.elevationM * 10).rounded() / 10] } }
    let roads: [[String: Any]] = map.roads.filter { $0.id < map.roads.count - map.islands.count * 2 }.map { road in
      ["id": road.id, "name": road.name, "from": road.from, "to": road.to, "halfWidth": road.halfWidth,
       "samples": samples(road.samples),
       "ground": road.samples.map { (IslandTerrain.height(x: $0.x, y: $0.y) * 10).rounded() / 10 },
       "bridges": road.bridges.map { [$0.lowerBound, $0.upperBound] },
       "surfaces": road.surfaces.map { [$0.startM, $0.endM, Double($0.surface.rawValue)] }]
    }
    let routes: [[String: Any]] = RouteLibrary.aeolia.map { route in
      ["id": route.id, "name": route.name, "style": route.style.rawValue, "lengthM": route.lengthM, "gainM": route.gainM,
       "points": route.points.enumerated().filter { $0.offset % 5 == 0 }.map {
         [$0.element.x.rounded(), $0.element.y.rounded(), ($0.element.elevationM * 10).rounded() / 10]
       },
       "climbs": route.climbs.map { [$0.startM, $0.lengthM, $0.averageGrade] },
       "segments": route.segments.map { ["name": $0.segment.name, "start": $0.startM, "end": $0.endM] }]
    }
    let atlas: [String: Any] = [
      "extent": [e.minX, e.minY, e.maxX, e.maxY], "step": step, "nx": nx, "ny": ny,
      "biomes": biomes.map(\.rawValue), "roads": roads, "routes": routes,
      "junctions": map.junctions.filter { abs($0.x) < 13_000 && abs($0.y) < 12_000 }.map {
        ["id": $0.id, "name": $0.name, "x": $0.x, "y": $0.y, "elevation": $0.elevationM]
      },
      "landmarks": Landmark.aeolia.filter { $0.kind.footprintM > 0 || $0.kind == .boat }.map {
        ["kind": $0.kind.rawValue, "name": $0.name, "x": $0.x, "y": $0.y]
      },
      "segments": map.segments.map { ["name": $0.name, "kind": $0.kind.rawValue, "road": $0.road, "start": $0.startM, "end": $0.endM,
                                      "grade": $0.averageGrade, "gain": $0.gainM] },
    ]
    try JSONSerialization.data(withJSONObject: atlas).write(to: out.appendingPathComponent("atlas.json"))
  }
}
