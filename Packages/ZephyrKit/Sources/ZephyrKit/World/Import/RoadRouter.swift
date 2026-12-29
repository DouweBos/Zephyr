import Foundation

nonisolated public enum RouteBuildError: LocalizedError, Equatable {
  case noRoad
  case tooFar
  case noWay
  case tooManyTiles

  public var errorDescription: String? {
    switch self {
    case .noRoad: "There's no road Zephyr can ride near there. Click closer to a road."
    case .tooFar: "Those points are too far apart to route in one go. Add a point in between."
    case .noWay: "Couldn't find a rideable road between those points. Try a point on another road."
    case .tooManyTiles: "That's as much map as one route can download. Build this route, then start another."
    }
  }
}

/// Routes the rider's points along the map's rideable roads, and serves the builder's map: OpenFreeMap's vector
/// tiles and the terrain tiles through `MapTileSource`, at most four requests at a time across everything it
/// fetches, and no more than `MapTileSource.maxTiles` distinct tiles in one builder session.
public actor RoadRouter {
  public struct Point: Hashable, Sendable {
    public let lat: Double, lon: Double

    public init(lat: Double, lon: Double) {
      self.lat = lat
      self.lon = lon
    }
  }

  /// The roads from one point to the next.
  public struct Leg: Hashable, Sendable {
    public let points: [Point]
    public let lengthM: Double
  }

  /// Roads come from zoom 14, where OpenMapTiles carries every lane, track and cycleway.
  public static let zoom = 14, terrainZoom = 12
  /// A clicked point moves onto the nearest rideable road this close.
  public static let snapM = 500.0
  /// A leg searches the map this far round its two points: the larger of a fixed margin and a share of its length.
  public static let legMarginM = 1500.0, legMarginShare = 0.3
  /// More tiles than this for one leg asks the rider for a point in between.
  public static let maxLegTiles = 400
  /// What the builder's map draws.
  public static let mapLayers: Set<String> = ["water", "waterway", "landcover", "landuse", "park", "transportation",
                                              "building", "place"]

  let source: MapTileSource
  private var template: String?
  private var roads: [MapTile: [RoadLine]] = [:]
  private var terrain: [MapTile: TerrainTile] = [:]
  /// Every distinct tile asked for this session, map and terrain apart, against OpenFreeMap's limit.
  private var asked = Set<String>()
  private let gate = Gate(permits: MapTileSource.parallel)

  public init(source: MapTileSource) {
    self.source = source
  }

  public var tilesUsed: Int { asked.count }

  /// The nearest point on a rideable road to `p`.
  public func snap(_ p: Point) async throws -> Point {
    let frame = GeoFrame(lat: p.lat, lon: p.lon)
    var graph = try await graph(frame: frame, around: [(0, 0)], margin: Self.snapM)
    guard let n = graph.attach(x: 0, y: 0, within: Self.snapM) else { throw RouteBuildError.noRoad }
    let q = graph.point(n), ll = frame.latLon(x: q.x, y: q.y)
    return Point(lat: ll.lat, lon: ll.lon)
  }

  /// The cheapest way along rideable roads from `a` to `b`, each moved onto its nearest road first.
  public func route(from a: Point, to b: Point) async throws -> Leg {
    let frame = GeoFrame(lat: a.lat, lon: a.lon), end = frame.xy(lat: b.lat, lon: b.lon)
    let margin = max(Self.legMarginM, hypot(end.x, end.y) * Self.legMarginShare)
    var graph = try await graph(frame: frame, around: [(0, 0), end], margin: margin)
    guard let from = graph.attach(x: 0, y: 0, within: Self.snapM),
          let to = graph.attach(x: end.x, y: end.y, within: Self.snapM) else { throw RouteBuildError.noRoad }
    guard let path = graph.path(from: from, to: to) else { throw RouteBuildError.noWay }
    let xy = path.map(graph.point)
    let length = zip(xy, xy.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
    return Leg(points: xy.map { frame.latLon(x: $0.x, y: $0.y) }.map { Point(lat: $0.lat, lon: $0.lon) }, lengthM: length)
  }

  /// The road's heights at each point, from the terrain as an island's road without file heights takes them.
  public func heights(_ points: [Point]) async throws -> [Double] {
    let tiles = Set(points.map { MapTile(lat: $0.lat, lon: $0.lon, zoom: Self.terrainZoom) }).sorted()
    let missing = tiles.filter { terrain[$0] == nil }
    try reserve(missing.map { "t\($0.z)/\($0.x)/\($0.y)" })
    let source = source
    for (tile, value) in try await fetchAll(missing, { try await source.terrainTile($0) }) { terrain[tile] = value }
    let ground = points.map { p in
      terrain[MapTile(lat: p.lat, lon: p.lon, zoom: Self.terrainZoom)]?.height(lat: p.lat, lon: p.lon)
    }
    return IslandBuilder.terrainHeights(ground)
  }

  /// A tile of the builder's map, decoded to what it draws; nil where the map has none (open sea).
  public func mapTile(_ tile: MapTile) async throws -> VectorTile? {
    try reserve(["v\(tile.z)/\(tile.x)/\(tile.y)"])
    let template = try await vectorTemplate(), source = source
    return try await gate.withPermit {
      try Task.checkCancellation()
      return try await source.vectorTile(tile, template: template, layers: Self.mapLayers)
    }
  }

  /// The roads round some local points, as a graph in `frame`.
  private func graph(frame: GeoFrame, around points: [(x: Double, y: Double)], margin: Double) async throws -> RoadGraph {
    let sw = frame.latLon(x: points.map(\.x).min()! - margin, y: points.map(\.y).min()! - margin)
    let ne = frame.latLon(x: points.map(\.x).max()! + margin, y: points.map(\.y).max()! + margin)
    let tiles = MapTile.covering(south: sw.lat, west: sw.lon, north: ne.lat, east: ne.lon, zoom: Self.zoom)
    guard tiles.count <= Self.maxLegTiles else { throw RouteBuildError.tooFar }
    let missing = tiles.filter { roads[$0] == nil }
    try reserve(missing.map { "v\($0.z)/\($0.x)/\($0.y)" })
    if !missing.isEmpty {
      let template = try await vectorTemplate(), source = source
      let loaded = try await fetchAll(missing) { tile in
        try await source.vectorTile(tile, template: template, layers: ["transportation"]).map { RoadLine.lines(in: tile, $0) }
      }
      for tile in missing { roads[tile] = loaded[tile] ?? [] }
    }
    return RoadGraph(frame: frame, lines: tiles.flatMap { roads[$0] ?? [] })
  }

  private func vectorTemplate() async throws -> String {
    if let template { return template }
    let source = source
    let fetched = try await gate.withPermit { try await source.vectorTemplate() }
    template = fetched
    return fetched
  }

  /// Counts tiles against the session's limit before any is fetched.
  private func reserve(_ keys: [String]) throws {
    let fresh = Set(keys).subtracting(asked)
    guard asked.count + fresh.count <= MapTileSource.maxTiles else { throw RouteBuildError.tooManyTiles }
    asked.formUnion(fresh)
  }

  /// Loads tiles through the shared gate, so the builder's map and its routing together stay within four requests.
  private func fetchAll<T: Sendable>(_ tiles: [MapTile],
                                     _ load: @escaping @Sendable (MapTile) async throws -> T?) async throws -> [MapTile: T] {
    let gate = gate
    return try await withThrowingTaskGroup(of: (MapTile, T?).self) { group in
      for tile in tiles {
        group.addTask {
          try await gate.withPermit {
            try Task.checkCancellation()
            return (tile, try await load(tile))
          }
        }
      }
      var out: [MapTile: T] = [:]
      for try await (tile, value) in group { out[tile] = value }
      return out
    }
  }
}

/// A counting semaphore for async work.
actor Gate {
  private var free: Int
  private var waiting: [CheckedContinuation<Void, Never>] = []

  init(permits: Int) { free = permits }

  func enter() async {
    if free > 0 {
      free -= 1
      return
    }
    await withCheckedContinuation { waiting.append($0) }
  }

  func leave() {
    if waiting.isEmpty { free += 1 } else { waiting.removeFirst().resume() }
  }

  nonisolated func withPermit<T: Sendable>(_ body: @Sendable () async throws -> T) async throws -> T {
    await enter()
    do {
      let value = try await body()
      await leave()
      return value
    } catch {
      await leave()
      throw error
    }
  }
}
