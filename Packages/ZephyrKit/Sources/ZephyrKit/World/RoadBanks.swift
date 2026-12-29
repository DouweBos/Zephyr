import Foundation

/// Grassy banks beside the roads, in stretches of a few hundred metres shaped by noise: a low berm in the polder, a
/// bank a couple of metres high in the hills, and steeper cuttings where the road runs below the hillside. They start
/// past the level shoulder, so the road, its verge and the ride's gradients never move, and stay off junctions, towns,
/// quays and bridges, the dunes, the marsh and the dyke tops.
nonisolated struct RoadBanks: Sendable {
  /// A place banks keep clear of, out to `radius` metres and easing back in over `RoadBanks.fadeM`.
  struct Clear: Sendable {
    let x: Double, y: Double, radius: Double
  }

  private let clears: [Int64: [Clear]]
  static let cellM = 256.0
  static let fadeM = 60.0
  /// Clearance round every junction, so a bank never rises across a side road or a fork.
  static let junctionM = 45.0
  /// Clearance from either end of a bridge.
  static let bridgeM = 70.0
  /// Across the road: the bank rises from the shoulder to its crest here, holds, and eases off between these.
  static let crest = (from: WorldMap.shoulderM + 0.4, to: WorldMap.shoulderM + 6.0)
  static let tail = (from: 26.0, to: 42.0)
  /// Crest heights, metres: polder berms and hill banks.
  static let polderM = 1.3
  static let hillM = 3.2

  init(junctions: [Junction], roads: [Road], islands: [ClimbIsland]) {
    var list: [Clear] = []
    let byID = Dictionary(junctions.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    for town in Town.aeolia {
      if let j = byID[town.junction] { list.append(Clear(x: j.x, y: j.y, radius: town.spreadM)) }
    }
    // The climbs' feet keep a village round them.
    for island in islands {
      if let j = byID[island.footJunction] { list.append(Clear(x: j.x, y: j.y, radius: 420)) }
    }
    for j in junctions { list.append(Clear(x: j.x, y: j.y, radius: Self.junctionM)) }
    for road in roads {
      for span in road.bridges {
        for metres in [span.lowerBound, span.upperBound] {
          let i = min(road.samples.count - 1, max(0, Int((metres / Route.spacing).rounded())))
          list.append(Clear(x: road.samples[i].x, y: road.samples[i].y, radius: Self.bridgeM))
        }
      }
    }
    var clears: [Int64: [Clear]] = [:]
    for clear in list {
      let reach = clear.radius + Self.fadeM
      let x0 = Self.cell(clear.x - reach), x1 = Self.cell(clear.x + reach)
      let y0 = Self.cell(clear.y - reach), y1 = Self.cell(clear.y + reach)
      for cx in x0...x1 {
        for cy in y0...y1 { clears[WorldMap.key(cx, cy), default: []].append(clear) }
      }
    }
    self.clears = clears
  }

  static func cell(_ v: Double) -> Int { Int(floor(v / cellM)) }

  /// How far a point is from every place banks keep clear of: 0 inside one, 1 well away.
  func open(_ x: Double, _ y: Double) -> Double {
    guard let near = clears[WorldMap.key(Self.cell(x), Self.cell(y))] else { return 1 }
    var w = 1.0
    for c in near {
      let d = hypot(c.x - x, c.y - y)
      if d < c.radius + Self.fadeM { w = min(w, smoothstep(c.radius, c.radius + Self.fadeM, d)) }
      if w == 0 { break }
    }
    return w
  }

  /// How strongly a stretch of road is banked at a point (0 to 1): runs of a few hundred metres with open gaps between.
  static func stretch(_ x: Double, _ y: Double) -> Double {
    smoothstep(-0.18, 0.12, Noise.fbm(x / 260, y / 260, octaves: 3, seed: 0xBA4C))
  }

  /// Metres the ground beside `road` rises above the plain shoulder-to-hillside blend at a point, and how much of the
  /// cutting's steeper wall applies there (0 to 1).
  func bank(_ x: Double, _ y: Double, road: RoadHit, roadClass: RoadClass, raw: Double, onClimb: Bool) -> (rise: Double, cut: Double) {
    let side = road.roadsideM
    guard side > Self.crest.from, side < Self.tail.to, !road.bridge, road.surface != .boardwalk, roadClass != .dyke else {
      return (0, 0)
    }
    let amount = Self.stretch(x, y) * open(x, y)
    guard amount > 0 else { return (0, 0) }
    let polder = onClimb ? 0 : IslandTerrain.polder(x: x, y: y)
    let bare = onClimb ? 0 : max(IslandTerrain.cover(.dunes, x: x, y: y), IslandTerrain.cover(.marsh, x: x, y: y))
    // A pass road's hillside is its bank: it gets the steeper cutting, no berm along the drop or between hairpins.
    let berm = roadClass == .pass ? 0.0 : 1.0
    // A fill slope falls away from the road: no bank rises on its downhill side.
    let uphill = smoothstep(-3, 0.5, raw - road.elevationM)
    let height = (Self.polderM + (Self.hillM - Self.polderM) * (1 - polder)) * (0.8 + 0.35 * Noise.value(x / 45, y / 45, seed: 0x5E))
    let across = smoothstep(Self.crest.from, Self.crest.to, side) * smoothstep(Self.tail.to, Self.tail.from, side)
    let w = amount * (1 - bare) * (1 - polder * (1 - Self.ditchClear(x, y)))
    return (height * across * w * berm * uphill, w * (1 - polder))
  }

  /// The ditches' grid in the polder (every 70 m east and 210 m north): a bank stops where one passes under the road.
  static func ditchClear(_ x: Double, _ y: Double) -> Double {
    let ex = abs((x / 70).truncatingRemainder(dividingBy: 1) + (x < 0 ? 1 : 0) - 0.5) * 70
    let z = -y
    let ez = abs((z / 210).truncatingRemainder(dividingBy: 1) + (z < 0 ? 1 : 0) - 0.5) * 210
    return smoothstep(33, 26, max(ex, ez - 70))
  }
}
