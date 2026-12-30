import Foundation

/// The climb islands' junctions and roads, joined to Aeolia's network: a bridge from the bridgehead to the climb's
/// foot, then the climb itself to its top, a dead end where free rides turn round.
nonisolated extension ClimbIsland {
  public var footJunction: String { "\(id)-foot" }
  public var topJunction: String { "\(id)-top" }
  /// The town or hamlet the climb starts from, as its side is named.
  public var footName: String {
    climb.side.hasPrefix("from ") ? String(climb.side.dropFirst(5)) : climb.side
  }

  var junctions: [Junction] {
    let r = road
    return [
      Junction(id: footJunction, name: footName, x: r[0].x, y: r[0].y, elevationM: r[0].elevationM),
      Junction(id: topJunction, name: climb.name, x: r[r.count - 1].x, y: r[r.count - 1].y,
               elevationM: r[r.count - 1].elevationM),
    ]
  }

  /// Bridges and climbs for every island, numbered on from `firstID`, with which roads are decks in the air.
  static func roads(_ islands: [ClimbIsland], junctions: [Junction], firstID: Int) -> (roads: [Road], decks: [Int: BridgeKind]) {
    var roads: [Road] = [], decks: [Int: BridgeKind] = [:]
    for island in islands {
      let climb = island.road
      // Imported routes' islands have no bridge: the climb road is all there is.
      if let head = junctions.first(where: { $0.id == island.bridgehead }) {
        let bridgeID = firstID + roads.count
        roads.append(island.bridge(from: head, to: climb, id: bridgeID))
        if island.bridge.isDeck { decks[bridgeID] = island.bridge }
      } else if !island.climb.isImported {
        continue
      }
      var up = Road(id: firstID + roads.count, name: "\(island.climb.name) \(island.climb.side)", from: island.footJunction,
                    to: island.topJunction, samples: Self.even(island.climb.isImported ? climb : Road.withoutSpurs(climb)))
      let scale = up.lengthM / max(1, Self.length(climb))
      let laid = island.climb.surfaces.map { s in
        SurfaceStretch(startM: s.startM * scale, endM: s.endM * scale, surface: s.surface,
                       name: s.surface == .cobbles && s.endM > Self.length(climb) * 0.4 && !island.climb.isImported ? island.climb.name : nil)
      }
      // The Flemish climbs are kerbless lanes between the fields; the mountains are passes.
      up.lay(laid, as: island.climb.roadClass ?? (island.climb.country == "Belgium" ? .lane : .pass))
      roads.append(up)
    }
    return (roads, decks)
  }

  /// The bridge: out from the bridgehead, curving to arrive in line with the climb's first metres, at an even grade.
  func bridge(from head: Junction, to climb: [RoadSample], id: Int) -> Road {
    let foot = climb[0], ahead = climb[min(climb.count - 1, 40)]
    let dx = ahead.x - foot.x, dy = ahead.y - foot.y, d = max(1, hypot(dx, dy))
    let approach = (foot.x - dx / d * 700, foot.y - dy / d * 700)
    let middle = ((head.x + approach.0) / 2, (head.y + approach.1) / 2)
    let line = RoadBuilder.resample(RoadBuilder.spline([(head.x, head.y), middle, approach, (foot.x, foot.y)]),
                                    spacing: Route.spacing)
    let heights = RoadBuilder.steadyProfile(line, start: head.elevationM, end: foot.elevationM)
    let samples = zip(line, heights).map { RoadSample(x: $0.0.0, y: $0.0.1, elevationM: $0.1) }
    var road = Road(id: id, name: bridgeName, from: bridgehead, to: footJunction, samples: samples)
    road.lay([])
    return road
  }

  static func length(_ samples: [RoadSample]) -> Double {
    zip(samples, samples.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
  }

  /// The surveyed road respaced every `Route.spacing` metres, heights following along.
  static func even(_ samples: [RoadSample]) -> [RoadSample] {
    let line = RoadBuilder.resample(samples.map { ($0.x, $0.y) }, spacing: Route.spacing)
    var walked = [0.0]
    for (a, b) in zip(samples, samples.dropFirst()) { walked.append(walked[walked.count - 1] + hypot(b.x - a.x, b.y - a.y)) }
    let total = walked[walked.count - 1], step = total / Double(max(1, line.count - 1))
    var k = 0
    return line.enumerated().map { i, p in
      let target = Double(i) * step
      while k < walked.count - 2, walked[k + 1] < target { k += 1 }
      let span = max(1e-9, walked[k + 1] - walked[k]), w = min(1, max(0, (target - walked[k]) / span))
      return RoadSample(x: p.0, y: p.1, elevationM: samples[k].elevationM + (samples[k + 1].elevationM - samples[k].elevationM) * w)
    }
  }
}

nonisolated extension Road {
  /// Mountain passes and their bridges are two-lane roads, narrower than Aeolia's main roads (the Koppenberg a lane).
  public static let climbHalfWidth = RoadClass.pass.halfWidth

  mutating func lay(_ laid: [SurfaceStretch], as kind: RoadClass = .pass) {
    roadClass = kind
    halfWidth = kind.halfWidth
    surfaces = SurfaceLayout.cover(laid, length: lengthM, halfWidth: halfWidth).map {
      SurfaceStretch(startM: $0.startM, endM: $0.endM, surface: $0.surface, name: $0.name,
                     halfWidth: min(halfWidth, $0.surface.narrowHalfWidth ?? .infinity))
    }
  }

  /// A classic climb's survey without its spurs: a point the line runs out to and straight back from (turning past
  /// 160°), which no road does and riders would have to spin round on the spot. Imported tracks clean up their own.
  static func withoutSpurs(_ samples: [RoadSample]) -> [RoadSample] {
    var out = samples
    var i = 1
    while i < out.count - 1 {
      let a = out[i - 1], b = out[i], c = out[i + 1]
      let ux = b.x - a.x, uy = b.y - a.y, vx = c.x - b.x, vy = c.y - b.y
      let lengths = hypot(ux, uy) * hypot(vx, vy)
      if lengths > 0, (ux * vx + uy * vy) / lengths < cos(160 * Double.pi / 180) {
        out.remove(at: i)
        i = max(1, i - 1)
      } else {
        i += 1
      }
    }
    return out
  }
}
