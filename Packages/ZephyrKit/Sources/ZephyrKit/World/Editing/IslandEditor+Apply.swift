import Foundation

/// How each edit changes the document.
nonisolated extension IslandEditor {
  typealias Step = DesignJSON.Step

  /// Landmarks the design places itself; banners, boards and lines follow the segments.
  public static let placeableLandmarks = ["windmill", "lighthouse", "belfry", "chapel", "beacon", "fort", "refuge", "marketHall", "boat"]

  static func apply(_ edit: IslandEdit, to doc: inout DesignJSON) throws {
    switch edit {
    case let .addJunction(id, name, x, y, elevation):
      try checkPoint(x, y)
      guard !id.isEmpty, id.allSatisfy({ $0.isLowercase || $0.isNumber || $0 == "-" }) else {
        throw EditError("a junction id is lowercase letters, digits and dashes: \(id)")
      }
      guard (try? junction(id, in: doc)) == nil else { throw EditError("there's already a junction \(id)") }
      var pairs: [(String, DesignJSON)] = [("id", .string(id)), ("name", .string(name)), ("x", .number(x)), ("y", .number(y))]
      if let elevation { pairs.append(("elevation", .number(elevation))) }
      try append(.object(pairs), to: "junctions", in: &doc)
    case let .moveJunction(id, x, y):
      try checkPoint(x, y)
      let i = try junction(id, in: doc)
      try doc.modify([.key("junctions"), .index(i)]) { j in
        j["x"] = .number(x)
        j["y"] = .number(y)
      }
    case let .renameJunction(id, name):
      let i = try junction(id, in: doc)
      try doc.modify([.key("junctions"), .index(i)]) { $0["name"] = .string(name) }
    case let .setJunctionElevation(id, elevation):
      let i = try junction(id, in: doc)
      try doc.modify([.key("junctions"), .index(i)]) { $0["elevation"] = elevation.map { .number($0) } }
    case let .removeJunction(id):
      let i = try junction(id, in: doc)
      let users = (doc["roads"]?.array ?? []).filter { $0["from"]?.string == id || $0["to"]?.string == id }.compactMap { $0["name"]?.string }
      guard users.isEmpty else { throw EditError("\(id) still joins \(users.joined(separator: ", ")): remove or reconnect them first") }
      try remove(at: i, from: "junctions", in: &doc)
      try removeRows(in: "towns", junction: id, doc: &doc)
      try removeRows(in: "centres", junction: id, doc: &doc)

    case let .addRoad(name, from, to, path, settings):
      guard !name.isEmpty else { throw EditError("a road needs a name") }
      guard (try? road(name, in: doc)) == nil else { throw EditError("there's already a road called \(name)") }
      _ = try junction(from, in: doc)
      _ = try junction(to, in: doc)
      for p in path { try checkPathPoint(p) }
      guard from != to || path.count >= 2 else { throw EditError("a loop back to \(from) needs at least two points") }
      // Laid out as the file has its roads: name and class first.
      var road = DesignJSON.object([("name", .string(name))] + (settings.roadClass.map { [("class", DesignJSON.string($0))] } ?? [])
        + [("from", .string(from)), ("to", .string(to)), ("path", .array(path.map { .numbers($0) }))])
      try write(settings, into: &road, renaming: false)
      try append(road, to: "roads", in: &doc)
    case let .removeRoad(name):
      try remove(at: try road(name, in: doc), from: "roads", in: &doc)
    case let .setRoad(name, settings):
      let i = try road(name, in: doc)
      if let from = settings.from { _ = try junction(from, in: doc) }
      if let to = settings.to { _ = try junction(to, in: doc) }
      if let rename = settings.name, rename != name {
        guard (try? road(rename, in: doc)) == nil else { throw EditError("there's already a road called \(rename)") }
        try renameReferences(from: name, to: rename, doc: &doc)
      }
      try doc.modify([.key("roads"), .index(i)]) { try write(settings, into: &$0, renaming: true) }
    case let .moveRoadPoint(name, index, x, y):
      try checkPoint(x, y)
      let i = try road(name, in: doc)
      try pathPoint(index, road: i, doc: doc)
      try doc.modify([.key("roads"), .index(i), .key("path"), .index(index)]) { p in
        var v = p.numbers ?? []
        v[0] = x
        v[1] = y
        p = .numbers(v)
      }
    case let .insertRoadPoint(name, index, x, y, radius):
      try checkPoint(x, y)
      let i = try road(name, in: doc)
      try followed(i, doc: doc)
      let count = doc["roads"]?.array?[i]["path"]?.array?.count ?? 0
      guard (0...count).contains(index) else { throw EditError("\(name) has \(count) points: insert at 0 to \(count)") }
      try doc.modify([.key("roads"), .index(i)]) { r in
        var path = r["path"]?.array ?? []
        path.insert(.numbers(radius.map { [x, y, $0] } ?? [x, y]), at: index)
        r["path"] = .array(path)
      }
    case let .removeRoadPoint(name, index):
      let i = try road(name, in: doc)
      try pathPoint(index, road: i, doc: doc)
      try doc.modify([.key("roads"), .index(i), .key("path")]) { p in
        var a = p.array ?? []
        a.remove(at: index)
        p = .array(a)
      }
    case let .setRoadPoint(name, index, radius, pin):
      let i = try road(name, in: doc)
      try pathPoint(index, road: i, doc: doc)
      try doc.modify([.key("roads"), .index(i), .key("path"), .index(index)]) { p in
        var v = p.numbers ?? []
        let r = radius ?? (v.count > 2 ? v[2] : 0)
        let h = pin ?? (v.count > 3 ? v[3] : 0)
        v = Array(v.prefix(2)) + (h > 0 ? [r, h] : r > 0 ? [r] : [])
        p = .numbers(v)
      }

    case let .paintRegion(polygon, settings):
      guard polygon.count >= 3 else { throw EditError("a region needs at least three corners") }
      for p in polygon { try checkPoint(p.count > 1 ? p[0] : .nan, p.count > 1 ? p[1] : .nan) }
      let base = regionUnder(polygon, doc: doc)
      var region = DesignJSON.object([("name", .string(settings.name ?? "Painted \(settings.biome ?? "region")"))])
      let merged = RegionSettings(base: base, over: settings)
      try write(merged, into: &region)
      region["polygon"] = .array(polygon.map { .numbers(Array($0.prefix(2))) })
      try append(region, to: "regions", in: &doc)
    case let .setRegion(pick, settings):
      let i = try region(pick, in: doc)
      try doc.modify([.key("regions"), .index(i)]) { try write(settings, into: &$0) }
    case let .removeRegion(pick):
      try remove(at: try region(pick, in: doc), from: "regions", in: &doc)
    case let .moveRegionPoint(pick, index, x, y):
      try checkPoint(x, y)
      let i = try region(pick, in: doc)
      try polygonPoint(index, region: i, doc: doc, inserting: false)
      try doc.modify([.key("regions"), .index(i), .key("polygon"), .index(index)]) { $0 = .numbers([x, y]) }
    case let .insertRegionPoint(pick, index, x, y):
      try checkPoint(x, y)
      let i = try region(pick, in: doc)
      try polygonPoint(index, region: i, doc: doc, inserting: true)
      try doc.modify([.key("regions"), .index(i), .key("polygon")]) { p in
        var a = p.array ?? []
        a.insert(.numbers([x, y]), at: index)
        p = .array(a)
      }
    case let .removeRegionPoint(pick, index):
      let i = try region(pick, in: doc)
      try polygonPoint(index, region: i, doc: doc, inserting: false)
      guard (doc["regions"]?.array?[i]["polygon"]?.array?.count ?? 0) > 3 else { throw EditError("a region keeps at least three corners") }
      try doc.modify([.key("regions"), .index(i), .key("polygon")]) { p in
        var a = p.array ?? []
        a.remove(at: index)
        p = .array(a)
      }

    case let .setTown(id, kind):
      _ = try junction(id, in: doc)
      guard Town.Kind(rawValue: kind) != nil else { throw EditError("a town is \(Town.Kind.allCases.map(\.rawValue).joined(separator: ", "))") }
      let row = DesignJSON.array([.string(id), .string(kind)])
      if let k = doc["towns"]?.array?.firstIndex(where: { $0.array?.first?.string == id }) {
        try doc.modify([.key("towns"), .index(k)]) { $0 = row }
      } else {
        try append(row, to: "towns", in: &doc)
      }
    case let .removeTown(id):
      guard doc["towns"]?.array?.contains(where: { $0.array?.first?.string == id }) == true else { throw EditError("no town at \(id)") }
      try removeRows(in: "towns", junction: id, doc: &doc)
    case let .setCentre(id, paving, metres):
      _ = try junction(id, in: doc)
      guard ["cobbles", "bricks"].contains(paving) else { throw EditError("a centre is paved with cobbles or bricks") }
      if metres <= 0 {
        try removeRows(in: "centres", junction: id, doc: &doc)
      } else {
        let row = DesignJSON.array([.string(id), .string(paving), .number(metres)])
        if let k = doc["centres"]?.array?.firstIndex(where: { $0.array?.first?.string == id }) {
          try doc.modify([.key("centres"), .index(k)]) { $0 = row }
        } else {
          try append(row, to: "centres", in: &doc)
        }
      }

    case let .addLandmark(kind, name, spot, heading):
      guard placeableLandmarks.contains(kind) else { throw EditError("a landmark is \(placeableLandmarks.joined(separator: ", "))") }
      var mark = DesignJSON.object([("kind", .string(kind)), ("name", .string(name))])
      try write(spot, heading: heading, into: &mark, doc: doc)
      try append(mark, to: "landmarks", in: &doc)
    case let .moveLandmark(pick, spot, heading):
      let i = try landmark(pick, in: doc)
      var mark = doc["landmarks"]!.array![i]
      try write(spot, heading: heading ?? mark["heading"]?.number, into: &mark, doc: doc)
      try doc.modify([.key("landmarks"), .index(i)]) { $0 = mark }
    case let .removeLandmark(pick):
      try remove(at: try landmark(pick, in: doc), from: "landmarks", in: &doc)

    case let .setBridge(island, settings):
      guard let i = doc["bridges"]?.array?.firstIndex(where: { $0["island"]?.string == island }) else {
        let known = (doc["bridges"]?.array ?? []).compactMap { $0["island"]?.string }
        throw EditError("no bridge to \(island); the islands are \(known.joined(separator: ", "))")
      }
      if let head = settings.bridgehead { _ = try junction(head, in: doc) }
      if let kind = settings.kind, BridgeKind(rawValue: kind) == nil {
        throw EditError("a bridge is \(BridgeKind.allCases.map(\.rawValue).joined(separator: ", "))")
      }
      if let foot = settings.foot, foot.count != 2 || !foot.allSatisfy(\.isFinite) { throw EditError("a foot is [x, y] in km") }
      try doc.modify([.key("bridges"), .index(i)]) { b in
        if let v = settings.bridgehead { b["bridgehead"] = .string(v) }
        if let v = settings.kind { b["kind"] = .string(v) }
        if let v = settings.name { b["name"] = .string(v) }
        if let v = settings.foot { b["foot"] = .numbers(v) }
        if let v = settings.heading { b["heading"] = .number(v) }
        if let v = settings.footElevation { b["footElevation"] = v.map { .number($0) } }
      }

    case let .moveCoastPoint(index, x, y):
      try checkPoint(x, y)
      try coastPoint(index, doc: doc, inserting: false)
      try doc.modify([.key("coast"), .index(index)]) { p in
        var v = p.array ?? []
        v[0] = .number(x)
        v[1] = .number(y)
        p = .array(v)
      }
    case let .insertCoastPoint(index, x, y, kind, height):
      try checkPoint(x, y)
      try coastPoint(index, doc: doc, inserting: true)
      let point = try coastRow(x: x, y: y, kind: kind, height: height)
      try doc.modify([.key("coast")]) { c in
        var a = c.array ?? []
        a.insert(point, at: index)
        c = .array(a)
      }
    case let .removeCoastPoint(index):
      try coastPoint(index, doc: doc, inserting: false)
      guard (doc["coast"]?.array?.count ?? 0) > minimumCoast else { throw EditError("the coast keeps at least \(minimumCoast) points") }
      try remove(at: index, from: "coast", in: &doc)
    case let .setCoastPoint(index, kind, height):
      try coastPoint(index, doc: doc, inserting: false)
      let v = doc["coast"]!.array![index].array ?? []
      let row = try coastRow(x: v[0].number ?? 0, y: v[1].number ?? 0, kind: kind ?? v[2].string ?? "",
                             height: height ?? (v.count > 3 ? v[3].number : nil))
      try doc.modify([.key("coast"), .index(index)]) { $0 = row }

    case let .addFlat(name, x, y, inner, outer, level):
      guard !name.isEmpty else { throw EditError("a flat needs a name") }
      try checkPoint(x, y)
      guard inner >= 0, outer > inner, level.isFinite else { throw EditError("a flat's outer reach is past its inner, km, and its level a height") }
      try append(.object([("name", .string(name)), ("x", .number(x)), ("y", .number(y)), ("inner", .number(inner)), ("outer", .number(outer)),
                          ("level", .number(level))]), to: "flats", in: &doc)
    case let .removeFlat(pick):
      try remove(at: try find(pick, in: doc["flats"]?.array ?? [], what: "flat"), from: "flats", in: &doc)
    case let .addLake(name, level, polygon):
      guard !name.isEmpty else { throw EditError("a lake needs a name") }
      guard polygon.count >= 3 else { throw EditError("a lake needs at least three corners") }
      for p in polygon { try checkPoint(p[0], p[1]) }
      guard level.isFinite else { throw EditError("a lake's level is its water's height, metres") }
      try append(.object([("name", .string(name)), ("level", .number(level)), ("polygon", .array(polygon.map { .numbers(Array($0.prefix(2))) }))]),
                 to: "lakes", in: &doc)
    case let .removeLake(pick):
      try remove(at: try find(pick, in: doc["lakes"]?.array ?? [], what: "lake"), from: "lakes", in: &doc)
    case let .addIslet(name, coast):
      guard !name.isEmpty else { throw EditError("an islet needs a name") }
      guard !(doc["islets"]?.array ?? []).contains(where: { $0["name"]?.string == name }) else { throw EditError("there's already an islet \(name)") }
      guard coast.count >= 3 else { throw EditError("an islet's coast needs at least three points") }
      for c in coast { try checkPoint(c.x, c.y) }
      let rows = try coast.map { try coastRow(x: $0.x, y: $0.y, kind: $0.kind, height: $0.height) }
      try append(.object([("name", .string(name)), ("coast", .array(rows))]), to: "islets", in: &doc)
    case let .removeIslet(pick):
      try remove(at: try find(pick, in: doc["islets"]?.array ?? [], what: "islet"), from: "islets", in: &doc)
      if doc["islets"]?.array?.isEmpty == true { doc["islets"] = nil }

    case let .addRidge(name, line, slope):
      guard !name.isEmpty else { throw EditError("a ridge needs a name") }
      guard !line.isEmpty, line.allSatisfy({ $0.count == 3 }) else { throw EditError("a ridge's line is [[x, y, crest m], …]") }
      for p in line { try checkPoint(p[0], p[1]) }
      guard slope.isFinite, slope > 0 else { throw EditError("slope is metres of fall a km, more than 0") }
      try append(.object([("name", .string(name)), ("slope", .number(slope)), ("line", .array(line.map { .numbers($0) }))]),
                 to: "ridges", in: &doc)
    case let .removeRidge(pick):
      try remove(at: try find(pick, in: doc["ridges"]?.array ?? [], what: "ridge"), from: "ridges", in: &doc)
    }
  }
}
