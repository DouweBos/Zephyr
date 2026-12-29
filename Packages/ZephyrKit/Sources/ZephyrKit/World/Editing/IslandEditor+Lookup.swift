import Foundation

/// Finding things in the document and writing their settings.
nonisolated extension IslandEditor {
  typealias RoadSettings = IslandEdit.RoadSettings
  typealias RegionSettings = IslandEdit.RegionSettings

  static func junction(_ id: String, in doc: DesignJSON) throws -> Int {
    guard let i = doc["junctions"]?.array?.firstIndex(where: { $0["id"]?.string == id }) else {
      throw EditError("no junction \(id)")
    }
    return i
  }

  static func road(_ name: String, in doc: DesignJSON) throws -> Int {
    guard let i = doc["roads"]?.array?.firstIndex(where: { $0["name"]?.string == name }) else { throw EditError("no road called \(name)") }
    return i
  }

  static func region(_ pick: IslandEdit.Pick, in doc: DesignJSON) throws -> Int {
    try find(pick, in: doc["regions"]?.array ?? [], what: "region")
  }

  static func landmark(_ pick: IslandEdit.Pick, in doc: DesignJSON) throws -> Int {
    try find(pick, in: doc["landmarks"]?.array ?? [], what: "landmark")
  }

  static func find(_ pick: IslandEdit.Pick, in list: [DesignJSON], what: String) throws -> Int {
    switch pick {
    case let .index(i):
      guard list.indices.contains(i) else { throw EditError("no \(what) \(i): there are \(list.count)") }
      return i
    case let .name(name):
      let hits = list.indices.filter { list[$0]["name"]?.string == name }
      guard let first = hits.first else { throw EditError("no \(what) called \(name)") }
      guard hits.count == 1 else { throw EditError("\(hits.count) \(what)s are called \(name): pick one by index (\(hits))") }
      return first
    }
  }

  /// Aeolia's own things stay on its map.
  static func checkPoint(_ x: Double, _ y: Double) throws {
    let e = AeoliaLand.extent
    guard x.isFinite, y.isFinite, (e.minX / 1000...e.maxX / 1000).contains(x), (e.minY / 1000...e.maxY / 1000).contains(y) else {
      throw EditError("(\(x), \(y)) km is off Aeolia's map, \(e.minX / 1000)…\(e.maxX / 1000) east, \(e.minY / 1000)…\(e.maxY / 1000) north")
    }
  }

  static func checkPathPoint(_ p: [Double]) throws {
    guard (2...4).contains(p.count) else { throw EditError("a road point is [x, y], [x, y, radius] or [x, y, radius, pinned height]") }
    try checkPoint(p[0], p[1])
  }

  static func pathPoint(_ index: Int, road i: Int, doc: DesignJSON) throws {
    try followed(i, doc: doc)
    let road = doc["roads"]!.array![i]
    let count = road["path"]?.array?.count ?? 0
    guard (0..<count).contains(index) else {
      throw EditError("\(road["name"]?.string ?? "the road") has \(count) points (0 to \(count - 1)); \(index) isn't one")
    }
  }

  /// A road laid along the coast or a river has no points of its own to move.
  static func followed(_ i: Int, doc: DesignJSON) throws {
    let road = doc["roads"]!.array![i]
    if road["follow"] != nil {
      throw EditError("\(road["name"]?.string ?? "the road") follows the coast or a river: set its follow, or give it a path")
    }
  }

  static func polygonPoint(_ index: Int, region i: Int, doc: DesignJSON, inserting: Bool) throws {
    let count = doc["regions"]?.array?[i]["polygon"]?.array?.count ?? 0
    guard (0..<(count + (inserting ? 1 : 0))).contains(index) else { throw EditError("the region has \(count) corners; \(index) isn't one") }
  }

  /// The coast stays a closed shape round the island.
  static let minimumCoast = 8

  static func coastPoint(_ index: Int, doc: DesignJSON, inserting: Bool) throws {
    let count = doc["coast"]?.array?.count ?? 0
    guard (0..<(count + (inserting ? 1 : 0))).contains(index) else {
      throw EditError("the coast has \(count) points (0 to \(count - 1)); \(index) isn't one\(inserting ? " to insert before" : "")")
    }
  }

  /// `[x, y, kind]`, or `[x, y, "cliff", height]`: only a cliff keeps a height.
  static func coastRow(x: Double, y: Double, kind: String, height: Double?) throws -> DesignJSON {
    let kinds = AeoliaDesign.CoastKind.allCases.map(\.rawValue)
    guard kinds.contains(kind) else { throw EditError("a coast point is \(kinds.joined(separator: ", "))") }
    var row: [DesignJSON] = [.number(x), .number(y), .string(kind)]
    if kind == "cliff" {
      guard let height, height.isFinite, height > 0 else { throw EditError("a cliff needs its height above the sea, metres") }
      row.append(.number(height))
    }
    return .array(row)
  }

  static func append(_ value: DesignJSON, to key: String, in doc: inout DesignJSON) throws {
    if doc[key] == nil { doc[key] = .array([]) }
    try doc.modify([.key(key)]) { list in list = .array((list.array ?? []) + [value]) }
  }

  static func remove(at index: Int, from key: String, in doc: inout DesignJSON) throws {
    try doc.modify([.key(key)]) { list in
      var a = list.array ?? []
      a.remove(at: index)
      list = .array(a)
    }
  }

  /// Drops `[junction, …]` rows for a junction from a table such as towns or centres.
  static func removeRows(in key: String, junction id: String, doc: inout DesignJSON) throws {
    guard let rows = doc[key]?.array, rows.contains(where: { $0.array?.first?.string == id }) else { return }
    try doc.modify([.key(key)]) { $0 = .array(rows.filter { $0.array?.first?.string != id }) }
  }

  /// Landmarks and streets name the road they stand by; a renamed road takes them with it.
  static func renameReferences(from old: String, to new: String, doc: inout DesignJSON) throws {
    for key in ["landmarks", "streets"] {
      for (k, item) in (doc[key]?.array ?? []).enumerated() where item["road"]?.string == old {
        try doc.modify([.key(key), .index(k)]) { $0["road"] = .string(new) }
      }
    }
  }

  static func write(_ s: RoadSettings, into road: inout DesignJSON, renaming: Bool) throws {
    if renaming, let v = s.name { road["name"] = .string(v) }
    if let v = s.from { road["from"] = .string(v) }
    if let v = s.to { road["to"] = .string(v) }
    if let v = s.roadClass {
      guard RoadClass(rawValue: v) != nil else { throw EditError("a road class is \(RoadClass.allCases.map(\.rawValue).joined(separator: ", "))") }
      road["class"] = .string(v)
    }
    if let v = s.grade {
      guard ["follow", "steady"].contains(v) else { throw EditError("a grade is follow or steady") }
      road["grade"] = .string(v)
    }
    if let v = s.maxGrade {
      guard v > 0, v <= IslandValidation.wallLimit else { throw EditError("walls stay at 14% at most: maxGrade is 0 to 0.14") }
      road["maxGrade"] = .number(v)
    }
    for (key, value) in [("radius", s.radius), ("wiggle", s.wiggle), ("lift", s.lift), ("reach", s.reach), ("smoothing", s.smoothing)] {
      guard let value else { continue }
      guard value.isFinite, value >= 0 else { throw EditError("\(key) is a positive number") }
      road[key] = .number(key == "smoothing" ? value.rounded() : value)
    }
    if let v = s.patched { road["patched"] = .bool(v) }
  }

  static func write(_ s: RegionSettings, into region: inout DesignJSON) throws {
    if let v = s.name { region["name"] = .string(v) }
    if let v = s.biome {
      guard Biome(rawValue: v) != nil else { throw EditError("a biome is \(Biome.allCases.map(\.rawValue).joined(separator: ", "))") }
      region["biome"] = .string(v)
    }
    for (key, value) in [("base", s.base), ("relief", s.relief), ("scale", s.scale), ("forest", s.forest), ("weight", s.weight)] {
      guard let value else { continue }
      guard value.isFinite, key == "base" || value >= 0 else { throw EditError("\(key) must be a positive number") }
      if key == "forest", value > 1 { throw EditError("forest is a share, 0 to 1") }
      region[key] = .number(value)
    }
  }

  /// Painted land cover outweighs the regions it's painted over this many times.
  static let paintWeight = 4.0

  /// The region the middle of a new polygon falls in, or the default.
  static func regionUnder(_ polygon: [[Double]], doc: DesignJSON) -> DesignJSON? {
    let cx = polygon.map { $0[0] }.reduce(0, +) / Double(polygon.count)
    let cy = polygon.map { $0[1] }.reduce(0, +) / Double(polygon.count)
    let hit = (doc["regions"]?.array ?? []).last { r in
      let pts = (r["polygon"]?.array ?? []).compactMap(\.numbers).filter { $0.count >= 2 }
      return Geometry.contains(pts, x: cx, y: cy)
    }
    return hit ?? doc["default"]
  }

  static func write(_ spot: IslandEdit.Spot, heading: Double?, into mark: inout DesignJSON, doc: DesignJSON) throws {
    for key in ["point", "moored", "road", "fraction", "side", "heading"] { mark[key] = nil }
    switch spot {
    case let .point(x, y):
      try checkPoint(x, y)
      mark["point"] = .numbers([x, y])
    case let .moored(x, y):
      try checkPoint(x, y)
      mark["moored"] = .numbers([x, y])
    case let .road(name, fraction, side):
      _ = try road(name, in: doc)
      guard (0...1).contains(fraction) else { throw EditError("fraction is a share of the road, 0 to 1") }
      mark["road"] = .string(name)
      mark["fraction"] = .number(fraction)
      mark["side"] = .number(side)
    }
    if let heading { mark["heading"] = .number(heading) }
  }
}

nonisolated extension IslandEdit.RegionSettings {
  /// These settings over a region's own, for painting over it.
  init(base: DesignJSON?, over s: Self) {
    self.init()
    name = s.name
    biome = s.biome ?? base?["biome"]?.string ?? "meadow"
    self.base = s.base ?? base?["base"]?.number ?? 40
    relief = s.relief ?? base?["relief"]?.number ?? 30
    scale = s.scale ?? base?["scale"]?.number ?? 1
    forest = s.forest ?? base?["forest"]?.number ?? 0.1
    weight = s.weight ?? IslandEditor.paintWeight
  }
}

/// Plane geometry on km points.
nonisolated enum Geometry {
  static func contains(_ polygon: [[Double]], x: Double, y: Double) -> Bool {
    guard polygon.count >= 3 else { return false }
    var inside = false
    var j = polygon.count - 1
    for i in polygon.indices {
      let a = polygon[i], b = polygon[j]
      if (a[1] > y) != (b[1] > y), x < (b[0] - a[0]) * (y - a[1]) / (b[1] - a[1]) + a[0] { inside.toggle() }
      j = i
    }
    return inside
  }
}
