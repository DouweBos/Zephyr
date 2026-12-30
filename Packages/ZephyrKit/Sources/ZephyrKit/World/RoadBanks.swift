import Foundation

/// Grassy banks beside the roads, in stretches of a few hundred metres shaped by noise: a low berm in the polder, a
/// bank several metres high in the hills, and steeper cuttings where the road runs below the hillside; along other
/// stretches of polder road a water-filled ditch instead. They start past the level shoulder, so the road, its verge
/// and the ride's gradients never move, and stay off junctions, towns, quays and bridges, the dunes and the marsh; a
/// dyke's top keeps only the ditch at its foot.
nonisolated struct RoadBanks: Sendable {
  /// A place banks keep clear of, out to `radius` metres and easing back in over `RoadBanks.fadeM`.
  struct Clear: Sendable {
    let x: Double, y: Double, radius: Double
  }

  private let clears: [Int64: [Clear]]
  static let cellM = 256.0
  static let fadeM = 40.0
  /// Clearance round every junction, so a bank never rises across a side road or a fork.
  static let junctionM = 45.0
  /// Clearance from either end of a bridge.
  static let bridgeM = 70.0
  /// Across the road: the bank rises from the shoulder to its crest here, holds, and eases off between these.
  static let crest = (from: WorldMap.shoulderM + 0.4, to: WorldMap.shoulderM + 6.5)
  static let tail = (from: 24.0, to: 40.0)
  /// Along steep stretches of hill road the bank's face stands close and steep instead, a sunken lane's grassy wall:
  /// its foot about 1.5 m off the tarmac (1.2 m past where the verge begins), its crest 4 m further, about 48° on
  /// average and near 60° at its steepest.
  static let steepCrest = (from: RoadSurface.asphalt.vergeM(halfWidth: WorldMap.roadHalfWidth) + 1.2,
                           to: RoadSurface.asphalt.vergeM(halfWidth: WorldMap.roadHalfWidth) + 5.2)
  /// Crest heights, metres: polder berms and hill banks.
  static let polderM = 1.3
  static let hillM = 4.4
  /// A polder road's ditch across the road (roadside metres, as `crest`): its banks fall from `top.from` to its flat
  /// bed between `bed`, rise again to `top.to`; `depthM` deep, the water `waterM` over the bed.
  static let ditchTop = (from: WorldMap.shoulderM + 0.8, to: WorldMap.shoulderM + 4.4)
  static let ditchBed = (from: WorldMap.shoulderM + 2.0, to: WorldMap.shoulderM + 3.2)
  static let ditchM = (depth: 0.85, water: 0.3)
  /// Where the ditch's water runs, roadside metres.
  static let ditchMiddleM = (ditchBed.from + ditchBed.to) / 2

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

  /// How strongly a stretch of road is banked at a point (0 to 1): runs of a few hundred metres, most of the roadside,
  /// with open gaps between.
  static func stretch(_ x: Double, _ y: Double) -> Double {
    smoothstep(-0.3, -0.02, Noise.fbm(x / 260, y / 260, octaves: 3, seed: 0xBA4C))
  }

  /// How much of a stretch's bank is the steep close face (0 to 1): runs of a couple of hundred metres.
  static func steepness(_ x: Double, _ y: Double) -> Double {
    smoothstep(-0.05, 0.2, Noise.fbm(x / 210, y / 210, octaves: 2, seed: 0x57EE))
  }

  /// How much a stretch of polder road runs beside a ditch rather than a berm (0 to 1): runs of a few hundred metres.
  static func ditchStretch(_ x: Double, _ y: Double) -> Double {
    smoothstep(-0.12, 0.12, Noise.fbm(x / 320, y / 320, octaves: 2, seed: 0xD17C))
  }

  /// How fully a roadside point is in a polder road's ditch (0 to 1): open polder away from junctions and bridges, off
  /// the boardwalk and the climbs; along a dyke road it runs at the dyke's foot on the polder side.
  func ditch(_ x: Double, _ y: Double, road: RoadHit, roadClass: RoadClass, onClimb: Bool) -> Double {
    guard !onClimb, !road.bridge, road.surface != .boardwalk else { return 0 }
    let polder = smoothstep(0.5, 0.8, IslandTerrain.polder(x: x, y: y))
    guard polder > 0 else { return 0 }
    return polder * Self.ditchStretch(x, y) * smoothstep(0.5, 1, open(x, y)) * Self.ditchClear(x, y)
  }

  /// Metres the ground beside `road` rises above the plain shoulder-to-hillside blend at a point, and how much of the
  /// cutting's steeper wall applies there (0 to 1).
  func bank(_ x: Double, _ y: Double, road: RoadHit, roadClass: RoadClass, raw: Double, onClimb: Bool) -> (rise: Double, cut: Double) {
    let side = road.roadsideM
    guard side > Self.steepCrest.from, side < Self.tail.to, !road.bridge, road.surface != .boardwalk else { return (0, 0) }
    let ditch = side < Self.ditchTop.to ? self.ditch(x, y, road: road, roadClass: roadClass, onClimb: onClimb) : 0
    let dip = ditch * Self.ditchM.depth * smoothstep(Self.ditchTop.from, Self.ditchBed.from, side)
      * smoothstep(Self.ditchTop.to, Self.ditchBed.to, side)
    // A dyke's crest carries no berm or bank, only the ditch at its foot.
    guard roadClass != .dyke else { return (-dip, 0) }
    let amount = Self.stretch(x, y) * open(x, y) * (1 - (onClimb ? 0 : Self.ditchStretch(x, y) * IslandTerrain.polder(x: x, y: y)))
    guard amount > 0 else { return (-dip, 0) }
    let polder = onClimb ? 0 : IslandTerrain.polder(x: x, y: y)
    let bare = onClimb ? 0 : max(IslandTerrain.cover(.dunes, x: x, y: y), IslandTerrain.cover(.marsh, x: x, y: y))
    // A pass road's hillside is its bank: it gets the steeper cutting, no berm along the drop or between hairpins.
    let berm = roadClass == .pass ? 0.0 : 1.0
    // A fill slope falls away from the road: no bank rises on its downhill side.
    let uphill = smoothstep(-3, 0.5, raw - road.elevationM)
    let height = (Self.polderM + (Self.hillM - Self.polderM) * (1 - polder)) * (0.8 + 0.35 * Noise.value(x / 45, y / 45, seed: 0x5E))
    // Off the polder, along steep stretches, the face draws in to the road and stands steep.
    let steep = Self.steepness(x, y) * (1 - polder) * berm
    let from = Self.crest.from + (Self.steepCrest.from - Self.crest.from) * steep
    let to = Self.crest.to + (Self.steepCrest.to - Self.crest.to) * steep
    let across = smoothstep(from, to, side) * smoothstep(Self.tail.to, Self.tail.from, side)
    let w = amount * (1 - bare) * (1 - polder * (1 - Self.ditchClear(x, y)))
    return (height * across * w * berm * uphill - dip, w * (1 - polder))
  }

  /// The ditches' grid in the polder (every 70 m east and 210 m north): a bank stops where one passes under the road.
  static func ditchClear(_ x: Double, _ y: Double) -> Double {
    let ex = abs((x / 70).truncatingRemainder(dividingBy: 1) + (x < 0 ? 1 : 0) - 0.5) * 70
    let z = -y
    let ez = abs((z / 210).truncatingRemainder(dividingBy: 1) + (z < 0 ? 1 : 0) - 0.5) * 210
    return smoothstep(33, 26, max(ex, ez - 70))
  }
}
