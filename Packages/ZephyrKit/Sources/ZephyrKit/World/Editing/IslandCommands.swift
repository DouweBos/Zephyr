import Foundation

/// The island editor's commands, one table for the CLI (`zephyr-island <name> --args '{…}'`) and the MCP tools (the
/// name with underscores): each with its arguments as a JSON schema. Edits change the design; queries read it.
nonisolated public struct IslandCommand: Sendable {
  public enum Kind: Sendable { case edit, query, session, asset }

  public struct Param: Sendable {
    public enum Shape: Sendable {
      case string, number, integer, boolean
      case oneOf([String])
      /// `[x, y]` in km.
      case point
      /// A road path: `[[x, y], [x, y, radius], [x, y, radius, pinned height], …]`.
      case path
      /// A polygon: `[[x, y], …]`, at least three.
      case polygon
      /// A number, or null to clear it.
      case nullableNumber
      /// An index (integer) or a unique name (string).
      case pick
      /// A list of `{"command": …, "args": {…}}`.
      case edits
      /// A coast ring: `[[x, y, kind], [x, y, "cliff", height], …]`, at least three.
      case coast
    }

    public let name: String
    public let shape: Shape
    public let summary: String
    public let required: Bool

    init(_ name: String, _ shape: Shape, _ summary: String, required: Bool = false) {
      self.name = name
      self.shape = shape
      self.summary = summary
      self.required = required
    }
  }

  public let name: String
  public let kind: Kind
  public let summary: String
  public let params: [Param]

  /// The MCP tool name: snake case.
  public var toolName: String { name.replacingOccurrences(of: "-", with: "_") }

  /// The arguments as a JSON schema object.
  public var schema: DesignJSON {
    let properties = params.map { p -> (String, DesignJSON) in
      var s = Self.schema(p.shape)
      s["description"] = .string(p.summary)
      return (p.name, s)
    }
    var out = DesignJSON.object([("type", .string("object")), ("properties", .object(properties))])
    let required = params.filter(\.required).map { DesignJSON.string($0.name) }
    if !required.isEmpty { out["required"] = .array(required) }
    out["additionalProperties"] = .bool(false)
    return out
  }

  static func schema(_ shape: Param.Shape) -> DesignJSON {
    let number = DesignJSON.object([("type", .string("number"))])
    switch shape {
    case .string: return .object([("type", .string("string"))])
    case .number: return number
    case .integer: return .object([("type", .string("integer"))])
    case .boolean: return .object([("type", .string("boolean"))])
    case let .oneOf(values): return .object([("type", .string("string")), ("enum", .array(values.map { .string($0) }))])
    case .point: return .object([("type", .string("array")), ("items", number), ("minItems", .number(2)), ("maxItems", .number(2))])
    case .path:
      let point = DesignJSON.object([("type", .string("array")), ("items", number), ("minItems", .number(2)), ("maxItems", .number(4))])
      return .object([("type", .string("array")), ("items", point)])
    case .polygon:
      let point = DesignJSON.object([("type", .string("array")), ("items", number), ("minItems", .number(2)), ("maxItems", .number(2))])
      return .object([("type", .string("array")), ("items", point), ("minItems", .number(3))])
    case .coast:
      let point = DesignJSON.object([("type", .string("array")), ("minItems", .number(3)), ("maxItems", .number(4))])
      return .object([("type", .string("array")), ("items", point), ("minItems", .number(3))])
    case .nullableNumber: return .object([("type", .array([.string("number"), .string("null")]))])
    case .pick: return .object([("type", .array([.string("integer"), .string("string")]))])
    case .edits:
      let edit = DesignJSON.object([
        ("type", .string("object")),
        ("properties", .object([("command", .object([("type", .string("string"))])), ("args", .object([("type", .string("object"))]))])),
        ("required", .array([.string("command")])),
      ])
      return .object([("type", .string("array")), ("items", edit)])
    }
  }

  public static func named(_ name: String) -> IslandCommand? {
    let kebab = name.replacingOccurrences(of: "_", with: "-")
    return all.first { $0.name == kebab }
  }
}

