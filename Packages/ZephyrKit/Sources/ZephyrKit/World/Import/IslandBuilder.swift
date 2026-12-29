import Foundation

/// An imported route's island, built: the climb as the world reads it, and the file to keep it in.
nonisolated public struct ImportedClimb: Sendable {
  public let climb: ClimbData
  public let json: Data

  /// An island file read back, as one synced from another Mac; nil if it isn't one.
  public init?(json: Data) {
    guard let climb = ClimbData.read(json) else { return nil }
    self.init(climb: climb, json: json)
  }

  init(climb: ClimbData, json: Data) {
    self.climb = climb
    self.json = json
  }
}

/// Builds a climb island from a GPX file on the device, as `world/tools/make_climbs.py` builds the bundled ones
/// ahead of time: the road snapped to OpenStreetMap's where it matches, its heights checked against the terrain,
/// the ground round it from terrain tiles and what covers it from the map's land cover, land use, water and
/// buildings. The result is the same climb file the bundled islands use, so the world dresses it the same way.
nonisolated public struct IslandBuilder: Sendable {
  public struct Progress: Sendable, Equatable {
    public enum Phase: String, Sendable { case map, terrain, shaping }
    public let phase: Phase
    /// 0...1 over the whole build.
    public let fraction: Double

    public init(phase: Phase, fraction: Double) {
      self.phase = phase
      self.fraction = fraction
    }

    public var title: String {
      switch phase {
      case .map: "Downloading the map"
      case .terrain: "Downloading the terrain"
      case .shaping: "Shaping the island"
      }
    }
  }

  /// Tile zooms and grid steps: roads at full detail along the route, land cover and heights a little coarser.
  public struct Options: Sendable {
    public var roadZoom = 14, coverZoom = 13, terrainZoom = 12
    /// A road with hairpins also takes terrain at this zoom along its length, as stacked switchbacks lie closer
    /// together than one terrain pixel at `terrainZoom`.
    public var hairpinZoom = 13
    /// Ground is surveyed this far either side of the road (as `make_climbs.py`), the island fading out within it.
    public var marginM = 2600.0
    public var gridM = 30.0, coverM = 60.0

    public init() {}
  }

  /// A GPX point snaps to a mapped road this close that runs its way.
  public static let snapM = 18.0, snapAngle = 40.0 * .pi / 180
  /// Where the file's heights stray this far from the terrain (a tunnel, a GPS spike), the terrain's are used.
  public static let elevationToleranceM = 30.0

  public let source: MapTileSource
  public var options = Options()

  public init(source: MapTileSource) {
    self.source = source
  }

  /// Named as the file is, else `fallback`, else after the town it starts from; a drawn route keeps its `plan`.
  public func build(_ track: GPXTrack, name fallback: String?, plan: DrawnRoute.Plan? = nil,
                    progress: @escaping @Sendable (Progress) -> Void = { _ in }) async throws -> ImportedClimb {
    let track = try track.validated()
    let frame = track.frame, ride = Self.outbound(track.resampled(smoothingM: 0), isLoop: track.isLoop), gpx = ride.line
    let o = options
    let xs = gpx.map(\.x), ys = gpx.map(\.y)
    let bounds = (minX: ((xs.min()! - o.marginM) / o.gridM).rounded(.down) * o.gridM,
                  minY: ((ys.min()! - o.marginM) / o.gridM).rounded(.down) * o.gridM,
                  maxX: ((xs.max()! + o.marginM) / o.gridM).rounded(.up) * o.gridM,
                  maxY: ((ys.max()! + o.marginM) / o.gridM).rounded(.up) * o.gridM)
    let sw = frame.latLon(x: bounds.minX, y: bounds.minY), ne = frame.latLon(x: bounds.maxX, y: bounds.maxY)
    var along = Set<MapTile>()
    for p in gpx {
      for (dx, dy) in [(0.0, 0.0), (Self.snapM, 0), (-Self.snapM, 0), (0, Self.snapM), (0, -Self.snapM)] {
        let ll = frame.latLon(x: p.x + dx, y: p.y + dy)
        along.insert(MapTile(lat: ll.lat, lon: ll.lon, zoom: o.roadZoom))
      }
    }
    let roadTiles = along.sorted()
    let coverTiles = MapTile.covering(south: sw.lat, west: sw.lon, north: ne.lat, east: ne.lon, zoom: o.coverZoom)
    let terrainTiles = MapTile.covering(south: sw.lat, west: sw.lon, north: ne.lat, east: ne.lon, zoom: o.terrainZoom)
    let hasHairpins = !Self.hairpins(gpx.map { ($0.x, $0.y) }).isEmpty
    let fineTiles: [MapTile] = hasHairpins ? Set(gpx.map { p -> MapTile in
      let ll = frame.latLon(x: p.x, y: p.y)
      return MapTile(lat: ll.lat, lon: ll.lon, zoom: o.hairpinZoom)
    }).sorted() : []
    let total = roadTiles.count + coverTiles.count + terrainTiles.count + fineTiles.count
    guard total <= MapTileSource.maxTiles else { throw IslandBuildError.tooManyTiles(total) }

    let counter = Counter(total: Double(total + 1), report: progress)
    let template = try await source.vectorTemplate()
    let roads = try await source.vectorTiles(roadTiles, template: template, layers: ["transportation", "building", "place", "mountain_peak"]) { _ in
      counter.tick(.map)
    }
    let covers = try await source.vectorTiles(coverTiles, template: template, layers: ["landcover", "landuse", "water"]) { _ in
      counter.tick(.map)
    }
    let terrain = try await source.terrainTiles(terrainTiles) { _ in counter.tick(.terrain) }
    let fine = try await source.terrainTiles(fineTiles) { _ in counter.tick(.terrain) }
    guard !terrain.isEmpty else { throw IslandBuildError.noTerrain }
    progress(Progress(phase: .shaping, fraction: Double(total) / Double(total + 1)))

    let map = MapFeatures(frame: frame, roads: roads, covers: covers)
    let dem = TerrainSampler(frame: frame, tiles: terrain, zoom: o.terrainZoom, fine: fine, fineZoom: o.hairpinZoom)
    let snapped = map.snap(gpx)
    let heights = Self.roadHeights(snapped.line, gpx: gpx, dem: dem)
    let grid = Self.ground(bounds: bounds, step: o.gridM, dem: dem, fallback: heights.min() ?? 0)
    let cover = map.coverGrid(bounds: bounds, step: o.coverM)
    var file = Self.file(track: track, name: fallback, frame: frame, line: snapped, heights: heights, loop: ride.isLoop,
                         grid: grid, cover: cover, steps: (o.gridM, o.coverM), bounds: bounds, map: map)
    file.drawn = plan.map { p in
      ClimbFile.Drawn(points: p.points.map { [($0.lat * 1e6).rounded() / 1e6, ($0.lon * 1e6).rounded() / 1e6] }, shape: p.shape.rawValue, name: p.name)
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    let json = try encoder.encode(file)
    guard let climb = ClimbData(file) else { throw IslandBuildError.noTerrain }
    progress(Progress(phase: .shaping, fraction: 1))
    return ImportedClimb(climb: climb, json: json)
  }

  /// A route that goes out and comes back the same way is kept as its way out, ridden there and back, so the
  /// island has one road rather than two on top of each other. A real loop stays a loop.
  static func outbound(_ line: [(x: Double, y: Double, h: Double?)], isLoop: Bool) -> (line: [(x: Double, y: Double, h: Double?)], isLoop: Bool) {
    guard isLoop, line.count > 20 else { return (line, isLoop) }
    let far = line.indices.max { hypot(line[$0].x - line[0].x, line[$0].y - line[0].y) < hypot(line[$1].x - line[0].x, line[$1].y - line[0].y) }!
    let out = Array(line[...far]), back = Array(line[far...])
    var cells: [Int64: [Int]] = [:]
    func cell(_ v: Double) -> Int { Int(floor(v / retraceM)) }
    for (k, p) in out.enumerated() { cells[WorldMap.key(cell(p.x), cell(p.y)), default: []].append(k) }
    func nearOut(_ p: (x: Double, y: Double, h: Double?)) -> Bool {
      for cx in cell(p.x) - 1...cell(p.x) + 1 {
        for cy in cell(p.y) - 1...cell(p.y) + 1 {
          for k in cells[WorldMap.key(cx, cy)] ?? [] where hypot(out[k].x - p.x, out[k].y - p.y) < retraceM { return true }
        }
      }
      return false
    }
    let retraced = back.filter(nearOut).count
    if Double(retraced) >= 0.9 * Double(back.count) { return (line: out, isLoop: false) }
    return (line: line, isLoop: true)
  }

  /// The way back runs within this of the way out for an out-and-back.
  static let retraceM = 25.0

  /// The road turns through this much or more within `hairpinM` of its length at a hairpin.
  public static let hairpinTurn = 140.0 * .pi / 180, hairpinM = 100.0

  /// Where a line respaced every 10 m turns back on itself: each point whose ways in and out over `hairpinM` differ
  /// by `hairpinTurn` or more.
  static func hairpins(_ line: [(x: Double, y: Double)]) -> [Int] {
    let k = Int(hairpinM / 2 / Route.spacing)
    guard line.count > 2 * k else { return [] }
    return (k..<(line.count - k)).filter { i in
      let into = atan2(line[i].y - line[i - k].y, line[i].x - line[i - k].x)
      let out = atan2(line[i + k].y - line[i].y, line[i + k].x - line[i].x)
      let turn = abs(remainder(out - into, 2 * .pi))
      return turn >= hairpinTurn
    }
  }

  /// The road's heights: the file's own, levelled onto the terrain and smoothed, where it has them; otherwise the
  /// terrain's lower envelope (stripping trees and walls from the surface model), smoothed as `make_climbs.py` does.
  static func roadHeights(_ line: [(x: Double, y: Double)], gpx: [(x: Double, y: Double, h: Double?)],
                          dem: TerrainSampler) -> [Double] {
    let ground = line.map { dem.height(x: $0.x, y: $0.y) }
    let known = ground.compactMap { $0 }
    let filled = GPXTrack.filled(ground)
    let fileHeights: [Double]? = gpx.allSatisfy { $0.h != nil } && gpx.count > 1
      ? line.indices.map { i in gpx[min(gpx.count - 1, Int(Double(i) / Double(max(1, line.count - 1)) * Double(gpx.count - 1)))].h! }
      : nil
    guard let fileHeights, !known.isEmpty else { return terrainHeights(ground) }
    // A barometer or GPS altitude is off by a constant: the median gap to the terrain takes it out. Spikes go
    // before smoothing, so they don't spread.
    let gaps = zip(fileHeights, ground).compactMap { f, g in g.map { f - $0 } }.sorted()
    let offset = gaps.isEmpty ? 0 : gaps[gaps.count / 2]
    let corrected = zip(fileHeights, filled).map { f, g in abs(f - offset - g) > elevationToleranceM ? g : f - offset }
    return Smoothing.mean(Smoothing.mean(corrected, radius: 5), radius: 5)
  }

  /// A road's heights from the terrain alone: its lowest within 70 m, stripping trees and walls from the surface
  /// model, then smoothed, as `make_climbs.py` does.
  static func terrainHeights(_ ground: [Double?]) -> [Double] {
    Smoothing.mean(Smoothing.mean(Smoothing.lowerEnvelope(GPXTrack.filled(ground), radius: 7), radius: 14), radius: 14)
  }

  static func ground(bounds b: (minX: Double, minY: Double, maxX: Double, maxY: Double), step: Double, dem: TerrainSampler,
                     fallback: Double) -> (nx: Int, ny: Int, values: [Double]) {
    let nx = Int(((b.maxX - b.minX) / step).rounded()) + 1, ny = Int(((b.maxY - b.minY) / step).rounded()) + 1
    var values = [Double](repeating: fallback, count: nx * ny)
    for j in 0..<ny {
      var last = fallback
      for i in 0..<nx {
        if let h = dem.height(x: b.minX + Double(i) * step, y: b.minY + Double(j) * step) { last = h }
        values[j * nx + i] = last
      }
    }
    return (nx, ny, values)
  }

  /// Decimetres, each row delta-coded from its left neighbour and deflated, as `make_climbs.py` packs them.
  static func pack(heights: [Double], nx: Int) -> String {
    var bytes = Data(capacity: heights.count * 2)
    for (k, h) in heights.enumerated() {
      let dm = Int32((h * 10).rounded()), previous = k % nx == 0 ? 0 : Int32((heights[k - 1] * 10).rounded())
      let delta = Int16(clamping: dm - previous)
      withUnsafeBytes(of: delta.littleEndian) { bytes.append(contentsOf: $0) }
    }
    return pack(bytes)
  }

  static func pack(_ data: Data) -> String {
    ((try? (data as NSData).compressed(using: .zlib) as Data) ?? Data()).base64EncodedString()
  }

  /// A stable id from the route's points, so importing the same file again finds the island already built.
  static func id(for track: GPXTrack) -> String {
    var hash: UInt64 = 0xCBF2_9CE4_8422_2325
    for p in track.points {
      for v in [Int64((p.lat * 1e5).rounded()), Int64((p.lon * 1e5).rounded())] {
        hash = (hash ^ UInt64(bitPattern: v)) &* 0x100_0000_01B3
      }
    }
    return "gpx-" + String(hash & 0xFF_FFFF_FFFF, radix: 16)
  }
}

/// Counts finished tiles from the download tasks into a progress fraction.
nonisolated private final class Counter: @unchecked Sendable {
  private let lock = NSLock()
  private var done = 0.0
  let total: Double
  let report: @Sendable (IslandBuilder.Progress) -> Void

  init(total: Double, report: @escaping @Sendable (IslandBuilder.Progress) -> Void) {
    self.total = total
    self.report = report
  }

  func tick(_ phase: IslandBuilder.Progress.Phase) {
    lock.lock()
    done += 1
    let fraction = done / total
    lock.unlock()
    report(IslandBuilder.Progress(phase: phase, fraction: fraction))
  }
}
