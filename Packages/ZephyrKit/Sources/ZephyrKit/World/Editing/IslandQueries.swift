import Foundation

/// The editor's read-only commands, answered as JSON for the CLI and MCP tools.
nonisolated public enum IslandQueries {
  public typealias EditError = IslandEditor.EditError

  public static func run(_ command: String, args: DesignJSON, editor: IslandEditor) throws -> DesignJSON {
    switch command {
    case "summary": return try summary(editor)
    case "list": return try list(args["what"]?.string ?? "", editor: editor)
    case "show-road": return try road(args["road"]?.string ?? "", editor: editor)
    case "routes": return try routes(editor)
    case "profile": return try profile(args, editor: editor)
    case "validate": return validate(editor)
    case "coast": return try coast(editor)
    default: throw EditError("no query called \(command)")
    }
  }

  static func m(_ v: Double) -> DesignJSON { .number(v.rounded()) }
  static func km(_ v: Double) -> DesignJSON { .number((v / 10).rounded() / 100) }
  static func issues(_ list: [IslandValidation.Issue]) -> DesignJSON {
    .array(list.map { .object([("severity", .string($0.severity.rawValue)), ("code", .string($0.code)), ("subject", .string($0.subject)),
                               ("message", .string($0.message))]) })
  }

  public static func validate(_ editor: IslandEditor) -> DesignJSON {
    let found = IslandValidation.check(editor)
    return .object([("ok", .bool(IslandValidation.errors(found).isEmpty)), ("errors", .number(Double(IslandValidation.errors(found).count))),
                    ("issues", issues(found))])
  }

  static func summary(_ editor: IslandEditor) throws -> DesignJSON {
    let p = try editor.preview(), d = try IslandEditor.decode(editor.document)
    let found = IslandValidation.check(editor)
    return .object([
      ("junctions", .number(Double(d.junctions.count))), ("roads", .number(Double(d.roads.count))),
      ("roadKm", km(p.roads.reduce(0) { $0 + $1.lengthM })), ("regions", .number(Double(d.regions.count))),
      ("towns", .number(Double(d.towns.count))), ("landmarks", .number(Double(d.landmarks.count))),
      ("bridges", .number(Double(d.bridges.count))),
      ("routes", .number(Double(p.routes.count))), ("routesResolving", .number(Double(p.routes.filter(\.resolves).count))),
      ("edited", .bool(editor.isEdited)), ("canUndo", .bool(editor.canUndo)), ("canRedo", .bool(editor.canRedo)),
      ("issues", issues(found)),
      ("units", .string("positions in km (x east, y north from the island's centre); heights, widths and radii in metres")),
    ])
  }

  static func list(_ what: String, editor: IslandEditor) throws -> DesignJSON {
    let d = try IslandEditor.decode(editor.document), p = try editor.preview()
    switch what {
    case "junctions":
      return .array(p.junctions.enumerated().map { k, j in
        .object([("id", .string(j.id)), ("name", .string(j.name)), ("x", .number(j.x / 1000)), ("y", .number(j.y / 1000)),
                 ("elevation", m(j.elevationM)), ("pinned", .bool(d.junctions[k].elevation != nil))])
      })
    case "roads":
      let built = Dictionary(p.roads.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
      return .array(d.roads.enumerated().map { k, plan in
        var o = DesignJSON.object([("name", .string(plan.name)), ("from", .string(plan.from)), ("to", .string(plan.to)),
                                   ("class", .string(plan.roadClass.rawValue)), ("points", .number(Double(plan.path.count)))])
        if plan.follow != nil { o["follows"] = .string(plan.follow?.river ?? "coast") }
        if let r = built[k] { o["lengthKm"] = km(r.lengthM) }
        return o
      })
    case "regions":
      return .array(d.regions.enumerated().map { k, r in
        .object([("index", .number(Double(k))), ("name", .string(r.name)), ("biome", .string(r.biome.rawValue)), ("base", .number(r.base)),
                 ("relief", .number(r.relief)), ("scale", .number(r.scale)), ("forest", .number(r.forest)),
                 ("corners", .number(Double(r.polygon.count)))])
      })
    case "landmarks":
      return .array(d.landmarks.enumerated().map { k, l in
        var o = DesignJSON.object([("index", .number(Double(k))), ("kind", .string(l.kind)), ("name", .string(l.name))])
        if let pt = l.point { o["point"] = .numbers(pt) }
        if let pt = l.moored { o["moored"] = .numbers(pt) }
        if let r = l.road { o["road"] = .string(r); o["fraction"] = .number(l.fraction ?? 0.5); o["side"] = .number(l.side ?? 0) }
        return o
      })
    case "towns":
      return .array(d.towns.map { row in
        let centre = d.centres.first { $0[0] == row[0] }
        var o = DesignJSON.object([("junction", .string(row[0])), ("kind", .string(row.count > 1 ? row[1] : ""))])
        if let centre { o["paving"] = .string(centre[1]); o["centreM"] = .number(Double(centre[2]) ?? 0) }
        return o
      })
    case "bridges":
      return .array(d.bridges.map { b in
        var o = DesignJSON.object([("island", .string(b.island)), ("bridgehead", .string(b.bridgehead)), ("kind", .string(b.kind.rawValue)),
                                   ("name", .string(b.name)), ("foot", .numbers(b.foot)), ("heading", .number(b.heading))])
        if let head = p.junctions.first(where: { $0.id == b.bridgehead }), b.foot.count == 2 {
          o["spanKm"] = km(hypot(b.foot[0] * 1000 - head.x, b.foot[1] * 1000 - head.y))
        }
        return o
      })
    case "islets":
      return .array(d.islets.enumerated().map { k, islet in
        let xs = islet.coast.map(\.x), ys = islet.coast.map(\.y)
        return .object([("index", .number(Double(k))), ("name", .string(islet.name)), ("points", .number(Double(islet.coast.count))),
                        ("centre", .numbers([((xs.min() ?? 0) + (xs.max() ?? 0)) / 2, ((ys.min() ?? 0) + (ys.max() ?? 0)) / 2]))])
      })
    default:
      throw EditError("list junctions, roads, regions, landmarks, towns, bridges or islets")
    }
  }

  static func coast(_ editor: IslandEditor) throws -> DesignJSON {
    let d = try IslandEditor.decode(editor.document)
    return .array(d.coast.enumerated().map { k, c in
      var o = DesignJSON.object([("index", .number(Double(k))), ("point", .numbers([c.x, c.y])), ("kind", .string(c.kind.rawValue))])
      if c.kind == .cliff { o["height"] = .number(c.height) }
      return o
    })
  }

  static func road(_ name: String, editor: IslandEditor) throws -> DesignJSON {
    let p = try editor.preview(), d = try IslandEditor.decode(editor.document)
    guard let i = try? IslandEditor.road(name, in: editor.document), var plan = editor.document["roads"]?.array?[i] else {
      throw EditError("no road called \(name)")
    }
    plan.raw = nil
    var out = DesignJSON.object([("design", plan)])
    if let road = p.roads.first(where: { $0.id == i }) {
      let s = road.samples
      let grades = zip(s, s.dropFirst()).map { a, b in (b.elevationM - a.elevationM) / max(1, hypot(b.x - a.x, b.y - a.y)) }
      out["lengthKm"] = km(road.lengthM)
      out["climbM"] = m(zip(s, s.dropFirst()).reduce(0) { $0 + max(0, $1.1.elevationM - $1.0.elevationM) })
      out["descentM"] = m(zip(s, s.dropFirst()).reduce(0) { $0 + max(0, $1.0.elevationM - $1.1.elevationM) })
      out["steepest"] = .number(((grades.map(abs).max() ?? 0) * 1000).rounded() / 1000)
      out["maxGrade"] = .number(d.roads[i].maxGrade)
      out["ends"] = .array([s.first, s.last].compactMap { $0 }.map { .numbers([$0.x / 1000, $0.y / 1000, $0.elevationM.rounded()]) })
      out["bridges"] = .array(road.bridges.map { .numbers([$0.lowerBound.rounded(), $0.upperBound.rounded()]) })
    } else {
      out["built"] = .bool(false)
    }
    out["routes"] = .array(p.routes.filter { r in
      zip(r.stops, r.stops.dropFirst()).contains { (d.roads[i].from == $0 && d.roads[i].to == $1) || (d.roads[i].from == $1 && d.roads[i].to == $0) }
    }.map { .string($0.id) })
    out["segments"] = .array(p.segments.filter { $0.road == name }.map { .string($0.id) })
    return out
  }

  static func routes(_ editor: IslandEditor) throws -> DesignJSON {
    let p = try editor.preview(), was = try editor.baselinePreview()
    return .array(p.routes.map { r in
      var o = DesignJSON.object([("id", .string(r.id)), ("name", .string(r.name)), ("style", .string(r.style.rawValue)),
                                 ("resolves", .bool(r.resolves))])
      if r.resolves {
        o["lengthKm"] = km(r.lengthM)
        o["climbM"] = m(r.gainM)
      } else {
        o["missing"] = .array(r.missing.map { .string($0) })
      }
      if let before = was.routes.first(where: { $0.id == r.id }), before.lengthM != r.lengthM || before.gainM != r.gainM {
        o["was"] = .object([("lengthKm", km(before.lengthM)), ("climbM", m(before.gainM))])
      }
      return o
    })
  }

  static func profile(_ args: DesignJSON, editor: IslandEditor) throws -> DesignJSON {
    let p = try editor.preview(), step = max(10, args["step"]?.number ?? 100)
    let points: [IslandPreview.ProfilePoint]
    if let road = args["road"]?.string {
      guard let found = p.profile(road: road, step: step) else { throw EditError("no road called \(road)") }
      points = found
    } else if let route = args["route"]?.string {
      guard let found = p.profile(route: route, step: step) else { throw EditError("no route \(route), or it doesn't resolve") }
      points = found
    } else {
      throw EditError("profile needs road or route")
    }
    return .object([
      ("columns", .array([.string("distanceM"), .string("roadM"), .string("groundM")])),
      ("points", .array(points.map { .numbers([$0.distanceM.rounded(), ($0.elevationM * 10).rounded() / 10, ($0.groundM * 10).rounded() / 10]) })),
    ])
  }

  /// What an edit changed in the routes and problems, for the edit's reply.
  public static func changes(from before: IslandEditor, to after: IslandEditor) -> DesignJSON {
    let was = IslandValidation.check(before), now = IslandValidation.check(after)
    var out = DesignJSON.object([("errors", issues(IslandValidation.errors(now))), ("newIssues", issues(now.filter { !was.contains($0) })),
                                 ("fixed", issues(was.filter { !now.contains($0) }))])
    if let a = try? before.preview(), let b = try? after.preview() {
      let changed = b.routes.compactMap { r -> DesignJSON? in
        guard let old = a.routes.first(where: { $0.id == r.id }),
              abs(old.lengthM - r.lengthM) >= 1 || abs(old.gainM - r.gainM) >= 1 || old.resolves != r.resolves else {
          return nil
        }
        return .object([("id", .string(r.id)), ("lengthKm", km(r.lengthM)), ("climbM", m(r.gainM)), ("wasLengthKm", km(old.lengthM)),
                        ("wasClimbM", m(old.gainM)), ("resolves", .bool(r.resolves))])
      }
      out["routes"] = .array(changed)
    }
    return out
  }
}
