import Foundation

/// A rideable road from one map tile, cut at the tile's edges, in latitude and longitude.
nonisolated struct RoadLine: Sendable {
  let points: [(lat: Double, lon: Double)]
  /// Cost per metre: cycling-friendly roads cheaper, busy ones dearer.
  let factor: Double

  /// Each tile's rideable roads, cut exactly at its square so the next tile's pick up where they end.
  static func lines(in tile: MapTile, _ vt: VectorTile) -> [RoadLine] {
    guard let layer = vt["transportation"] else { return [] }
    var out: [RoadLine] = []
    for f in layer.features where f.kind == .line {
      guard let factor = RoadCost.factor(f) else { continue }
      for run in f.geometry {
        for piece in clip(run, extent: layer.extent) where piece.count >= 2 {
          out.append(RoadLine(points: piece.map { tile.latLon(u: $0.x / layer.extent, v: $0.y / layer.extent) }, factor: factor))
        }
      }
    }
    return out
  }

  /// A line cut to 0...extent: the tile's buffer overlaps its neighbours', so lines are cut where the tiles meet.
  static func clip(_ run: [(x: Double, y: Double)], extent e: Double) -> [[(x: Double, y: Double)]] {
    var pieces: [[(x: Double, y: Double)]] = [], current: [(x: Double, y: Double)] = []
    for (a, b) in zip(run, run.dropFirst()) {
      guard let (p, q) = clipSegment(a, b, extent: e) else {
        if current.count >= 2 { pieces.append(current) }
        current = []
        continue
      }
      if let last = current.last, abs(last.x - p.x) < 1e-9, abs(last.y - p.y) < 1e-9 {
        current.append(q)
      } else {
        if current.count >= 2 { pieces.append(current) }
        current = [p, q]
      }
    }
    if current.count >= 2 { pieces.append(current) }
    return pieces
  }

  /// Liang–Barsky: the part of a segment inside the square, or nil.
  static func clipSegment(_ a: (x: Double, y: Double), _ b: (x: Double, y: Double),
                          extent e: Double) -> ((x: Double, y: Double), (x: Double, y: Double))? {
    let dx = b.x - a.x, dy = b.y - a.y
    var t0 = 0.0, t1 = 1.0
    for (p, q) in [(-dx, a.x), (dx, e - a.x), (-dy, a.y), (dy, e - a.y)] {
      if p == 0 {
        if q < 0 { return nil }
      } else {
        let r = q / p
        if p < 0 { t0 = max(t0, r) } else { t1 = min(t1, r) }
        if t0 > t1 { return nil }
      }
    }
    guard t1 - t0 > 1e-9 else { return nil }
    return ((a.x + dx * t0, a.y + dy * t0), (a.x + dx * t1, a.y + dy * t1))
  }
}

/// What a metre of each OpenMapTiles road class costs a cyclist: quiet roads and cycleways are preferred, busy
/// ones avoided unless they save a long way round; motorways, footpaths and anything closed to bikes aren't ridden.
nonisolated enum RoadCost {
  static let cycleway = 0.8, quiet = 1.0, secondary = 1.2, track = 1.3, primary = 1.6, trunk = 3.0
  static let unpaved = 1.5
  /// The cheapest factor, so the search's straight-line estimate never overshoots.
  static let cheapest = cycleway

  static func factor(_ f: VectorTile.Feature) -> Double? {
    let cls = f.string("class") ?? "", bicycle = f.string("bicycle")
    if bicycle == "no" || (f.string("access") == "no" && !["yes", "designated"].contains(bicycle ?? "")) { return nil }
    let base: Double
    switch cls {
    case "path":
      guard f.string("subclass") == "cycleway" || ["yes", "designated"].contains(bicycle ?? "") else { return nil }
      base = cycleway
    case "minor", "tertiary": base = quiet
    case "secondary", "service", "busway": base = secondary
    case "track": base = track
    case "primary": base = primary
    case "trunk": base = trunk
    default: return nil
    }
    return f.string("surface") == "unpaved" && cls != "track" ? base * unpaved : base
  }
}