// MARK: - The table

nonisolated extension IslandCommand {
  static let roadClasses = RoadClass.allCases.map(\.rawValue)
  static let biomes = Biome.allCases.map(\.rawValue)
  static let coastKinds = AeoliaDesign.CoastKind.allCases.map(\.rawValue)
  static let roadSettings: [Param] = [
    Param("class", .oneOf(roadClasses), "Cross-section and edges: boulevard (polder main roads, town streets), country, lane, pass, coast, dyke."),
    Param("radius", .number, "Default bend radius at its corners, metres (200 if unset)."),
    Param("wiggle", .number, "Metres it wanders either side between corners, as lanes do."),
    Param("grade", .oneOf(["follow", "steady"]),
        "follow: the ground, smoothed and capped by maxGrade; steady: an even grade between its ends and pins (passes)."),
    Param("maxGrade", .number, "Steepest it may be, a fraction (0.10 = 10%); walls stay at 0.14 at most."),
    Param("lift", .number, "Metres above the ground (dykes)."),
    Param("reach", .number, "How far either side the ground is shaped to it, metres."),
    Param("smoothing", .integer, "Samples (10 m) the ground under it is averaged over each way (20 if unset)."),
    Param("patched", .boolean, "Rough patches, for quiet roads."),
  ]
  static let regionSettings: [Param] = [
    Param("name", .string, "The region's name."),
    Param("biome", .oneOf(biomes), "Its land cover: what grows and how the ground is painted."),
    Param("base", .number, "Ground level, metres."),
    Param("relief", .number, "How much it rolls above base, metres."),
    Param("scale", .number, "Width of its hills, km."),
    Param("forest", .number, "Share of it that's wooded, 0 to 1."),
    Param("weight", .number, "Its say where it overlaps other regions: 1 normally; painting defaults to 4 so the paint rules."),
  ]
  static let spot: [Param] = [
    Param("point", .point, "Where it stands, [x, y] km (x east, y north from the island's centre)."),
    Param("moored", .point, "Afloat at [x, y] km (boats)."),
    Param("road", .string, "Stand beside this road instead of at a point."),
    Param("fraction", .number, "With road: share of the way along it from its from end, 0 to 1."),
    Param("side", .number, "With road: metres right of it (negative: left)."),
    Param("heading", .number, "Radians counter-clockwise from east."),
  ]

  public static let edits: [IslandCommand] = [
    IslandCommand(name: "add-junction", kind: .edit, summary: "Add a junction (a road end, town or crossroads).", params: [
      Param("id", .string, "Lowercase id with dashes, e.g. dune-end.", required: true),
      Param("name", .string, "Its name on the map.", required: true),
      Param("x", .number, "km east of the island's centre.", required: true),
      Param("y", .number, "km north of the island's centre.", required: true),
      Param("elevation", .number, "Pin its height, metres; otherwise it sits on the ground round it."),
    ]),
    IslandCommand(name: "move-junction", kind: .edit, summary: "Move a junction; its roads and town follow.", params: [
      Param("junction", .string, "The junction's id.", required: true),
      Param("x", .number, "New km east.", required: true), Param("y", .number, "New km north.", required: true),
    ]),
    IslandCommand(name: "rename-junction", kind: .edit, summary: "Rename a junction (its id stays).", params: [
      Param("junction", .string, "The junction's id.", required: true), Param("name", .string, "Its new name.", required: true),
    ]),
    IslandCommand(name: "set-junction-elevation", kind: .edit, summary: "Pin a junction's height, or null to let it sit on the ground.", params: [
      Param("junction", .string, "The junction's id.", required: true),
      Param("elevation", .nullableNumber, "Metres, or null.", required: true),
    ]),
    IslandCommand(name: "remove-junction", kind: .edit, summary: "Remove a junction no road uses, with its town and paved centre.", params: [
      Param("junction", .string, "The junction's id.", required: true),
    ]),
    IslandCommand(name: "add-road", kind: .edit, summary: "Add a road between two junctions through its corner points.", params: [
      Param("name", .string, "A unique name.", required: true),
      Param("from", .string, "Junction id it starts at.", required: true),
      Param("to", .string, "Junction id it ends at.", required: true),
      Param("path", .path,
            "Corners between the junctions: [x, y] km, optionally [x, y, radius m] and [x, y, radius m (0 for the road's own), pinned height m]."),
    ] + roadSettings),
    IslandCommand(name: "remove-road", kind: .edit, summary: "Remove a road.", params: [Param("road", .string, "The road's name.", required: true)]),
    IslandCommand(name: "set-road", kind: .edit,
        summary: "Change a road's settings, ends or name (landmarks and streets by it follow a rename).", params: [
      Param("road", .string, "The road's name.", required: true),
      Param("name", .string, "A new name."),
      Param("from", .string, "Reconnect its start to this junction."),
      Param("to", .string, "Reconnect its end to this junction."),
    ] + roadSettings),
    IslandCommand(name: "move-road-point", kind: .edit, summary: "Drag one of a road's corner points.", params: [
      Param("road", .string, "The road's name.", required: true),
      Param("index", .integer, "The point's index in its path, from 0.", required: true),
      Param("x", .number, "New km east.", required: true), Param("y", .number, "New km north.", required: true),
    ]),
    IslandCommand(name: "insert-road-point", kind: .edit,
        summary: "Add a corner point to a road's path before index (index = count appends).", params: [
      Param("road", .string, "The road's name.", required: true),
      Param("index", .integer, "Where in its path, from 0.", required: true),
      Param("x", .number, "km east.", required: true), Param("y", .number, "km north.", required: true),
      Param("radius", .number, "This corner's bend radius, metres."),
    ]),
    IslandCommand(name: "remove-road-point", kind: .edit, summary: "Remove a corner point from a road's path.", params: [
      Param("road", .string, "The road's name.", required: true),
      Param("index", .integer, "The point's index in its path.", required: true),
    ]),
    IslandCommand(name: "set-road-point", kind: .edit, summary: "Set a corner's bend radius or pin the road's height there.", params: [
      Param("road", .string, "The road's name.", required: true),
      Param("index", .integer, "The point's index in its path.", required: true),
      Param("radius", .number, "Bend radius, metres (0: the road's own)."),
      Param("pin", .number, "Height the road passes this corner at, metres (0: none)."),
    ]),
    IslandCommand(name: "paint-region", kind: .edit,
        summary: "Paint land cover: a new region over a polygon; unset ground settings come from the region under its middle.", params: [
      Param("polygon", .polygon, "Its corners, [[x, y], …] km.", required: true),
    ] + regionSettings),
    IslandCommand(name: "set-region", kind: .edit, summary: "Change a region's land cover or ground.", params: [
      Param("region", .pick, "Its index in the design or its name.", required: true),
    ] + regionSettings),
    IslandCommand(name: "remove-region", kind: .edit, summary: "Remove a region.", params: [Param("region", .pick, "Its index or name.",
        required: true)]),
    IslandCommand(name: "move-region-point", kind: .edit, summary: "Drag a corner of a region.", params: [
      Param("region", .pick, "Its index or name.", required: true), Param("index", .integer, "The corner.", required: true),
      Param("x", .number, "New km east.", required: true), Param("y", .number, "New km north.", required: true),
    ]),
    IslandCommand(name: "insert-region-point", kind: .edit, summary: "Add a corner to a region before index.", params: [
      Param("region", .pick, "Its index or name.", required: true), Param("index", .integer, "Where, from 0.", required: true),
      Param("x", .number, "km east.", required: true), Param("y", .number, "km north.", required: true),
    ]),
    IslandCommand(name: "remove-region-point", kind: .edit, summary: "Remove a corner from a region (it keeps three).", params: [
      Param("region", .pick, "Its index or name.", required: true), Param("index", .integer, "The corner.", required: true),
    ]),
    IslandCommand(name: "set-town", kind: .edit, summary: "Place a town at a junction, or change its kind; move it with move-junction.", params: [
      Param("junction", .string, "The junction's id.", required: true),
      Param("kind", .oneOf(Town.Kind.allCases.map(\.rawValue)), "harbour, market, village or hamlet.", required: true),
    ]),
    IslandCommand(name: "remove-town", kind: .edit, summary: "Remove the town at a junction.", params: [Param("junction", .string,
        "The junction's id.", required: true)]),
    IslandCommand(name: "set-centre", kind: .edit, summary: "Pave a town's centre round its junction; metres 0 removes it.", params: [
      Param("junction", .string, "The junction's id.", required: true),
      Param("paving", .oneOf(["cobbles", "bricks"]), "What it's paved with.", required: true),
      Param("metres", .number, "How far along each road out of it.", required: true),
    ]),
    IslandCommand(name: "add-landmark", kind: .edit, summary: "Place a landmark at a point, moored, or beside a road.", params: [
      Param("kind", .oneOf(IslandEditor.placeableLandmarks), "What it is.", required: true),
      Param("name", .string, "Its name.", required: true),
    ] + spot),
    IslandCommand(name: "move-landmark", kind: .edit, summary: "Move a landmark to a point, mooring or road spot.", params: [
      Param("landmark", .pick, "Its index or unique name.", required: true),
    ] + spot),
    IslandCommand(name: "remove-landmark", kind: .edit, summary: "Remove a landmark.", params: [Param("landmark", .pick,
        "Its index or unique name.", required: true)]),
    IslandCommand(name: "set-bridge", kind: .edit,
        summary: "Re-anchor a climb island's bridge: its bridgehead junction, the island's foot and heading.", params: [
      Param("island", .oneOf(ClimbIsland.placements.map(\.id)), "The climb island.", required: true),
      Param("bridgehead", .string, "Junction id the bridge leaves from."),
      Param("foot", .point, "Where the climb's foot lies, [x, y] km, out at sea."),
      Param("heading", .number, "Which way the climb sets off, degrees counter-clockwise from east, away from the bridge."),
      Param("kind", .oneOf(BridgeKind.allCases.map(\.rawValue)), "The bridge's build."),
      Param("name", .string, "The bridge's name."),
      Param("footElevation", .nullableNumber, "The foot's height, metres; null keeps the climb's real heights."),
    ]),
    IslandCommand(name: "move-coast-point", kind: .edit, summary: "Drag a point of the coast; the land grows or shrinks with it.", params: [
      Param("index", .integer, "The point's index round the coast, from 0 (see coast).", required: true),
      Param("x", .number, "New km east.", required: true), Param("y", .number, "New km north.", required: true),
    ]),
    IslandCommand(name: "insert-coast-point", kind: .edit, summary: "Add a point to the coast before index (index = count appends).", params: [
      Param("index", .integer, "Where round the coast, from 0.", required: true),
      Param("x", .number, "km east.", required: true), Param("y", .number, "km north.", required: true),
      Param("kind", .oneOf(coastKinds), "How the land meets the sea from here: beach, cliff, dyke, dune or flat (harbour fronts).",
            required: true),
      Param("height", .number, "A cliff's height above the sea, metres (cliffs only)."),
    ]),
    IslandCommand(name: "remove-coast-point", kind: .edit, summary: "Remove a point from the coast (it keeps eight).", params: [
      Param("index", .integer, "The point's index.", required: true),
    ]),
    IslandCommand(name: "set-coast-point", kind: .edit, summary: "Change how the land meets the sea at a coast point: its kind or cliff height.",
        params: [
      Param("index", .integer, "The point's index.", required: true),
      Param("kind", .oneOf(coastKinds), "beach, cliff, dyke, dune or flat."),
      Param("height", .number, "A cliff's height above the sea, metres."),
    ]),
    IslandCommand(name: "add-flat", kind: .edit, summary: "Level the ground round a point, for a town or harbour.", params: [
      Param("name", .string, "Its name.", required: true),
      Param("x", .number, "km east.", required: true), Param("y", .number, "km north.", required: true),
      Param("inner", .number, "Flat out to here, km.", required: true),
      Param("outer", .number, "Back to the land by here, km.", required: true),
      Param("level", .number, "The flat's height, metres.", required: true),
    ]),
    IslandCommand(name: "remove-flat", kind: .edit, summary: "Remove a flat.", params: [
      Param("flat", .pick, "Its index or unique name.", required: true),
    ]),
    IslandCommand(name: "add-lake", kind: .edit, summary: "Fill a hollow with still water; its shore rises gently from it.", params: [
      Param("name", .string, "Its name.", required: true),
      Param("level", .number, "The water's height, metres.", required: true),
      Param("polygon", .polygon, "Its shore, [[x, y], …] km.", required: true),
    ]),
    IslandCommand(name: "remove-lake", kind: .edit, summary: "Remove a lake.", params: [
      Param("lake", .pick, "Its index or unique name.", required: true),
    ]),
    IslandCommand(name: "add-islet", kind: .edit,
        summary: "Raise an islet off the coast, a ring of coast points of its own; laid over the coast it joins the island (a causeway).",
        params: [
      Param("name", .string, "Its name.", required: true),
      Param("coast", .coast, "Its shore round it, [[x, y, kind], [x, y, \"cliff\", height m], …] km: beach, cliff, dyke, dune or flat.",
            required: true),
    ]),
    IslandCommand(name: "remove-islet", kind: .edit, summary: "Remove an islet.", params: [
      Param("islet", .pick, "Its index or unique name.", required: true),
    ]),
    IslandCommand(name: "add-ridge", kind: .edit,
        summary: "Raise a ridge or knoll: the ground rises to its crest line and falls away on its flanks.", params: [
      Param("name", .string, "Its name.", required: true),
      Param("line", .path, "Its crest, [[x, y, crest m], …] km and metres; one point makes a knoll.", required: true),
      Param("slope", .number, "How steeply its flanks fall, metres a km (Beacon Hill's knoll 150, the Vent ridge 500).", required: true),
    ]),
    IslandCommand(name: "remove-ridge", kind: .edit, summary: "Remove a ridge or knoll.", params: [
      Param("ridge", .pick, "Its index or unique name.", required: true),
    ]),
  ]

  public static let queries: [IslandCommand] = [
    IslandCommand(name: "summary", kind: .query, summary: "Counts, total road, the routes and any problems: start here.", params: []),
    IslandCommand(name: "list", kind: .query, summary: "List junctions, roads, regions, landmarks, towns, bridges or islets with their indexes.", params: [
      Param("what", .oneOf(["junctions", "roads", "regions", "landmarks", "towns", "bridges", "islets"]), "Which.", required: true),
    ]),
    IslandCommand(name: "show-road", kind: .query,
        summary: "A road's design, length, climbing, steepest grade and the routes and segments on it.", params: [
      Param("road", .string, "The road's name.", required: true),
    ]),
    IslandCommand(name: "routes", kind: .query, summary: "Every route's length and climbing, and what changed since the design was opened.",
        params: []),
    IslandCommand(name: "profile", kind: .query,
        summary: "Elevation profile of a road or route: [distance m, road m, ground m] every step metres.", params: [
      Param("road", .string, "A road's name."), Param("route", .string, "Or a route's id."),
      Param("step", .number, "Metres between points (100 if unset)."),
    ]),
    IslandCommand(name: "coast", kind: .query, summary: "The coast's points in order round the island: index, [x, y] km, kind and cliff height.",
        params: []),
    IslandCommand(name: "validate", kind: .query,
        summary: "Check the design: roads joined and rideable, routes resolving, climbs intact, landmarks clear.", params: []),
    IslandCommand(name: "diff", kind: .query,
        summary: "The lines of aeolia.json the edits changed, as a unified diff against the design as opened.", params: []),
    IslandCommand(name: "render", kind: .query,
        summary: "Draw the design (relief, land cover, water, roads, junctions, landmarks) as a PNG; MCP returns the image.", params: [
      Param("out", .string, "PNG path to write (a temporary file if unset)."),
      Param("center", .point, "Middle of the view, [x, y] km (the whole island if unset)."),
      Param("span", .number, "Width of the view, km."),
      Param("size", .integer, "Width in pixels (800 if unset)."),
      Param("highlight", .string, "A road or route id to draw over the rest."),
    ]),
  ]

  public static let session: [IslandCommand] = [
    IslandCommand(name: "batch", kind: .session, summary: "Make several edits as one: all or none.", params: [
      Param("edits", .edits, "[{\"command\": \"move-road-point\", \"args\": {…}}, …]", required: true),
    ]),
    IslandCommand(name: "undo", kind: .session, summary: "Undo the last edit.", params: []),
    IslandCommand(name: "redo", kind: .session, summary: "Redo the last undone edit.", params: []),
    IslandCommand(name: "history", kind: .session, summary: "The edits that can be undone and redone.", params: []),
    IslandCommand(name: "save", kind: .session,
        summary: "Write the design to its file (edits save themselves unless autosave is off), or a copy to out.", params: [
      Param("out", .string, "Another path to write a copy to."),
    ]),
    IslandCommand(name: "reload", kind: .session, summary: "Re-read the design file, dropping undo and redo: after it changed on disk.", params: []),
  ]

  /// The world's smaller models: model files listed and vetted; files and the app's code models rendered.
  public static let assets: [IslandCommand] = [
    IslandCommand(name: "assets-list", kind: .asset,
        summary: "List the world's model files (bikes, riders, spectators, animals, buildings, trees, nature, props): levels, counts, variants.",
        params: [
      Param("category", .oneOf(WorldAsset.Category.allCases.map(\.rawValue)), "Only this category."),
      Param("search", .string, "Only ids or names containing this."),
    ]),
    IslandCommand(name: "assets-show", kind: .asset,
        summary: "One asset in full: levels with triangles, vertices, size and textures, variants, animations and its checks.", params: [
      Param("id", .string, "The asset's id, as assets-list gives it (trees/broadleaf_0).", required: true),
    ]),
    IslandCommand(name: "assets-check", kind: .asset,
        summary: "Vet assets against the world's budgets: triangles and vertices per level, textures, missing levels, scale, pivot.",
        params: [
      Param("id", .string, "One asset (every asset if unset)."),
    ]),
    IslandCommand(name: "assets-snapshot", kind: .asset,
        summary: "Render an asset alone in Zephyr World (its shaders and light) as a PNG; MCP returns the image. Needs Godot.", params: [
      Param("id", .string, "A model file's id, or a code model's <kind>-<variant> (house-2, from the models message `cargo run -p meshes --example models` writes).",
            required: true),
      Param("compare", .string, "Another model file to stand beside it."),
      Param("variant", .string, "A variant by name: a spectator's gesture, an animal's pose, a rider's kit-<colour>."),
      Param("angle", .oneOf(AssetViewerSpec.angles), "Where the camera looks from (three-quarter if unset)."),
      Param("levels", .oneOf(AssetViewerSpec.levelViews), "Levels of detail to show side by side, or one (all if unset)."),
      Param("time", .oneOf(AssetViewerSpec.times), "Time of day (midday if unset)."),
      Param("weather", .oneOf(AssetViewerSpec.weathers), "Weather (clear if unset)."),
      Param("wireframe", .boolean, "Draw the triangles' edges."),
      Param("backdrop", .oneOf(["ground", "plain"]), "Stand it on grass or against the sky alone."),
      Param("size", .string, "Pixels as WIDTHxHEIGHT (960x640 if unset)."),
      Param("out", .string, "PNG path to write (a temporary file if unset)."),
    ]),
  ]

  public static let all = edits + queries + session + assets
}
