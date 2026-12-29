import Foundation

/// What covers the ground on a climb island, from OpenStreetMap's landuse and natural tags.
nonisolated public enum ClimbCover: UInt8, Sendable {
  case unknown = 0, grass, forest, rock, village, water
}

/// A climb's published figures, or Zephyr's measured from its road.
nonisolated public struct ClimbStats: Codable, Hashable, Sendable {
  public let lengthKm: Double
  public let gainM: Double
  public let averagePct: Double
  public let maxPct: Double
  public let source: String?
}

/// A real climb as `world/tools/make_climbs.py` builds it from OpenStreetMap and the Copernicus DEM: its road, the
/// ground round it and what covers that ground, in metres east and north of a local origin, real heights.
nonisolated public struct ClimbData: Sendable {
  public let id: String
  public let name: String
  public let side: String
  public let country: String
  public let published: ClimbStats
  public let simulated: ClimbStats
  public let attribution: [String]
  /// OSM's surfaces along the road, in metres from its start; asphalt elsewhere.
  public let surfaces: [SurfaceStretch]
  /// The road, a point about every 10 m from the foot to the top.
  public let road: [RoadSample]
  let ground: Grid<Float>
  let cover: Grid<UInt8>
  /// Built on the device from a GPX file (`IslandBuilder`) rather than bundled.
  public let isImported: Bool
  /// An imported route that ends where it starts.
  public let isLoop: Bool
  /// The road's class, for an imported route; the bundled climbs are passes (the Koppenberg a lane).
  public let roadClass: RoadClass?
  /// Where the local metres start on the real map, when the file says.
  public let origin: (lat: Double, lon: Double)?
  /// An imported route's climbs the map named, by their tops in metres along the road.
  public let climbNames: [(topM: Double, name: String)]
  /// A route drawn in the route builder: its points and shape, to reopen it there.
  public let plan: DrawnRoute.Plan?

  /// The bundled climb, or nil if it isn't bundled.
  public static func load(_ id: String) -> ClimbData? {
    let bundle = Bundle.module
    guard let url = bundle.url(forResource: id, withExtension: "json", subdirectory: "Climbs")
      ?? bundle.url(forResource: id, withExtension: "json"),
      let data = try? Data(contentsOf: url),
      let file = try? JSONDecoder().decode(ClimbFile.self, from: data) else { return nil }
    return ClimbData(file)
  }

  /// A climb file written by `IslandBuilder`, or nil if it can't be read.
  public static func read(_ data: Data) -> ClimbData? {
    (try? JSONDecoder().decode(ClimbFile.self, from: data)).flatMap(ClimbData.init)
  }

  init?(_ file: ClimbFile) {
    guard let heights = Self.inflate(file.grid.decimetres), let classes = Self.inflate(file.cover.classes) else { return nil }
    id = file.id
    name = file.name
    side = file.side
    country = file.country
    published = file.published
    simulated = file.simulated
    attribution = file.attribution
    isImported = file.source == "gpx"
    isLoop = file.loop ?? false
    roadClass = file.roadClass.flatMap(RoadClass.init(rawValue:))
    origin = file.origin.map { ($0.lat, $0.lon) }
    climbNames = (file.climbs ?? []).map { ($0.top, $0.name) }
    plan = file.drawn.map { d in
      DrawnRoute.Plan(points: d.points.filter { $0.count == 2 }.map { RoadRouter.Point(lat: $0[0], lon: $0[1]) },
                      shape: DrawnRoute.Shape(rawValue: d.shape) ?? .outAndBack, name: d.name)
    }
    surfaces = file.surfaces.compactMap { s in
      RoadSurface.named(s.surface).map { SurfaceStretch(startM: s.start, endM: s.end, surface: $0) }
    }
    // The survey's heights run straight through the bends; real hairpins are built up on a flatter platform.
    road = Hairpins.levelled(zip(zip(file.road.x, file.road.y), file.road.h).map { RoadSample(x: $0.0, y: $0.1, elevationM: $1) })
    // Each row is delta-coded from its left neighbour, in decimetres.
    let g = file.grid
    var values = [Float](repeating: 0, count: g.nx * g.ny)
    heights.withUnsafeBytes { raw in
      let deltas = raw.bindMemory(to: Int16.self)
      for j in 0..<g.ny {
        var dm: Int32 = 0
        for i in 0..<g.nx {
          dm += Int32(Int16(littleEndian: deltas[j * g.nx + i]))
          values[j * g.nx + i] = Float(dm) / 10
        }
      }
    }
    ground = Grid(minX: g.minX, minY: g.minY, step: g.step, nx: g.nx, ny: g.ny, values: values)
    let c = file.cover
    cover = Grid(minX: c.minX, minY: c.minY, step: c.step, nx: c.nx, ny: c.ny, values: [UInt8](classes))
  }

  static func inflate(_ base64: String) -> Data? {
    guard let packed = Data(base64Encoded: base64) else { return nil }
    return try? (packed as NSData).decompressed(using: .zlib) as Data
  }

  /// Real ground height at a local point, or nil off the surveyed patch.
  func height(x: Double, y: Double) -> Double? { ground.bilinear(x: x, y: y) }

  func coverClass(x: Double, y: Double) -> ClimbCover {
    // Cover cells are centred on their squares, unlike the height posts.
    ClimbCover(rawValue: cover.nearest(x: x - cover.step / 2, y: y - cover.step / 2) ?? 0) ?? .unknown
  }

  public var bounds: (minX: Double, minY: Double, maxX: Double, maxY: Double) {
    (ground.minX, ground.minY, ground.maxX, ground.maxY)
  }
}