/// The map's rideable roads as a graph in local metres: ends that meet (across a tile edge too) are one junction,
/// and a road ending against another's side joins it there. Searched with A* for the cheapest way between points.
nonisolated struct RoadGraph: Sendable {
  struct Edge: Sendable {
    let to: Int
    let lengthM: Double
    let cost: Double
  }

  /// Ends closer than this are one junction: two tiles' cuts of one road meet within a metre, the tiles' grid
  /// rounding being about 0.5 m at zoom 14.
  static let joinM = 2.0
  /// A road ending this close to another's side joins it, where the map left out the junction's shared point.
  static let sideJoinM = 3.0
  static let cellM = 50.0

  let frame: GeoFrame
  private(set) var nodes: [(x: Double, y: Double)] = []
  private(set) var edges: [[Edge]] = []
  private var segments: [(a: Int, b: Int, factor: Double)] = []
  private var segmentIndex: [Int64: [Int]] = [:]

  init(frame: GeoFrame, lines: [RoadLine], joinM: Double = joinM, sideJoinM: Double = sideJoinM) {
    self.frame = frame
    var lookup: [Int64: [Int]] = [:]
    func node(_ p: (x: Double, y: Double)) -> Int {
      let cx = Int(floor(p.x / max(0.01, joinM))), cy = Int(floor(p.y / max(0.01, joinM)))
      var best: (Int, Double)?
      for i in cx - 1...cx + 1 {
        for j in cy - 1...cy + 1 {
          for k in lookup[WorldMap.key(i, j)] ?? [] {
            let d = hypot(nodes[k].x - p.x, nodes[k].y - p.y)
            if d <= joinM, d < (best?.1 ?? .infinity) { best = (k, d) }
          }
        }
      }
      if let best { return best.0 }
      nodes.append(p)
      lookup[WorldMap.key(cx, cy), default: []].append(nodes.count - 1)
      return nodes.count - 1
    }
    var seen = Set<Int64>(), raw: [(a: Int, b: Int, factor: Double)] = []
    for line in lines {
      let ids = line.points.map { p in node(frame.xy(lat: p.lat, lon: p.lon)) }
      for (a, b) in zip(ids, ids.dropFirst()) where a != b && seen.insert(WorldMap.key(min(a, b), max(a, b))).inserted {
        raw.append((a, b, line.factor))
      }
    }
    segments = raw
    reindex()
    joinSides(within: sideJoinM)
    edges = Array(repeating: [], count: nodes.count)
    for s in segments { link(s.a, s.b, factor: s.factor) }
  }

  /// Ends of roads that lead nowhere, as a road's dead end or a tile edge left unjoined.
  var deadEnds: [Int] { edges.indices.filter { edges[$0].count == 1 } }

  private mutating func reindex() {
    segmentIndex = [:]
    for k in segments.indices { index(k) }
  }

  private mutating func index(_ k: Int) {
    let a = nodes[segments[k].a], b = nodes[segments[k].b]
    for cx in Self.cell(min(a.x, b.x))...Self.cell(max(a.x, b.x)) {
      for cy in Self.cell(min(a.y, b.y))...Self.cell(max(a.y, b.y)) { segmentIndex[WorldMap.key(cx, cy), default: []].append(k) }
    }
  }

  static func cell(_ v: Double) -> Int { Int(floor(v / cellM)) }

  private mutating func link(_ a: Int, _ b: Int, factor: Double) {
    let length = hypot(nodes[a].x - nodes[b].x, nodes[a].y - nodes[b].y)
    edges[a].append(Edge(to: b, lengthM: length, cost: length * factor))
    edges[b].append(Edge(to: a, lengthM: length, cost: length * factor))
  }

  /// The nearest point on any road to `p`, within `radius`: the segment, where along it, and how far off.
  private func nearestSegment(_ p: (x: Double, y: Double), within radius: Double,
                              excluding node: Int? = nil) -> (k: Int, t: Double, d: Double)? {
    var best: (k: Int, t: Double, d: Double)?
    var checked = Set<Int>()
    for cx in Self.cell(p.x - radius)...Self.cell(p.x + radius) {
      for cy in Self.cell(p.y - radius)...Self.cell(p.y + radius) {
        for k in segmentIndex[WorldMap.key(cx, cy)] ?? [] where checked.insert(k).inserted {
          let s = segments[k]
          if let node, s.a == node || s.b == node { continue }
          let a = nodes[s.a], b = nodes[s.b], ex = b.x - a.x, ey = b.y - a.y
          let t = min(1, max(0, ((p.x - a.x) * ex + (p.y - a.y) * ey) / max(1e-9, ex * ex + ey * ey)))
          let d = hypot(p.x - a.x - ex * t, p.y - a.y - ey * t)
          if d <= radius, d < (best?.d ?? .infinity) { best = (k, t, d) }
        }
      }
    }
    return best
  }

  /// Dead ends lying against another road's side are joined to it, splitting that road there.
  private mutating func joinSides(within radius: Double) {
    var degree = [Int](repeating: 0, count: nodes.count)
    for s in segments {
      degree[s.a] += 1
      degree[s.b] += 1
    }
    var splits: [Int: [(t: Double, node: Int)]] = [:]
    for n in nodes.indices where degree[n] == 1 {
      guard radius > 0, let hit = nearestSegment(nodes[n], within: radius, excluding: n) else { continue }
      let s = segments[hit.k]
      if hit.t <= 0 || hit.t >= 1 {
        // Against the other road's end: one junction.
        segments.append((n, hit.t <= 0 ? s.a : s.b, s.factor))
      } else {
        splits[hit.k, default: []].append((hit.t, n))
      }
    }
    guard !splits.isEmpty else { return }
    var out: [(a: Int, b: Int, factor: Double)] = []
    for (k, s) in segments.enumerated() {
      guard let cuts = splits[k] else { out.append(s); continue }
      let chain = [s.a] + cuts.sorted { $0.t < $1.t }.map(\.node) + [s.b]
      for (a, b) in zip(chain, chain.dropFirst()) where a != b { out.append((a, b, s.factor)) }
    }
    segments = out
    reindex()
  }

  /// Puts a point onto the nearest road within `radius`, as a junction of its own; nil when no road is that close.
  mutating func attach(x: Double, y: Double, within radius: Double) -> Int? {
    guard let hit = nearestSegment((x, y), within: radius) else { return nil }
    let s = segments[hit.k], a = nodes[s.a], b = nodes[s.b]
    let q = (x: a.x + (b.x - a.x) * hit.t, y: a.y + (b.y - a.y) * hit.t)
    if hypot(q.x - a.x, q.y - a.y) < 0.5 { return s.a }
    if hypot(q.x - b.x, q.y - b.y) < 0.5 { return s.b }
    nodes.append(q)
    edges.append([])
    let n = nodes.count - 1
    link(n, s.a, factor: s.factor)
    link(n, s.b, factor: s.factor)
    return n
  }

  /// The cheapest way from one junction to another, as the junctions along it; nil when they aren't connected.
  func path(from start: Int, to goal: Int) -> [Int]? {
    guard start != goal else { return [start] }
    let target = nodes[goal]
    func estimate(_ n: Int) -> Double { hypot(nodes[n].x - target.x, nodes[n].y - target.y) * RoadCost.cheapest }
    var best = [Double](repeating: .infinity, count: nodes.count), from = [Int](repeating: -1, count: nodes.count)
    var open = BinaryHeap<Int>()
    best[start] = 0
    open.push(start, priority: estimate(start))
    while let (priority, n) = open.pop() {
      if n == goal { break }
      // A stale entry: this junction was reached more cheaply since it was queued.
      if priority - estimate(n) > best[n] + 1e-9 { continue }
      for e in edges[n] {
        let cost = best[n] + e.cost
        if cost < best[e.to] {
          best[e.to] = cost
          from[e.to] = n
          open.push(e.to, priority: cost + estimate(e.to))
        }
      }
    }
    guard best[goal].isFinite else { return nil }
    var path = [goal]
    while let last = path.last, last != start { path.append(from[last]) }
    return path.reversed()
  }

  func point(_ n: Int) -> (x: Double, y: Double) { nodes[n] }
}
