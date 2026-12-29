import Foundation

/// What's wrong with a design, as the world and its tests would find it: roads joined up and rideable, routes
/// resolving, climbs still climbing, landmarks clear of the roads, every name it refers to there.
nonisolated public enum IslandValidation {
  public enum Severity: String, Sendable { case error, warning }

  public struct Issue: Sendable, Equatable, CustomStringConvertible {
    public let severity: Severity
    /// A stable name for the kind of problem, e.g. `route-broken`.
    public let code: String
    /// What it's about: a road, junction, route, landmark or region.
    public let subject: String
    public let message: String
    public var description: String { "\(severity.rawValue) \(code) [\(subject)]: \(message)" }
  }

  /// Walls stay at 14% at most (aeolia-world-design, Decided).
  public static let wallLimit = 0.14
  /// Grades are read sample to sample, as `WorldTests.roadsStayRideable` reads them, with its tolerance.
  static let gradeTolerance = 0.01
  /// A signature climb averages at least this.
  static let climbGrade = 0.03
  /// A sprint averages no more than this either way.
  static let sprintGrade = 0.02
  /// Roads come no closer than this away from the junctions they share, metres (`roadsMeetOnlyAtJunctions`).
  static let crossingM = 40.0, junctionClearM = 400.0
  /// Clear ground between a building and a road's edge, metres, as `LandmarkLayout` keeps it.
  static let landmarkClearanceM = 3.0
  /// A bridge to a climb island crosses this much sea, metres.
  static let bridgeRange = 2_000.0...12_000.0

  public static func check(_ editor: IslandEditor) -> [Issue] {
    let design: AeoliaDesign
    do { design = try IslandEditor.decode(editor.document) } catch {
      return [Issue(severity: .error, code: "design-unreadable", subject: "aeolia.json", message: "\(error)")]
    }
    var issues = references(design)
    guard let preview = try? editor.preview() else { return issues }
    issues += network(design, preview)
    issues += rideable(design, preview)
    issues += portfolio(preview, baseline: try? editor.baselinePreview())
    issues += landmarks(design, preview)
    issues += bridges(design, preview)
    return issues
  }

  public static func errors(_ issues: [Issue]) -> [Issue] { issues.filter { $0.severity == .error } }

  static func issue(_ severity: Severity, _ code: String, _ subject: String, _ message: String) -> Issue {
    Issue(severity: severity, code: code, subject: subject, message: message)
  }

  /// Every id and name the design refers to exists, once.
  static func references(_ d: AeoliaDesign) -> [Issue] {
    var out: [Issue] = []
    func error(_ code: String, _ subject: String, _ message: String) { out.append(issue(.error, code, subject, message)) }
    let ids = d.junctions.map(\.id), names = d.roads.map(\.name)
    for id in Set(ids) where ids.filter({ $0 == id }).count > 1 { error("duplicate-junction", id, "two junctions share the id \(id)") }
    for name in Set(names) where names.filter({ $0 == name }).count > 1 { error("duplicate-road", name, "two roads are called \(name)") }
    let known = Set(ids), roads = Set(names)
    for road in d.roads {
      for end in [road.from, road.to] where !known.contains(end) {
        error("road-junction-missing", road.name, "\(road.name) runs to \(end), which isn't a junction")
      }
      if road.from == road.to, road.path.count < 2, road.follow == nil {
        error("road-too-short", road.name, "\(road.name) starts and ends at \(road.from) with fewer than two points between")
      }
      if road.maxGrade > wallLimit + 1e-9 {
        error("wall-too-steep", road.name, "\(road.name) allows \(percent(road.maxGrade)); walls stay at 14% at most")
      }
    }
    for row in d.towns where !known.contains(row[0]) {
      error("town-junction-missing", row[0], "a town stands at \(row[0]), which isn't a junction")
    }
    for row in d.towns where row.count < 2 || Town.Kind(rawValue: row[1]) == nil {
      error("town-kind", row[0], "\(row[0])'s town kind isn't one of harbour, market, village, hamlet")
    }
    for row in d.centres where !known.contains(row[0]) {
      error("centre-junction-missing", row[0], "a paved centre is at \(row[0]), which isn't a junction")
    }
    for street in d.streets where !roads.contains(street.road) {
      error("street-road-missing", street.road, "a terraced street lines \(street.road), which isn't a road")
    }
    for (k, mark) in d.landmarks.enumerated() {
      let subject = "landmark \(k)"
      if Landmark.Kind(rawValue: mark.kind) == nil { error("landmark-kind", subject, "\(mark.name) is a \(mark.kind), which isn't a landmark") }
      if let road = mark.road, !roads.contains(road) {
        error("landmark-road-missing", subject, "\(mark.name) stands by \(road), which isn't a road")
      }
      if mark.point == nil, mark.moored == nil, mark.road == nil { error("landmark-unplaced", subject, "\(mark.name) has no point, mooring or road") }
    }
    for region in d.regions where region.polygon.count < 3 {
      error("region-polygon", region.name, "\(region.name) needs at least three corners")
    }
    return out
  }

  /// One network: every junction with a road reaches every other.
  static func network(_ d: AeoliaDesign, _ p: IslandPreview) -> [Issue] {
    var out: [Issue] = []
    var links: [String: Set<String>] = [:]
    for road in p.roads {
      links[road.from, default: []].insert(road.to)
      links[road.to, default: []].insert(road.from)
    }
    for j in d.junctions where links[j.id] == nil { out.append(issue(.warning, "junction-unused", j.id, "no road reaches \(j.name)")) }
    guard let start = d.junctions.first(where: { links[$0.id] != nil })?.id else { return out }
    var seen: Set<String> = [start], queue = [start]
    while let next = queue.popLast() {
      for n in links[next] ?? [] where !seen.contains(n) {
        seen.insert(n)
        queue.append(n)
      }
    }
    let cut = d.junctions.filter { links[$0.id] != nil && !seen.contains($0.id) }.map(\.id)
    if !cut.isEmpty {
      let names = cut.joined(separator: ", ")
      out.append(issue(.error, "network-split", names, "\(names) can't be reached from \(start)"))
    }
    return out
  }

  /// Each road within its grade, on dry land off its bridges, and meeting others only at junctions.
  static func rideable(_ d: AeoliaDesign, _ p: IslandPreview) -> [Issue] {
    var out: [Issue] = []
    for road in p.roads {
      let plan = d.roads[road.id]
      let grades = zip(road.samples, road.samples.dropFirst()).map { a, b in abs(b.elevationM - a.elevationM) / max(1, hypot(b.x - a.x, b.y - a.y)) }
      let steepest = grades.max() ?? 0
      if steepest > plan.maxGrade + gradeTolerance {
        out.append(issue(.error, "road-too-steep", road.name, "\(road.name) reaches \(percent(steepest)), over its \(percent(plan.maxGrade))"))
      }
      let wet = road.samples.indices.filter { i in
        !road.isBridge(at: Double(i) * Route.spacing) && p.ground(x: road.samples[i].x, y: road.samples[i].y) <= IslandTerrain.seaLevel
      }
      if let first = wet.first {
        let s = road.samples[first]
        out.append(issue(.error, "road-at-sea", road.name,
            "\(road.name) runs out to sea \(Int(Double(first) * Route.spacing)) m along, near \(km(s.x)), \(km(s.y))"))
      }
    }
    out += crossings(p)
    return out
  }

  /// As `WorldTests.roadsMeetOnlyAtJunctions`, on a grid so it runs live.
  static func crossings(_ p: IslandPreview) -> [Issue] {
    let cell = crossingM
    var grid: [Int64: [(road: Int, x: Double, y: Double)]] = [:]
    func key(_ x: Double, _ y: Double) -> Int64 { Int64(floor(x / cell)) << 32 | Int64(UInt32(bitPattern: Int32(floor(y / cell)))) }
    for road in p.roads { for s in road.samples { grid[key(s.x, s.y), default: []].append((road.id, s.x, s.y)) } }
    let junctions = Dictionary(p.junctions.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    let byID = Dictionary(p.roads.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    var reported: Set<[Int]> = []
    var out: [Issue] = []
    for a in p.roads {
      for s in a.samples {
        let cx = Int64(floor(s.x / cell)), cy = Int64(floor(s.y / cell))
        for dx in -1...1 {
          for dy in -1...1 {
            for hit in grid[(cx + Int64(dx)) << 32 | Int64(UInt32(bitPattern: Int32(cy + Int64(dy))))] ?? [] where hit.road > a.id {
              guard !reported.contains([a.id, hit.road]), hypot(hit.x - s.x, hit.y - s.y) < crossingM, let b = byID[hit.road] else { continue }
              let shared = Set([a.from, a.to]).intersection([b.from, b.to]).compactMap { junctions[$0] }
              guard shared.allSatisfy({ hypot(s.x - $0.x, s.y - $0.y) > junctionClearM }) else { continue }
              reported.insert([a.id, hit.road])
              out.append(issue(.error, "roads-cross", "\(a.name) / \(b.name)",
                               "\(a.name) runs into \(b.name) near \(km(s.x)), \(km(s.y)) km, away from any junction they share"))
            }
          }
        }
      }
    }
    return out
  }

  /// Every route resolves and every signature climb still climbs; what the edit broke is named against the design as opened.
  static func portfolio(_ p: IslandPreview, baseline: IslandPreview?) -> [Issue] {
    var out: [Issue] = []
    for route in p.routes where !route.resolves {
      let was = baseline?.routes.first { $0.id == route.id }?.resolves ?? true
      out.append(issue(.error, "route-broken", route.id,
                       "\(route.name) no longer resolves: no road for \(route.missing.joined(separator: ", "))"
                         + (was ? "" : " (already broken when opened)")))
    }
    for segment in p.segments {
      guard segment.found else {
        out.append(issue(.error, "segment-road-missing", segment.id, "\(segment.name) is timed on \(segment.road), which isn't a road"))
        continue
      }
      switch segment.kind {
      case .climb where segment.averageGrade < climbGrade:
        out.append(issue(.error, "climb-flattened", segment.id,
            "\(segment.name) averages \(percent(segment.averageGrade)), under \(percent(climbGrade))"))
      case .climb:
        if let was = baseline?.segments.first(where: { $0.id == segment.id }), was.gainM > 0, segment.gainM < was.gainM * 0.75 {
          out.append(issue(.warning, "climb-shrunk", segment.id, "\(segment.name) climbs \(Int(segment.gainM)) m, down from \(Int(was.gainM)) m"))
        }
      case .sprint where abs(segment.averageGrade) > sprintGrade:
        out.append(issue(.warning, "sprint-not-flat", segment.id, "\(segment.name) averages \(percent(segment.averageGrade))"))
      default: break
      }
    }
    return out
  }

  /// Buildings clear of the roads and on dry land, boats afloat.
  static func landmarks(_ d: AeoliaDesign, _ p: IslandPreview) -> [Issue] {
    var out: [Issue] = []
    for (k, mark) in d.landmarks.enumerated() {
      guard let kind = Landmark.Kind(rawValue: mark.kind) else { continue }
      if let m = mark.moored {
        if p.ground(x: m[0] * 1000, y: m[1] * 1000) > -1 {
          out.append(issue(.warning, "boat-aground", "landmark \(k)", "\(mark.name) is moored on dry land"))
        }
        continue
      }
      guard let pt = mark.point else { continue }
      let x = pt[0] * 1000, y = pt[1] * 1000
      if p.ground(x: x, y: y) <= IslandTerrain.seaLevel {
        out.append(issue(.warning, "landmark-at-sea", "landmark \(k)", "\(mark.name) stands in the sea"))
      }
      let clear = kind.footprintM + landmarkClearanceM
      for road in p.roads {
        guard let near = road.samples.min(by: { hypot($0.x - x, $0.y - y) < hypot($1.x - x, $1.y - y) }) else { continue }
        let d = hypot(near.x - x, near.y - y)
        if d < clear + road.halfWidth {
          out.append(issue(.warning, "landmark-on-road", "landmark \(k)",
              "\(mark.name) stands \(Int(d)) m from \(road.name)'s middle; it needs \(Int(clear + road.halfWidth)) m"))
          break
        }
      }
    }
    return out
  }

  /// Each bridge leaves from a junction and crosses open sea to its island.
  static func bridges(_ d: AeoliaDesign, _ p: IslandPreview) -> [Issue] {
    var out: [Issue] = []
    for b in d.bridges {
      guard let head = p.junctions.first(where: { $0.id == b.bridgehead }) else {
        out.append(issue(.error, "bridge-junction-missing", b.island, "\(b.name) leaves from \(b.bridgehead), which isn't a junction"))
        continue
      }
      guard b.foot.count == 2 else { continue }
      let x = b.foot[0] * 1000, y = b.foot[1] * 1000, length = hypot(x - head.x, y - head.y)
      if !bridgeRange.contains(length) {
        out.append(issue(.warning, "bridge-length", b.island,
            "\(b.name) would be \(km(length)) km; bridges span \(km(bridgeRange.lowerBound))–\(km(bridgeRange.upperBound)) km"))
      }
      if p.ground(x: x, y: y) > IslandTerrain.seaLevel {
        out.append(issue(.warning, "island-on-land", b.island, "\(b.island)'s foot is on Aeolia's land; move it out to sea"))
      }
    }
    return out
  }

  static func percent(_ v: Double) -> String { String(format: "%.1f%%", v * 100) }
  static func km(_ metres: Double) -> String { String(format: "%.2f", metres / 1000) }
}
