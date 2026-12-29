import Foundation
import Testing
@testable import ZephyrKit

/// The Swift ride code's answers written as JSON for the Rust ride engine's parity tests (spec/composites/ride-engine.md).
/// Rewritten with `scripts/write-goldens.sh` like the TypeScript engine's; otherwise each test checks its committed file.
enum SimGolden {
  static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent("../../../../../../ride-engine/tests/golden/sim").standardizedFileURL

  /// Writes `ride-engine/tests/golden/sim/<file>.json` when rewriting, else checks it; outside the goldens' time zone
  /// it only checks that every case encodes.
  static func check(_ file: String, _ cases: [Golden.Case], sourceLocation: SourceLocation = #_sourceLocation) throws {
    let names = cases.map(\.name)
    #expect(Set(names).count == names.count, "case names repeat in \(file)", sourceLocation: sourceLocation)
    let encoder = JSONEncoder.zephyr
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    let document = goldenObject(["cases": cases.map { goldenObject(["name": $0.name, "input": $0.input, "output": $0.output]) }])
    let text = String(decoding: try encoder.encode(document), as: UTF8.self) + "\n"
    let url = root.appendingPathComponent("\(file).json")
    guard Golden.inZone else { return }
    if Golden.writing {
      try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
      try text.write(to: url, atomically: true, encoding: .utf8)
      return
    }
    let committed = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    #expect(committed == text, "ride-engine/tests/golden/sim/\(file).json is stale: run scripts/write-goldens.sh",
            sourceLocation: sourceLocation)
  }
}

/// Route data as the Rust `Route` reads it (crates/sim/src/route.rs).
enum SimJSON {
  static func point(_ p: RoutePoint) -> [Double] { [p.distanceM, p.x, p.y, p.elevationM, p.grade, p.heading] }

  static func climb(_ c: Climb) -> [String: AnyEncodable] {
    goldenObject(["startM": c.startM, "lengthM": c.lengthM, "averageGrade": c.averageGrade, "maxGrade": c.maxGrade])
  }

  static func stretch(_ s: SurfaceStretch) -> [String: AnyEncodable] {
    var o = goldenObject(["startM": s.startM, "endM": s.endM, "surface": surface(s.surface), "halfWidth": s.halfWidth])
    if let name = s.name { o["name"] = AnyEncodable(name) }
    return o
  }

  static func surface(_ s: RoadSurface) -> String { String(describing: s) }

  static func segment(_ s: RouteSegment) -> [String: AnyEncodable] {
    let g = s.segment
    return goldenObject([
      "startM": s.startM, "endM": s.endM,
      "segment": goldenObject(["id": g.id, "name": g.name, "kind": g.kind.rawValue, "road": g.road, "startM": g.startM,
                               "endM": g.endM, "gainM": g.gainM, "averageGrade": g.averageGrade, "surface": surface(g.surface)]),
    ])
  }

  /// Everything the sim reads from a route.
  static func route(_ r: Route) -> [String: AnyEncodable] {
    goldenObject([
      "id": r.id, "name": r.name, "isLoop": r.isLoop, "points": r.points.map(point), "surfaces": r.surfaces.map(stretch),
      "segments": r.segments.map(segment), "junctionsM": r.junctionsM,
      "traversals": r.traversals.map { goldenObject(["road": $0.road, "forward": $0.forward]) },
    ])
  }
}
