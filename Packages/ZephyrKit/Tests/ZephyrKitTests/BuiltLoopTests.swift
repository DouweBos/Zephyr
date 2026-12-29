import Foundation
import Testing
@testable import ZephyrKit

/// A loop drawn in the route builder, built into its island and ridden: one closed road, as long as the builder said.
struct BuiltLoopTests {
  init() { TestCatalog.load() }

  static let built = Task {
    let drawn = try ImportFixtures.drawn("builder-loop")
    var builder = ImportFixtures.builder()
    builder.options.coverZoom = 13
    let built = try await builder.build(drawn.track(name: ""), name: nil), climb = built.climb
    let world = await Task.detached { WorldMap(imported: [climb]) }.value
    return (drawn: drawn, climb: climb, json: built.json, route: try #require(ImportedRoutes.all(in: world).first))
  }

  @Test func aPointUpASideRoadIsPassedAtItsJunctionRatherThanRiddenThereAndBack() throws {
    let drawn = try ImportFixtures.drawn("builder-loop")
    let legs = drawn.legs.reduce(0) { $0 + $1.lengthM } + (drawn.closing?.lengthM ?? 0)
    // Two side roads ridden up and back come off: about 700 m.
    #expect(drawn.drawnM < legs - 500 && drawn.drawnM > legs - 1200)
    let frame = GeoFrame(lat: drawn.line[0].lat, lon: drawn.line[0].lon), line = drawn.line.map { frame.xy(lat: $0.lat, lon: $0.lon) }
    #expect(hypot(line[line.count - 1].x - line[0].x, line[line.count - 1].y - line[0].y) < 1)
    #expect(Self.overlaps(line, loop: true) == 0)
  }

  @Test func aLoopFromTheBuilderStaysOneClosedFullLengthRideableRoad() async throws {
    let (drawn, climb, _, route) = try await Self.built.value
    let road = climb.road
    #expect(climb.isLoop && route.isLoop && route.traversals.count == 1)
    #expect(hypot(road[road.count - 1].x - road[0].x, road[road.count - 1].y - road[0].y) < 15)
    // As long as the builder said, within a few per cent.
    #expect(abs(route.lengthM - drawn.drawnM) / drawn.drawnM < 0.03)
    let points = route.points.map { (x: $0.x, y: $0.y) }
    #expect(Self.overlaps(points, loop: true) == 0)
    // Every kilometre is rideable: no gaps, no turning back on itself, no wall.
    for (a, b) in zip(points, points.dropFirst()) { #expect(hypot(b.x - a.x, b.y - a.y) < 15) }
    for i in 2..<(points.count - 2) {
      let inH = atan2(points[i].y - points[i - 2].y, points[i].x - points[i - 2].x)
      let outH = atan2(points[i + 2].y - points[i].y, points[i + 2].x - points[i].x)
      #expect(abs(remainder(outH - inH, 2 * .pi)) < 150 * .pi / 180, "turns back at \(Int(Double(i) * Route.spacing)) m")
    }
    for km in stride(from: 0.0, to: route.lengthM - 100, by: 100) {
      let grade = (route.position(at: km + 100).elevationM - route.position(at: km).elevationM) / 100
      #expect(abs(grade) < 0.2, "\(Int(grade * 100))% at \(Int(km)) m")
    }
  }

  @Test func theRouteAndItsClimbsAreNamedFromTheMap() async throws {
    let (_, climb, json, route) = try await Self.built.value
    // Drawn with no name, it's named after the town it starts from; its climbs after the places at their tops.
    #expect(climb.name == "Huy loop" && climb.side == "from Huy")
    let climbs = route.segments.filter { $0.segment.kind == .climb }.map(\.segment.name)
    #expect(climbs == ["Côte de Ronheuville", "Côte de Barse"])
    #expect(ClimbData.read(json)?.climbNames.map(\.name) == climbs)
  }

  /// Points closer than 8 m to a stretch of the line more than 300 m away along it: a road run over twice.
  static func overlaps(_ points: [(x: Double, y: Double)], loop: Bool) -> Int {
    var walked = [0.0]
    for (a, b) in zip(points, points.dropFirst()) { walked.append(walked[walked.count - 1] + hypot(b.x - a.x, b.y - a.y)) }
    let total = walked[walked.count - 1]
    var cells: [Int64: [Int]] = [:]
    func cell(_ v: Double) -> Int { Int(floor(v / 8)) }
    for (k, p) in points.enumerated() { cells[WorldMap.key(cell(p.x), cell(p.y)), default: []].append(k) }
    var count = 0
    for (i, p) in points.enumerated() {
      for cx in cell(p.x) - 1...cell(p.x) + 1 {
        for cy in cell(p.y) - 1...cell(p.y) + 1 {
          for j in cells[WorldMap.key(cx, cy)] ?? [] where j > i && hypot(points[j].x - p.x, points[j].y - p.y) < 8 {
            let apart = walked[j] - walked[i]
            if min(apart, loop ? total - apart : apart) > 300 { count += 1 }
          }
        }
      }
    }
    return count
  }
}
