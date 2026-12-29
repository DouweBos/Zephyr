import Foundation

/// Heights from terrain tiles, by the island's local metres: the finer tiles where there are any, else the coarse.
nonisolated struct TerrainSampler: Sendable {
  let frame: GeoFrame
  let tiles: [MapTile: TerrainTile]
  let zoom: Int
  var fine: [MapTile: TerrainTile] = [:]
  var fineZoom = 13

  func height(x: Double, y: Double) -> Double? {
    let ll = frame.latLon(x: x, y: y)
    if !fine.isEmpty, let h = fine[MapTile(lat: ll.lat, lon: ll.lon, zoom: fineZoom)]?.height(lat: ll.lat, lon: ll.lon) { return h }
    return tiles[MapTile(lat: ll.lat, lon: ll.lon, zoom: zoom)]?.height(lat: ll.lat, lon: ll.lon)
  }
}

/// The vector tiles' roads, buildings, places and land cover, in the island's local metres.
nonisolated struct MapFeatures: Sendable {
  struct Segment: Sendable {
    let ax: Double, ay: Double, bx: Double, by: Double
    let roadClass: String
    let unpaved: Bool
  }

  struct Snapped: Sendable {
    let line: [(x: Double, y: Double)]
    /// Per point, the mapped road's class it snapped to, or nil where the GPX's own line was kept.
    let classes: [String?]
    let unpaved: [Bool]
    var matchedShare: Double { classes.isEmpty ? 0 : Double(classes.compactMap { $0 }.count) / Double(classes.count) }
  }

  let frame: GeoFrame
  let segments: [Segment]
  private let index: [Int64: [Int]]
  let polygons: [(cover: ClimbCover, rings: [[(x: Double, y: Double)]])]
  let buildings: [(x: Double, y: Double)]
  let places: [(name: String, x: Double, y: Double)]
  /// Every named place, hamlets and neighbourhoods too, and the peaks and passes, to name climbs by their tops.
  let localities: [ClimbNames.Feature], peaks: [ClimbNames.Feature]

  static let cellM = 40.0
  /// Places that name a route's start, every named place a climb's top, and the summits that name it first.
  static let settlements: Set<String> = ["city", "town", "village", "hamlet", "suburb"]
  static let localities = settlements.union(["neighbourhood", "quarter", "locality", "isolated_dwelling"])
  static let summits: Set<String> = ["peak", "saddle", "volcano"]
  /// OpenMapTiles road classes a bike can ride; motorways are left out, paths only where they're cycleways.
  static let rideable: Set<String> = ["trunk", "primary", "secondary", "tertiary", "minor", "service", "track", "busway"]

  init(frame: GeoFrame, roads: [MapTile: VectorTile], covers: [MapTile: VectorTile]) {
    self.frame = frame
    func local(_ tile: MapTile, _ extent: Double, _ run: [(x: Double, y: Double)]) -> [(x: Double, y: Double)] {
      run.map { p in
        let ll = tile.latLon(u: p.x / extent, v: p.y / extent)
        return frame.xy(lat: ll.lat, lon: ll.lon)
      }
    }
    var segments: [Segment] = [], buildings: [(x: Double, y: Double)] = [], places: [(name: String, x: Double, y: Double)] = []
    var localities: [ClimbNames.Feature] = [], peaks: [ClimbNames.Feature] = []
    for (tile, vt) in roads.sorted(by: { $0.key < $1.key }) {
      if let layer = vt["transportation"] {
        for f in layer.features where f.kind == .line {
          guard let cls = f.string("class"), Self.rideable.contains(cls) || (cls == "path" && f.string("subclass") == "cycleway")
          else { continue }
          let unpaved = f.string("surface") == "unpaved"
          for run in f.geometry {
            let pts = local(tile, layer.extent, run)
            for (a, b) in zip(pts, pts.dropFirst()) {
              segments.append(Segment(ax: a.x, ay: a.y, bx: b.x, by: b.y, roadClass: cls, unpaved: unpaved))
            }
          }
        }
      }
      if let layer = vt["building"] {
        for f in layer.features where f.kind == .polygon {
          guard let ring = f.geometry.first, !ring.isEmpty else { continue }
          let pts = local(tile, layer.extent, ring)
          buildings.append((pts.map(\.x).reduce(0, +) / Double(pts.count), pts.map(\.y).reduce(0, +) / Double(pts.count)))
        }
      }
      let named = Self.named(vt["place"], classes: Self.localities) { local(tile, $0, [$1])[0] }
      localities += named.map(\.feature)
      places += named.filter { Self.settlements.contains($0.cls) }.map { ($0.feature.name, $0.feature.x, $0.feature.y) }
      peaks += Self.named(vt["mountain_peak"], classes: Self.summits) { local(tile, $0, [$1])[0] }.map(\.feature)
    }
    var polygons: [(cover: ClimbCover, rings: [[(x: Double, y: Double)]])] = []
    for (tile, vt) in covers.sorted(by: { $0.key < $1.key }) {
      for name in ["landcover", "landuse", "water"] {
        guard let layer = vt[name] else { continue }
        for f in layer.features where f.kind == .polygon {
          let cover = name == "water" ? ClimbCover.water : Self.cover(layer: name, class: f.string("class") ?? "")
          guard cover != .unknown else { continue }
          polygons.append((cover, f.geometry.map { local(tile, layer.extent, $0) }))
        }
      }
    }
    var index: [Int64: [Int]] = [:]
    for (k, s) in segments.enumerated() {
      for cx in Self.cell(min(s.ax, s.bx))...Self.cell(max(s.ax, s.bx)) {
        for cy in Self.cell(min(s.ay, s.by))...Self.cell(max(s.ay, s.by)) { index[WorldMap.key(cx, cy), default: []].append(k) }
      }
    }
    self.segments = segments
    self.index = index
    self.buildings = buildings
    self.places = places
    self.localities = localities
    self.peaks = peaks
    // Later classes paint over earlier ones, as `make_climbs.py` paints them.
    self.polygons = polygons.sorted { $0.cover.rawValue < $1.cover.rawValue }
  }

  static func cell(_ v: Double) -> Int { Int(floor(v / cellM)) }

  /// A layer's named points of these classes, placed by `at` from the layer's extent and the tile point.
  static func named(_ layer: VectorTile.Layer?, classes: Set<String>,
                    at: (Double, (x: Double, y: Double)) -> (x: Double, y: Double)) -> [(feature: ClimbNames.Feature, cls: String)] {
    guard let layer else { return [] }
    return layer.features.compactMap { f in
      guard f.kind == .point, let name = f.string("name"), let cls = f.string("class"), classes.contains(cls),
            let p = f.geometry.first?.first else { return nil }
      let xy = at(layer.extent, p)
      return (ClimbNames.Feature(name: name, x: xy.x, y: xy.y), cls)
    }
  }

  /// OpenMapTiles' land cover and land use classes as a climb island's.
  static func cover(layer: String, class cls: String) -> ClimbCover {
    switch (layer, cls) {
    case ("landcover", "grass"), ("landcover", "farmland"), ("landcover", "wetland"): .grass
    case ("landcover", "wood"): .forest
    case ("landcover", "rock"), ("landcover", "sand"): .rock
    case ("landcover", "ice"): .water
    case ("landuse", "residential"), ("landuse", "commercial"), ("landuse", "retail"), ("landuse", "suburb"),
         ("landuse", "quarter"), ("landuse", "neighbourhood"): .village
    default: .unknown
    }
  }

  /// Each GPX point moved onto the mapped road it runs along, where there's one within `snapM` heading its way;
  /// elsewhere (a new road, a path the map lacks) the GPX's own line stays. Then respaced every 10 m.
  func snap(_ gpx: [(x: Double, y: Double, h: Double?)]) -> Snapped {
    var line: [(x: Double, y: Double)] = [], classes: [String?] = [], unpaved: [Bool] = []
    for i in gpx.indices {
      let a = gpx[max(0, i - 2)], b = gpx[min(gpx.count - 1, i + 2)]
      let heading = atan2(b.y - a.y, b.x - a.x), p = gpx[i]
      var best: (d: Double, x: Double, y: Double, s: Segment)?
      for k in candidates(near: p.x, p.y) {
        let s = segments[k], ex = s.bx - s.ax, ey = s.by - s.ay, l2 = ex * ex + ey * ey
        guard l2 > 1e-6 else { continue }
        let turn = abs(remainder(atan2(ey, ex) - heading, .pi))
        guard turn <= IslandBuilder.snapAngle else { continue }
        let t = min(1, max(0, ((p.x - s.ax) * ex + (p.y - s.ay) * ey) / l2))
        let qx = s.ax + ex * t, qy = s.ay + ey * t, d = hypot(p.x - qx, p.y - qy)
        if d <= IslandBuilder.snapM, d < (best?.d ?? .infinity) { best = (d, qx, qy, s) }
      }
      line.append(best.map { ($0.x, $0.y) } ?? (p.x, p.y))
      classes.append(best?.s.roadClass)
      unpaved.append(best?.s.unpaved ?? false)
    }
    // A light smoothing joins snapped and kept stretches without a kink, then the line is respaced.
    let sx = Smoothing.mean(line.map(\.x), radius: 1), sy = Smoothing.mean(line.map(\.y), radius: 1)
    var smoothed = Array(zip(sx, sy)).map { (x: $0.0, y: $0.1) }
    smoothed[0] = line[0]
    smoothed[smoothed.count - 1] = line[line.count - 1]
    let even = RoadBuilder.resample(smoothed.map { ($0.x, $0.y) }, spacing: Route.spacing).map { (x: $0.0, y: $0.1) }
    func carried<T>(_ values: [T]) -> [T] {
      even.indices.map { values[min(values.count - 1, Int(Double($0) / Double(max(1, even.count - 1)) * Double(values.count - 1)))] }
    }
    return Snapped(line: even, classes: carried(classes), unpaved: carried(unpaved))
  }

  private func candidates(near x: Double, _ y: Double) -> Set<Int> {
    var out = Set<Int>()
    for cx in Self.cell(x - IslandBuilder.snapM)...Self.cell(x + IslandBuilder.snapM) {
      for cy in Self.cell(y - IslandBuilder.snapM)...Self.cell(y + IslandBuilder.snapM) {
        out.formUnion(index[WorldMap.key(cx, cy)] ?? [])
      }
    }
    return out
  }

  /// Land cover per cell: the map's polygons painted in class order, then village wherever buildings stand close.
  func coverGrid(bounds b: (minX: Double, minY: Double, maxX: Double, maxY: Double), step: Double) -> (nx: Int, ny: Int, classes: [UInt8]) {
    let nx = Int((b.maxX - b.minX) / step) + 1, ny = Int((b.maxY - b.minY) / step) + 1
    var grid = [UInt8](repeating: 0, count: nx * ny)
    for polygon in polygons {
      Self.fill(&grid, nx: nx, ny: ny, minX: b.minX, minY: b.minY, step: step, rings: polygon.rings, value: polygon.cover.rawValue)
    }
    var counts = [Int](repeating: 0, count: nx * ny)
    for p in buildings {
      let i = Int((p.x - b.minX) / step), j = Int((p.y - b.minY) / step)
      if i >= 0, j >= 0, i < nx, j < ny { counts[j * nx + i] += 1 }
    }
    for k in counts.indices where counts[k] >= 2 && grid[k] != ClimbCover.water.rawValue { grid[k] = ClimbCover.village.rawValue }
    return (nx, ny, grid)
  }

  /// Even-odd scanline fill of one polygon's rings over cell centres.
  static func fill(_ grid: inout [UInt8], nx: Int, ny: Int, minX: Double, minY: Double, step: Double,
                   rings: [[(x: Double, y: Double)]], value: UInt8) {
    let edges = rings.flatMap { ring in zip(ring, ring.dropFirst() + [ring[0]]).map { ($0, $1) } }
    guard let lo = edges.map({ min($0.0.y, $0.1.y) }).min(), let hi = edges.map({ max($0.0.y, $0.1.y) }).max() else { return }
    let j0 = max(0, Int(((lo - minY) / step - 0.5).rounded(.up))), j1 = min(ny - 1, Int(((hi - minY) / step - 0.5).rounded(.down)))
    guard j0 <= j1 else { return }
    for j in j0...j1 {
      let y = minY + (Double(j) + 0.5) * step
      var xs: [Double] = []
      for (a, c) in edges where (a.y <= y && c.y > y) || (c.y <= y && a.y > y) {
        xs.append(a.x + (y - a.y) / (c.y - a.y) * (c.x - a.x))
      }
      xs.sort()
      for k in stride(from: 0, to: xs.count - 1, by: 2) {
        let i0 = max(0, Int(((xs[k] - minX) / step - 0.5).rounded(.up)))
        let i1 = min(nx - 1, Int(((xs[k + 1] - minX) / step - 0.5).rounded(.down)))
        if i0 <= i1 { for i in i0...i1 { grid[j * nx + i] = value } }
      }
    }
  }

  /// Each climb's name from the summit or place nearest its top, in the language spoken where the route starts.
  func climbNames(tops: [(x: Double, y: Double)]) -> [String?] {
    ClimbNames.climbs(tops: tops, peaks: peaks, places: localities, language: .at(lat: frame.lat0, lon: frame.lon0))
  }

  /// The town or village nearest the start, within 5 km, to name the route's foot.
  func place(near p: (x: Double, y: Double)) -> String? {
    places.filter { hypot($0.x - p.x, $0.y - p.y) < 5000 }.min { hypot($0.x - p.x, $0.y - p.y) < hypot($1.x - p.x, $1.y - p.y) }?.name
  }
}
