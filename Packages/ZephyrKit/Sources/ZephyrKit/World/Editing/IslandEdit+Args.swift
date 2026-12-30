import Foundation

/// Edits to and from their command name and JSON arguments, as the CLI, the MCP tools and the CLI's journal spell them.
nonisolated extension IslandEdit {
  public typealias EditError = IslandEditor.EditError

  /// Reads arguments, naming what's missing or the wrong shape.
  struct Args {
    let node: DesignJSON
    let command: String

    func has(_ key: String) -> Bool { node[key].map { !$0.isNull } ?? false }

    func string(_ key: String) throws -> String {
      guard let v = node[key]?.string else { throw EditError("\(command) needs \(key) (a string)") }
      return v
    }
    func optionalString(_ key: String) throws -> String? { has(key) ? try string(key) : nil }

    func number(_ key: String) throws -> Double {
      guard let v = node[key]?.number, v.isFinite else { throw EditError("\(command) needs \(key) (a number)") }
      return v
    }
    func optionalNumber(_ key: String) throws -> Double? { has(key) ? try number(key) : nil }

    func integer(_ key: String) throws -> Int {
      let v = try number(key)
      guard v == v.rounded() else { throw EditError("\(key) is a whole number") }
      return Int(v)
    }

    func optionalBool(_ key: String) throws -> Bool? {
      guard has(key) else { return nil }
      guard let b = node[key]?.bool else { throw EditError("\(key) is true or false") }
      return b
    }

    func coastRows(_ key: String) throws -> [CoastRow] {
      guard let list = node[key]?.array else { throw EditError("\(command) needs \(key) (a list of [x, y, kind, cliff height?] points)") }
      return try list.map { p in
        guard let v = p.array, v.count >= 3, let x = v[0].number, let y = v[1].number, let kind = v[2].string else {
          throw EditError("each point in \(key) is [x, y, kind] or [x, y, \"cliff\", height]")
        }
        return CoastRow(x: x, y: y, kind: kind, height: v.count > 3 ? v[3].number : nil)
      }
    }

    func point(_ key: String) throws -> (Double, Double) {
      guard let v = node[key]?.numbers, v.count == 2 else { throw EditError("\(key) is [x, y] in km") }
      return (v[0], v[1])
    }

    func points(_ key: String, required: Bool = true) throws -> [[Double]] {
      guard let list = node[key]?.array else {
        if required { throw EditError("\(command) needs \(key) (a list of [x, y] points in km)") }
        return []
      }
      return try list.map { p in
        guard let v = p.numbers, v.count == p.array?.count, v.count >= 2 else { throw EditError("each point in \(key) is [x, y, …] numbers") }
        return v
      }
    }

    func pick(_ key: String) throws -> Pick {
      if let n = node[key]?.number, n == n.rounded() { return .index(Int(n)) }
      if let s = node[key]?.string { return Int(s).map(Pick.index) ?? .name(s) }
      throw EditError("\(command) needs \(key) (an index or a name)")
    }

    func roadSettings() throws -> RoadSettings {
      var s = RoadSettings()
      s.roadClass = try optionalString("class")
      s.radius = try optionalNumber("radius")
      s.wiggle = try optionalNumber("wiggle")
      s.grade = try optionalString("grade")
      s.maxGrade = try optionalNumber("maxGrade")
      s.lift = try optionalNumber("lift")
      s.reach = try optionalNumber("reach")
      s.smoothing = try optionalNumber("smoothing")
      s.patched = try optionalBool("patched")
      return s
    }

    func regionSettings() throws -> RegionSettings {
      var s = RegionSettings()
      s.name = try optionalString("name")
      s.biome = try optionalString("biome")
      s.base = try optionalNumber("base")
      s.relief = try optionalNumber("relief")
      s.scale = try optionalNumber("scale")
      s.forest = try optionalNumber("forest")
      s.weight = try optionalNumber("weight")
      return s
    }

    func spot() throws -> Spot {
      if has("road") { return .road(try string("road"), fraction: try optionalNumber("fraction") ?? 0.5, side: try optionalNumber("side") ?? 0) }
      if has("moored") {
        let p = try point("moored")
        return .moored(x: p.0, y: p.1)
      }
      if has("point") {
        let p = try point("point")
        return .point(x: p.0, y: p.1)
      }
      throw EditError("\(command) needs point, moored or road")
    }

    /// Unknown keys are a typo an agent should hear about.
    func checkKeys(_ allowed: [String]) throws {
      for key in node.members?.map(\.key) ?? [] where !allowed.contains(key) {
        throw EditError("\(command) has no argument \(key); it takes \(allowed.joined(separator: ", "))")
      }
    }
  }

  /// The edit a command and its arguments spell.
  public init(command: String, args: DesignJSON) throws {
    guard let spec = IslandCommand.named(command), spec.kind == .edit else { throw EditError("no edit called \(command)") }
    let a = Args(node: args.members == nil ? .object([]) : args, command: spec.name)
    try a.checkKeys(spec.params.map(\.name))
    switch spec.name {
    case "add-junction":
      self = .addJunction(id: try a.string("id"), name: try a.string("name"), x: try a.number("x"), y: try a.number("y"),
                          elevation: try a.optionalNumber("elevation"))
    case "move-junction": self = .moveJunction(try a.string("junction"), x: try a.number("x"), y: try a.number("y"))
    case "rename-junction": self = .renameJunction(try a.string("junction"), name: try a.string("name"))
    case "set-junction-elevation":
      guard args["elevation"] != nil else { throw EditError("set-junction-elevation needs elevation (metres, or null)") }
      self = .setJunctionElevation(try a.string("junction"), elevation: try a.optionalNumber("elevation"))
    case "remove-junction": self = .removeJunction(try a.string("junction"))
    case "add-road":
      self = .addRoad(name: try a.string("name"), from: try a.string("from"), to: try a.string("to"),
                      path: try a.points("path", required: false), settings: try a.roadSettings())
    case "remove-road": self = .removeRoad(try a.string("road"))
    case "set-road":
      var s = try a.roadSettings()
      s.name = try a.optionalString("name")
      s.from = try a.optionalString("from")
      s.to = try a.optionalString("to")
      self = .setRoad(try a.string("road"), s)
    case "move-road-point":
      self = .moveRoadPoint(road: try a.string("road"), index: try a.integer("index"), x: try a.number("x"), y: try a.number("y"))
    case "insert-road-point":
      self = .insertRoadPoint(road: try a.string("road"), index: try a.integer("index"), x: try a.number("x"), y: try a.number("y"),
                              radius: try a.optionalNumber("radius"))
    case "remove-road-point": self = .removeRoadPoint(road: try a.string("road"), index: try a.integer("index"))
    case "set-road-point":
      self = .setRoadPoint(road: try a.string("road"), index: try a.integer("index"), radius: try a.optionalNumber("radius"),
                           pin: try a.optionalNumber("pin"))
    case "paint-region": self = .paintRegion(polygon: try a.points("polygon"), settings: try a.regionSettings())
    case "set-region": self = .setRegion(try a.pick("region"), try a.regionSettings())
    case "remove-region": self = .removeRegion(try a.pick("region"))
    case "move-region-point":
      self = .moveRegionPoint(try a.pick("region"), index: try a.integer("index"), x: try a.number("x"), y: try a.number("y"))
    case "insert-region-point":
      self = .insertRegionPoint(try a.pick("region"), index: try a.integer("index"), x: try a.number("x"), y: try a.number("y"))
    case "remove-region-point": self = .removeRegionPoint(try a.pick("region"), index: try a.integer("index"))
    case "set-town": self = .setTown(junction: try a.string("junction"), kind: try a.string("kind"))
    case "remove-town": self = .removeTown(junction: try a.string("junction"))
    case "set-centre": self = .setCentre(junction: try a.string("junction"), paving: try a.string("paving"), metres: try a.number("metres"))
    case "add-landmark":
      self = .addLandmark(kind: try a.string("kind"), name: try a.string("name"), spot: try a.spot(), heading: try a.optionalNumber("heading"))
    case "move-landmark": self = .moveLandmark(try a.pick("landmark"), spot: try a.spot(), heading: try a.optionalNumber("heading"))
    case "remove-landmark": self = .removeLandmark(try a.pick("landmark"))
    case "set-bridge":
      var s = BridgeSettings()
      s.bridgehead = try a.optionalString("bridgehead")
      if a.has("foot") {
        let p = try a.point("foot")
        s.foot = [p.0, p.1]
      }
      s.heading = try a.optionalNumber("heading")
      s.kind = try a.optionalString("kind")
      s.name = try a.optionalString("name")
      if args["footElevation"] != nil { s.footElevation = .some(try a.optionalNumber("footElevation")) }
      self = .setBridge(island: try a.string("island"), s)
    case "move-coast-point": self = .moveCoastPoint(index: try a.integer("index"), x: try a.number("x"), y: try a.number("y"))
    case "insert-coast-point":
      self = .insertCoastPoint(index: try a.integer("index"), x: try a.number("x"), y: try a.number("y"), kind: try a.string("kind"),
                               height: try a.optionalNumber("height"))
    case "remove-coast-point": self = .removeCoastPoint(index: try a.integer("index"))
    case "set-coast-point":
      self = .setCoastPoint(index: try a.integer("index"), kind: try a.optionalString("kind"), height: try a.optionalNumber("height"))
    case "add-flat":
      self = .addFlat(name: try a.string("name"), x: try a.number("x"), y: try a.number("y"), inner: try a.number("inner"),
                      outer: try a.number("outer"), level: try a.number("level"))
    case "remove-flat": self = .removeFlat(try a.pick("flat"))
    case "add-lake": self = .addLake(name: try a.string("name"), level: try a.number("level"), polygon: try a.points("polygon"))
    case "remove-lake": self = .removeLake(try a.pick("lake"))
    case "add-islet": self = .addIslet(name: try a.string("name"), coast: try a.coastRows("coast"))
    case "remove-islet": self = .removeIslet(try a.pick("islet"))
    case "add-ridge": self = .addRidge(name: try a.string("name"), line: try a.points("line"), slope: try a.number("slope"))
    case "remove-ridge": self = .removeRidge(try a.pick("ridge"))
    default: throw EditError("no edit called \(command)")
    }
  }

  /// The command's name, as the CLI spells it.
  public var command: String {
    switch self {
    case .addJunction: "add-junction"
    case .moveJunction: "move-junction"
    case .renameJunction: "rename-junction"
    case .setJunctionElevation: "set-junction-elevation"
    case .removeJunction: "remove-junction"
    case .addRoad: "add-road"
    case .removeRoad: "remove-road"
    case .setRoad: "set-road"
    case .moveRoadPoint: "move-road-point"
    case .insertRoadPoint: "insert-road-point"
    case .removeRoadPoint: "remove-road-point"
    case .setRoadPoint: "set-road-point"
    case .paintRegion: "paint-region"
    case .setRegion: "set-region"
    case .removeRegion: "remove-region"
    case .moveRegionPoint: "move-region-point"
    case .insertRegionPoint: "insert-region-point"
    case .removeRegionPoint: "remove-region-point"
    case .setTown: "set-town"
    case .removeTown: "remove-town"
    case .setCentre: "set-centre"
    case .addLandmark: "add-landmark"
    case .moveLandmark: "move-landmark"
    case .removeLandmark: "remove-landmark"
    case .setBridge: "set-bridge"
    case .moveCoastPoint: "move-coast-point"
    case .insertCoastPoint: "insert-coast-point"
    case .removeCoastPoint: "remove-coast-point"
    case .setCoastPoint: "set-coast-point"
    case .addRidge: "add-ridge"
    case .removeRidge: "remove-ridge"
    case .addFlat: "add-flat"
    case .removeFlat: "remove-flat"
    case .addLake: "add-lake"
    case .removeLake: "remove-lake"
    case .addIslet: "add-islet"
    case .removeIslet: "remove-islet"
    }
  }

  /// Its arguments, read back by `init(command:args:)`.
  public var args: DesignJSON {
    var o = DesignJSON.object([])
    func put(_ key: String, _ value: DesignJSON?) { if let value { o[key] = value } }
    func num(_ v: Double?) -> DesignJSON? { v.map { .number($0) } }
    func str(_ v: String?) -> DesignJSON? { v.map { .string($0) } }
    func pick(_ p: Pick) -> DesignJSON { switch p { case let .index(i): .number(Double(i)); case let .name(n): .string(n) } }
    func road(_ s: RoadSettings) {
      put("name", str(s.name)); put("from", str(s.from)); put("to", str(s.to)); put("class", str(s.roadClass))
      put("radius", num(s.radius)); put("wiggle", num(s.wiggle)); put("grade", str(s.grade)); put("maxGrade", num(s.maxGrade))
      put("lift", num(s.lift)); put("reach", num(s.reach)); put("smoothing", num(s.smoothing)); put("patched", s.patched.map { .bool($0) })
    }
    func region(_ s: RegionSettings) {
      put("name", str(s.name)); put("biome", str(s.biome)); put("base", num(s.base)); put("relief", num(s.relief))
      put("scale", num(s.scale)); put("forest", num(s.forest)); put("weight", num(s.weight))
    }
    func spot(_ s: Spot, _ heading: Double?) {
      switch s {
      case let .point(x, y): put("point", .numbers([x, y]))
      case let .moored(x, y): put("moored", .numbers([x, y]))
      case let .road(r, f, side): put("road", .string(r)); put("fraction", .number(f)); put("side", .number(side))
      }
      put("heading", num(heading))
    }
    switch self {
    case let .addJunction(id, name, x, y, e): put("id", str(id)); put("name", str(name)); put("x", num(x)); put("y", num(y)); put("elevation", num(e))
    case let .moveJunction(j, x, y): put("junction", str(j)); put("x", num(x)); put("y", num(y))
    case let .renameJunction(j, name): put("junction", str(j)); put("name", str(name))
    case let .setJunctionElevation(j, e): put("junction", str(j)); put("elevation", num(e) ?? .null)
    case let .removeJunction(j): put("junction", str(j))
    case let .addRoad(name, from, to, path, s):
      put("name", str(name)); put("from", str(from)); put("to", str(to)); put("path", .array(path.map { .numbers($0) }))
      road(s)
    case let .removeRoad(r): put("road", str(r))
    case let .setRoad(r, s): put("road", str(r)); road(s)
    case let .moveRoadPoint(r, i, x, y): put("road", str(r)); put("index", num(Double(i))); put("x", num(x)); put("y", num(y))
    case let .insertRoadPoint(r, i, x, y, radius):
      put("road", str(r)); put("index", num(Double(i))); put("x", num(x)); put("y", num(y)); put("radius", num(radius))
    case let .removeRoadPoint(r, i): put("road", str(r)); put("index", num(Double(i)))
    case let .setRoadPoint(r, i, radius, pin): put("road", str(r)); put("index", num(Double(i))); put("radius", num(radius)); put("pin", num(pin))
    case let .paintRegion(polygon, s): put("polygon", .array(polygon.map { .numbers($0) })); region(s)
    case let .setRegion(p, s): put("region", pick(p)); region(s)
    case let .removeRegion(p): put("region", pick(p))
    case let .moveRegionPoint(p, i, x, y): put("region", pick(p)); put("index", num(Double(i))); put("x", num(x)); put("y", num(y))
    case let .insertRegionPoint(p, i, x, y): put("region", pick(p)); put("index", num(Double(i))); put("x", num(x)); put("y", num(y))
    case let .removeRegionPoint(p, i): put("region", pick(p)); put("index", num(Double(i)))
    case let .setTown(j, kind): put("junction", str(j)); put("kind", str(kind))
    case let .removeTown(j): put("junction", str(j))
    case let .setCentre(j, paving, metres): put("junction", str(j)); put("paving", str(paving)); put("metres", num(metres))
    case let .addLandmark(kind, name, s, heading): put("kind", str(kind)); put("name", str(name)); spot(s, heading)
    case let .moveLandmark(p, s, heading): put("landmark", pick(p)); spot(s, heading)
    case let .removeLandmark(p): put("landmark", pick(p))
    case let .setBridge(island, s):
      put("island", str(island)); put("bridgehead", str(s.bridgehead)); put("foot", s.foot.map { .numbers($0) }); put("heading", num(s.heading))
      put("kind", str(s.kind)); put("name", str(s.name))
      if let e = s.footElevation { put("footElevation", num(e) ?? .null) }
    case let .moveCoastPoint(i, x, y): put("index", num(Double(i))); put("x", num(x)); put("y", num(y))
    case let .insertCoastPoint(i, x, y, kind, height):
      put("index", num(Double(i))); put("x", num(x)); put("y", num(y)); put("kind", str(kind)); put("height", num(height))
    case let .removeCoastPoint(i): put("index", num(Double(i)))
    case let .setCoastPoint(i, kind, height): put("index", num(Double(i))); put("kind", str(kind)); put("height", num(height))
    case let .addRidge(name, line, slope): put("name", str(name)); put("line", .array(line.map { .numbers($0) })); put("slope", num(slope))
    case let .removeRidge(p): put("ridge", pick(p))
    case let .addFlat(name, x, y, inner, outer, level):
      put("name", str(name)); put("x", num(x)); put("y", num(y)); put("inner", num(inner)); put("outer", num(outer)); put("level", num(level))
    case let .removeFlat(p): put("flat", pick(p))
    case let .addLake(name, level, polygon): put("name", str(name)); put("level", num(level)); put("polygon", .array(polygon.map { .numbers($0) }))
    case let .removeLake(p): put("lake", pick(p))
    case let .addIslet(name, coast):
      put("name", str(name))
      put("coast", .array(coast.map { c in .array([.number(c.x), .number(c.y), .string(c.kind)] + (c.height.map { [.number($0)] } ?? [])) }))
    case let .removeIslet(p): put("islet", pick(p))
    }
    return o
  }
}