/// Values on a regular grid of posts, `step` metres apart from (minX, minY), row by row northwards.
nonisolated struct Grid<Value: Sendable>: Sendable {
  let minX: Double, minY: Double, step: Double
  let nx: Int, ny: Int
  let values: [Value]

  var maxX: Double { minX + Double(nx - 1) * step }
  var maxY: Double { minY + Double(ny - 1) * step }

  func nearest(x: Double, y: Double) -> Value? {
    let i = Int(((x - minX) / step).rounded()), j = Int(((y - minY) / step).rounded())
    guard i >= 0, j >= 0, i < nx, j < ny else { return nil }
    return values[j * nx + i]
  }
}

extension Grid where Value == Float {
  func bilinear(x: Double, y: Double) -> Double? {
    let fx = (x - minX) / step, fy = (y - minY) / step
    guard fx >= 0, fy >= 0, fx <= Double(nx - 1), fy <= Double(ny - 1) else { return nil }
    let i = min(nx - 2, Int(fx)), j = min(ny - 2, Int(fy))
    let tx = Float(fx - Double(i)), ty = Float(fy - Double(j))
    let a = values[j * nx + i], b = values[j * nx + i + 1]
    let c = values[(j + 1) * nx + i], d = values[(j + 1) * nx + i + 1]
    return Double((a + (b - a) * tx) * (1 - ty) + (c + (d - c) * tx) * ty)
  }
}

extension RoadSurface {
  static func named(_ name: String) -> RoadSurface? {
    switch name {
    case "cobbles": .cobbles
    case "gravel": .gravel
    case "bricks": .bricks
    case "worn": .worn
    case "boardwalk": .boardwalk
    case "asphalt": .asphalt
    default: nil
    }
  }
}

/// The JSON `make_climbs.py` writes, and `IslandBuilder` too for an imported route.
nonisolated struct ClimbFile: Codable, Sendable {
  struct Line: Codable, Sendable { let x: [Double], y: [Double], h: [Double] }
  struct HeightGrid: Codable, Sendable {
    let minX: Double, minY: Double, step: Double, nx: Int, ny: Int, decimetres: String
  }
  struct CoverGrid: Codable, Sendable {
    let minX: Double, minY: Double, step: Double, nx: Int, ny: Int, classes: String
  }
  struct Origin: Codable, Sendable { let lat: Double, lon: Double }
  struct NamedClimb: Codable, Sendable { let top: Double, name: String }
  struct Drawn: Codable, Sendable { let points: [[Double]], shape: String, name: String? }
  struct Stretch: Codable, Sendable {
    let start: Double, end: Double, surface: String
    init(start: Double, end: Double, surface: String) {
      self.start = start
      self.end = end
      self.surface = surface
    }
    init(from decoder: Decoder) throws {
      var c = try decoder.unkeyedContainer()
      start = try c.decode(Double.self)
      end = try c.decode(Double.self)
      surface = try c.decode(String.self)
    }
    func encode(to encoder: Encoder) throws {
      var c = encoder.unkeyedContainer()
      try c.encode(start)
      try c.encode(end)
      try c.encode(surface)
    }
  }

  let id: String, name: String, side: String, country: String
  let published: ClimbStats, simulated: ClimbStats
  var origin: Origin?
  let attribution: [String]
  let surfaces: [Stretch]
  let road: Line
  let grid: HeightGrid
  let cover: CoverGrid
  /// "gpx" for an imported route; absent for the bundled climbs.
  var source: String?
  var loop: Bool?
  var roadClass: String?
  /// An imported route's climbs named from the map.
  var climbs: [NamedClimb]?
  /// A drawn route's points and shape.
  var drawn: Drawn?
}
