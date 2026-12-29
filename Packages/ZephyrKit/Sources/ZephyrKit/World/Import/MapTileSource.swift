import Foundation

nonisolated public enum IslandBuildError: LocalizedError, Equatable {
  case offline
  case tooManyTiles(Int)
  case noTerrain

  public var errorDescription: String? {
    switch self {
    case .offline: "Couldn't download the map for this route. Check your connection and try again."
    case .tooManyTiles: "That route covers too much ground to build in one go. Split it into shorter routes."
    case .noTerrain: "There's no elevation data for where this route goes."
    }
  }
}

/// Where an imported island's map and heights come from: OpenFreeMap's vector tiles (OpenMapTiles schema) and the
/// Terrarium terrain tiles on AWS Open Data, both free without keys. Downloads go through `HTTPTransport`, at most
/// four at a time as OpenFreeMap asks, and are kept in `cache` so a rebuild or a nearby route reads them from disk.
nonisolated public struct MapTileSource: Sendable {
  public static let openFreeMap = URL(string: "https://tiles.openfreemap.org/planet")!
  public static let terrarium = "https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png"
  /// A generic client name: OpenFreeMap asks native apps to identify themselves, and nothing personal goes with it.
  public static let userAgent = "Zephyr/1 (cycling app; imported routes)"
  public static let parallel = 4
  /// OpenFreeMap's limit for one user-started download.
  public static let maxTiles = 3000

  /// Shown wherever an imported route's island is: required by OpenMapTiles' and OpenStreetMap's licences, and by
  /// the terrain tiles' sources.
  public static let attribution = [
    "OpenFreeMap © OpenMapTiles Data from OpenStreetMap",
    "Elevation: Terrain Tiles (Mapzen, AWS Open Data): SRTM, GMTED2010 and 3DEP courtesy of the U.S. Geological Survey, "
      + "EU-DEM © Copernicus, and national sources",
  ]

  let transport: any HTTPTransport
  let cache: URL?

  public init(transport: any HTTPTransport, cache: URL? = nil) {
    self.transport = transport
    self.cache = cache
  }

  /// OpenFreeMap's current tile URL template, from its TileJSON (the planet is re-cut weekly under a new path).
  func vectorTemplate() async throws -> String {
    let data = try await fetch(Self.openFreeMap, cacheAs: nil)
    struct TileJSON: Decodable { let tiles: [String] }
    guard let data, let template = (try? JSONDecoder().decode(TileJSON.self, from: data))?.tiles.first else {
      throw IslandBuildError.offline
    }
    return template
  }

  /// Vector tiles decoded to the named layers; a tile the server doesn't have is left out.
  func vectorTiles(_ tiles: [MapTile], template: String, layers: Set<String>,
                   progress: @escaping @Sendable (Int) -> Void) async throws -> [MapTile: VectorTile] {
    try await each(tiles, progress: progress) { try await vectorTile($0, template: template, layers: layers) }
  }

  /// One vector tile, from the cache or the server; nil where the server has none.
  func vectorTile(_ tile: MapTile, template: String, layers: Set<String>?) async throws -> VectorTile? {
    let url = URL(string: Self.fill(template, tile))!
    guard let data = try await fetch(url, cacheAs: "openfreemap/\(tile.z)/\(tile.x)/\(tile.y).pbf") else { return nil }
    return try VectorTile(data, layers: layers)
  }

  func terrainTiles(_ tiles: [MapTile], progress: @escaping @Sendable (Int) -> Void) async throws -> [MapTile: TerrainTile] {
    try await each(tiles, progress: progress) { try await terrainTile($0) }
  }

  func terrainTile(_ tile: MapTile) async throws -> TerrainTile? {
    let url = URL(string: Self.fill(Self.terrarium, tile))!
    guard let data = try await fetch(url, cacheAs: "terrarium/\(tile.z)/\(tile.x)/\(tile.y).png") else { return nil }
    return try TerrainTile(tile, png: data)
  }

  static func fill(_ template: String, _ tile: MapTile) -> String {
    template.replacingOccurrences(of: "{z}", with: "\(tile.z)").replacingOccurrences(of: "{x}", with: "\(tile.x)")
      .replacingOccurrences(of: "{y}", with: "\(tile.y)")
  }

  private func each<T: Sendable>(_ tiles: [MapTile], progress: @escaping @Sendable (Int) -> Void,
                                 load: @escaping @Sendable (MapTile) async throws -> T?) async throws -> [MapTile: T] {
    var out: [MapTile: T] = [:], done = 0
    try await withThrowingTaskGroup(of: (MapTile, T?).self) { group in
      var queue = tiles[...]
      func next() {
        guard let tile = queue.popFirst() else { return }
        group.addTask { (tile, try await load(tile)) }
      }
      for _ in 0..<Self.parallel { next() }
      while let (tile, value) = try await group.next() {
        out[tile] = value
        done += 1
        progress(done)
        try Task.checkCancellation()
        next()
      }
    }
    return out
  }

  /// The body, from the cache when it's there; nil for a tile the server says doesn't exist.
  private func fetch(_ url: URL, cacheAs path: String?) async throws -> Data? {
    let file = path.flatMap { p in cache.map { $0.appendingPathComponent(p) } }
    if let file, let data = try? Data(contentsOf: file) { return data.isEmpty ? nil : data }
    var request = URLRequest(url: url, timeoutInterval: 60)
    request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
    let data: Data, response: HTTPURLResponse
    do { (data, response) = try await transport.send(request) } catch { throw IslandBuildError.offline }
    switch response.statusCode {
    case 200..<300:
      if let file {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
      }
      return data
    case 204, 403, 404:
      // Past the data's edge (open sea, beyond the poles): remembered as empty.
      if let file {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data().write(to: file, options: .atomic)
      }
      return nil
    default:
      throw IslandBuildError.offline
    }
  }
}
