import Foundation
import Synchronization

/// What a design makes, worked out as the world does: the ground, the junctions' heights, every road's line and
/// profile, the route portfolio's lengths and climbing, and the named segments. The editor shows these live.
nonisolated public struct IslandPreview: Sendable {
  public struct RouteInfo: Sendable, Equatable {
    public let id: String, name: String, style: RouteStyle
    public let stops: [String]
    /// The legs no road joins; empty when the route resolves.
    public let missing: [String]
    public let lengthM: Double, gainM: Double
    public var resolves: Bool { missing.isEmpty }
  }

  public struct SegmentInfo: Sendable, Equatable {
    public let id: String, name: String, kind: Segment.Kind, road: String
    public let found: Bool
    public let lengthM: Double, gainM: Double
    public var averageGrade: Double { lengthM > 0 ? gainM / lengthM : 0 }
  }

  public struct ProfilePoint: Sendable, Equatable {
    public let distanceM: Double, elevationM: Double, groundM: Double
    public let x: Double, y: Double
  }

  public let junctions: [Junction]
  /// Aeolia's roads as built, by their index in the design.
  public let roads: [Road]
  public let routes: [RouteInfo]
  public let segments: [SegmentInfo]
  let design: AeoliaDesign
  let land: AeoliaLand

  init(design: AeoliaDesign, land: AeoliaLand) {
    self.design = design
    self.land = land
    junctions = RoadBuilder.junctions(design, land: land)
    let built = RoadBuilder.roads(junctions: junctions, design: Self.buildable(design), land: land)
    roads = built
    routes = RouteLibrary.plans.map { Self.resolve($0, roads: built) }
    segments = SegmentLayout.plans.map { Self.measure($0, roads: built) }
  }

  /// A road with no length can't be laid; validation names it.
  static func buildable(_ design: AeoliaDesign) -> AeoliaDesign {
    var copy = design
    copy.roads = design.roads.map { plan in
      guard plan.from == plan.to, plan.path.count < 2, plan.follow == nil else { return plan }
      var p = plan
      p.to = "\u{0}"
      return p
    }
    return copy
  }

  public func road(named name: String) -> Road? { roads.first { $0.name == name } }

  /// The ground before roads are cut in, metres.
  public func ground(x: Double, y: Double) -> Double { land.height(x: x, y: y) }

  /// Which biome rules a point, and how wooded it is.
  public func cover(x: Double, y: Double) -> (biome: Biome, forest: Double) {
    let best = Biome.allCases.max { land.biome($0, x: x, y: y) < land.biome($1, x: x, y: y) } ?? .meadow
    return (best, land.forest(x: x, y: y, elevationM: land.height(x: x, y: y)))
  }

  public func waterLevel(x: Double, y: Double) -> Double? { land.waterLevel(x: x, y: y) }

  /// A road's profile from its `from` end, a point every `step` metres.
  public func profile(road name: String, step: Double = 100) -> [ProfilePoint]? {
    guard let road = road(named: name) else { return nil }
    return Self.thin(road.samples, step: step) { s, d in
      ProfilePoint(distanceM: d, elevationM: s.elevationM, groundM: land.height(x: s.x, y: s.y), x: s.x, y: s.y)
    }
  }

  /// A route's profile, its roads end to end; nil when it doesn't resolve.
  public func profile(route id: String, step: Double = 100) -> [ProfilePoint]? {
    guard let plan = RouteLibrary.plans.first(where: { $0.id == id }),
          let traversals = Self.traversals(plan.stops, roads: roads) else { return nil }
    let samples = traversals.flatMap { t -> [RoadSample] in
      let s = roads.first { $0.id == t.road }?.samples ?? []
      return Array((t.forward ? s : s.reversed()).dropFirst())
    }
    return Self.thin(samples, step: step) { s, d in
      ProfilePoint(distanceM: d, elevationM: s.elevationM, groundM: land.height(x: s.x, y: s.y), x: s.x, y: s.y)
    }
  }

  static func thin(_ samples: [RoadSample], step: Double, _ make: (RoadSample, Double) -> ProfilePoint) -> [ProfilePoint] {
    let every = max(1, Int((step / Route.spacing).rounded()))
    var out = stride(from: 0, to: samples.count, by: every).map { make(samples[$0], Double($0) * Route.spacing) }
    if (samples.count - 1) % every != 0, let last = samples.last { out.append(make(last, Double(samples.count - 1) * Route.spacing)) }
    return out
  }

  /// As `WorldMap.traversals(through:)` finds them: where two roads join the same pair, out one and back the other.
  static func traversals(_ stops: [String], roads: [Road]) -> [Traversal]? {
    var out: [Traversal] = []
    for (a, b) in zip(stops, stops.dropFirst()) {
      let joins = { (road: Road) in (road.from == a && road.to == b) || (road.from == b && road.to == a) }
      let used = Set(out.map(\.road))
      guard let road = roads.first(where: { joins($0) && !used.contains($0.id) }) ?? roads.first(where: joins) else { return nil }
      out.append(Traversal(road: road.id, forward: road.from == a))
    }
    return out
  }

  static func resolve(_ plan: RouteLibrary.Plan, roads: [Road]) -> RouteInfo {
    var missing: [String] = [], length = 0.0, gain = 0.0
    for (a, b) in zip(plan.stops, plan.stops.dropFirst()) {
      guard let road = roads.first(where: { ($0.from == a && $0.to == b) || ($0.from == b && $0.to == a) }) else {
        missing.append("\(a) → \(b)")
        continue
      }
      length += road.lengthM
      let s = road.from == a ? road.samples : road.samples.reversed()
      gain += zip(s, s.dropFirst()).reduce(0) { $0 + max(0, $1.1.elevationM - $1.0.elevationM) }
    }
    if missing.isEmpty, let traversals = traversals(plan.stops, roads: roads) {
      // Out-and-back legs ride the other road home where there is one.
      let byID = Dictionary(roads.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
      length = traversals.reduce(0) { $0 + (byID[$1.road]?.lengthM ?? 0) }
      gain = traversals.reduce(0) { sum, t in
        let samples = byID[t.road]?.samples ?? []
        let s = t.forward ? samples : samples.reversed()
        return sum + zip(s, s.dropFirst()).reduce(0) { $0 + max(0, $1.1.elevationM - $1.0.elevationM) }
      }
    }
    return RouteInfo(id: plan.id, name: plan.name, style: plan.style, stops: plan.stops, missing: missing,
                     lengthM: missing.isEmpty ? length : 0, gainM: missing.isEmpty ? gain : 0)
  }

  static func measure(_ plan: SegmentLayout.Plan, roads: [Road]) -> SegmentInfo {
    guard let road = roads.first(where: { $0.name == plan.road }), road.samples.count > 1 else {
      return SegmentInfo(id: plan.id, name: plan.name, kind: plan.kind, road: plan.road, found: false, lengthM: 0, gainM: 0)
    }
    let n = road.samples.count - 1
    let a = Int((plan.from * Double(n)).rounded()), b = Int((plan.to * Double(n)).rounded())
    let rise = road.samples[min(n, b)].elevationM - road.samples[min(n, a)].elevationM
    return SegmentInfo(id: plan.id, name: plan.name, kind: plan.kind, road: plan.road, found: true,
                       lengthM: Double(abs(b - a)) * Route.spacing, gainM: rise)
  }
}

// MARK: - From an editor

nonisolated extension IslandEditor {
  /// What the design as it stands makes. The ground is rebuilt only when an edit changes what it's shaped from.
  public func preview() throws -> IslandPreview {
    try IslandPreview.make(document)
  }

  /// What the design made when it was opened.
  public func baselinePreview() throws -> IslandPreview { try IslandPreview.make(baseline) }
}

nonisolated extension IslandPreview {
  private static let lands = Mutex<[(key: String, land: AeoliaLand)]>([])
  private static let previews = Mutex<[(key: String, preview: IslandPreview)]>([])

  /// The parts of a design its ground is shaped from: everything but roads, landmarks, streets and bridges, and only
  /// the harbour towns' junctions.
  static func landKey(_ doc: DesignJSON) -> String {
    let keys = ["coast", "islets", "default", "regions", "ridges", "flats", "rivers", "lakes", "clearings", "towns"]
    let harbours = Set((doc["towns"]?.array ?? []).filter { $0.array?.last?.string == "harbour" }.compactMap { $0.array?.first?.string })
    let junctions = (doc["junctions"]?.array ?? []).filter { harbours.contains($0["id"]?.string ?? "") }
    return keys.map { doc[$0]?.compact ?? "" }.joined(separator: "|") + "|" + DesignJSON.array(junctions).compact
  }

  static let shippedLandKey: String? = {
    guard let url = AeoliaDesign.sourceURL, let text = try? String(contentsOf: url, encoding: .utf8),
          let doc = try? DesignJSON(parsing: text) else { return nil }
    return landKey(doc)
  }()

  static func make(_ doc: DesignJSON) throws -> IslandPreview {
    let key = doc.compact
    if let kept = previews.withLock({ list in list.first { $0.key == key }?.preview }) { return kept }
    let design = try IslandEditor.decode(doc)
    let preview = IslandPreview(design: design, land: land(for: doc, design: design))
    previews.withLock { list in
      list.append((key, preview))
      if list.count > 6 { list.removeFirst() }
    }
    return preview
  }

  private static let disk = Mutex<(folder: URL, salt: String)?>(nil)

  /// Keeps each design's ground on disk in `folder` too, so a CLI run needn't rebuild it; `salt` names the build
  /// (the binary's date), so a changed shaper never reads an old grid.
  public static func cacheGround(in folder: URL, salt: String) {
    disk.withLock { $0 = (folder, salt) }
  }

  static func land(for doc: DesignJSON, design: AeoliaDesign) -> AeoliaLand {
    let key = landKey(doc)
    let cache = disk.withLock { $0 }
    // The world's own ground is built once already.
    if cache == nil, key == shippedLandKey { return .shared }
    if let kept = lands.withLock({ list in list.first { $0.key == key }?.land }) { return kept }
    let file = cache.map { $0.folder.appendingPathComponent(fnv(key + $0.salt) + ".grid") }
    let land = AeoliaLand(design, grid: file.flatMap(readGrid))
    if let file, (try? file.checkResourceIsReachable()) != true { writeGrid(land.grid, to: file) }
    lands.withLock { list in
      list.append((key, land))
      if list.count > 3 { list.removeFirst() }
    }
    return land
  }
}

// MARK: - What maps draw

nonisolated extension IslandPreview {
  public struct Mark: Sendable, Equatable {
    public let index: Int
    public let kind: String, name: String
    /// Metres.
    public let x: Double, y: Double
  }

  public struct Outline: Sendable, Equatable {
    public let index: Int
    public let name: String
    public let biome: Biome
    /// Corners in metres.
    public let points: [SIMD2<Double>]
  }

  public struct BridgeLine: Sendable, Equatable {
    public let island: String, name: String
    /// The bridgehead and the island's foot, metres.
    public let from: SIMD2<Double>, to: SIMD2<Double>
  }

  /// Landmarks where the design puts them (the world pushes buildings a little clear of the roads after).
  public var landmarks: [Mark] {
    design.landmarks.enumerated().compactMap { k, l in
      if let p = l.point ?? l.moored, p.count >= 2 { return Mark(index: k, kind: l.kind, name: l.name, x: p[0] * 1000, y: p[1] * 1000) }
      guard let name = l.road, let road = road(named: name), road.samples.count > 1 else { return nil }
      let i = min(road.samples.count - 2, Int((l.fraction ?? 0.5) * Double(road.samples.count - 1)))
      let a = road.samples[i], b = road.samples[i + 1]
      let heading = atan2(b.y - a.y, b.x - a.x), side = l.side ?? 0
      // Positive sides are right of the direction of travel.
      return Mark(index: k, kind: l.kind, name: l.name, x: a.x + sin(heading) * side, y: a.y - cos(heading) * side)
    }
  }

  public var regions: [Outline] {
    design.regions.enumerated().map { k, r in
      Outline(index: k, name: r.name, biome: r.biome, points: r.polygon.filter { $0.count >= 2 }.map { SIMD2($0[0] * 1000, $0[1] * 1000) })
    }
  }

  public var bridges: [BridgeLine] {
    design.bridges.compactMap { b in
      guard let head = junctions.first(where: { $0.id == b.bridgehead }), b.foot.count == 2 else { return nil }
      return BridgeLine(island: b.island, name: b.name, from: SIMD2(head.x, head.y), to: SIMD2(b.foot[0] * 1000, b.foot[1] * 1000))
    }
  }

  /// A road's drawn corners, metres; empty for roads that follow the coast or a river.
  public func corners(road name: String) -> [SIMD2<Double>] {
    guard let plan = design.roads.first(where: { $0.name == name }), plan.follow == nil else { return [] }
    return plan.path.filter { $0.count >= 2 }.map { SIMD2($0[0] * 1000, $0[1] * 1000) }
  }

  /// Which towns stand at which junctions.
  public var towns: [String: Town.Kind] {
    Dictionary(design.towns.compactMap { row in row.count > 1 ? Town.Kind(rawValue: row[1]).map { (row[0], $0) } : nil },
               uniquingKeysWith: { a, _ in a })
  }
}


// MARK: - Ground on disk

nonisolated extension IslandPreview {
  static func fnv(_ text: String) -> String {
    var hash: UInt64 = 0xcbf2_9ce4_8422_2325
    for byte in text.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
    return String(hash, radix: 16)
  }

  /// The grid as `AeoliaLand.extent` lays it out; anything else is ignored.
  static func readGrid(_ url: URL) -> Field? {
    guard let data = try? Data(contentsOf: url), data.count > 12 else { return nil }
    let header = data.prefix(12).withUnsafeBytes { Array($0.bindMemory(to: Int32.self)) }
    let nx = Int(header[0]), ny = Int(header[1]), channels = Int(header[2])
    guard channels == AeoliaLand.Channel.count, data.count == 12 + nx * ny * channels * 4 else { return nil }
    let values = data.dropFirst(12).withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    let e = AeoliaLand.extent
    return Field(minX: e.minX, minY: e.minY, step: AeoliaLand.step, nx: nx, ny: ny, channels: channels, values: values)
  }

  static func writeGrid(_ grid: Field, to url: URL) {
    var data = Data()
    for v in [grid.nx, grid.ny, grid.channels] { withUnsafeBytes(of: Int32(v)) { data.append(contentsOf: $0) } }
    grid.values.withUnsafeBytes { data.append(contentsOf: $0) }
    let folder = url.deletingLastPathComponent()
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try? data.write(to: url, options: .atomic)
    // A few designs' worth: older grids go.
    let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
    let dated = files.filter { $0.pathExtension == "grid" }.map { f in
      (f, (try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast)
    }.sorted { $0.1 > $1.1 }
    for (old, _) in dated.dropFirst(8) { try? FileManager.default.removeItem(at: old) }
  }
}
