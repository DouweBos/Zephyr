import Foundation

/// Cows, sheep and horses: herds in the polder's fenced pastures, flocks on the meadows and heath. Placed per square of ground
/// from its coordinates, so they are the same every ride and never need a list of the whole island.
extension LifeLayout {
  /// The polder's parcels, as Zephyr World's terrain and fences lay them out: 70 m across, 210 m long, x by -y.
  static let parcel = (x: 70.0, z: 210.0)
  /// Animals keep this far inside a parcel, clear of its ditch and fence.
  static let parcelMarginM = 7.0
  /// And this far from a road's middle.
  static let animalRoadM = 25.0
  /// Flocks on open grazing, one chance per cell this size.
  static let flockCellM = 120.0

  /// Zephyr World's `parcel_pick` (ground_cover.gd and the terrain shader): under 0.35 crops, under 0.75 pasture,
  /// else hay. The same integer hash, so a herd here stands inside a fenced pasture there.
  static func parcelPick(_ cx: Int, _ cz: Int) -> Double {
    let mask: UInt64 = 0xFFFF_FFFF
    let a = UInt64(bitPattern: Int64(cx)) & mask, b = UInt64(bitPattern: Int64(cz)) & mask
    var h = ((a &* 73_856_093) ^ (b &* 19_349_663)) & mask
    h ^= h >> 13
    h = (h &* 1_274_126_177) & mask
    h ^= h >> 16
    return Double(h & 65535) / 65535
  }

  static func animals(minX: Double, minY: Double, size: Double, map: WorldMap) -> [LifeSpot] {
    herds(minX: minX, minY: minY, size: size, map: map) + flocks(minX: minX, minY: minY, size: size, map: map)
  }

  static func grazing(_ x: Double, _ y: Double, map: WorldMap) -> Bool {
    (map.nearestRoad(x: x, y: y)?.distanceM ?? 999) > animalRoadM && map.island(x: x, y: y) == nil
      && IslandTerrain.waterLevel(x: x, y: y) == nil && map.terrain(x: x, y: y) > 1
  }

  /// Of each kind, how many in a herd and how many of them lie down.
  static let herdSizes: [LifeSpot.Kind: ClosedRange<Int>] = [.cow: 4...9, .sheep: 8...16, .horse: 2...5]
  static let lying: [LifeSpot.Kind: Double] = [.cow: 0.25, .sheep: 0.2, .horse: 0.08]

  /// A herd in four pastures out of ten, grazing together somewhere in it: cows mostly, now and then sheep or horses.
  static func herds(minX: Double, minY: Double, size: Double, map: WorldMap) -> [LifeSpot] {
    var out: [LifeSpot] = []
    let z0 = -(minY + size), z1 = -minY
    for cx in Int(floor(minX / parcel.x))...Int(floor((minX + size) / parcel.x)) {
      for cz in Int(floor(z0 / parcel.z))...Int(floor(z1 / parcel.z)) {
        let pick = parcelPick(cx, cz)
        guard pick >= 0.35, pick < 0.75 else { continue }
        var rng = random(cx, cz, 55)
        guard Double.random(in: 0..<1, using: &rng) < 0.4 else { continue }
        let left = Double(cx) * parcel.x + parcelMarginM, right = Double(cx + 1) * parcel.x - parcelMarginM
        let near = Double(cz) * parcel.z + parcelMarginM, far = Double(cz + 1) * parcel.z - parcelMarginM
        let centre = (x: Double.random(in: left + 8...right - 8, using: &rng), z: Double.random(in: near + 20...far - 20, using: &rng))
        guard IslandTerrain.polder(x: centre.x, y: -centre.z) > 0.6 else { continue }
        let roll = Double.random(in: 0..<1, using: &rng)
        let kind: LifeSpot.Kind = roll < 0.2 ? .sheep : roll < 0.32 ? .horse : .cow
        let breed = Int.random(in: 0..<4, using: &rng)
        let facing = Double.random(in: 0..<(2 * .pi), using: &rng)
        for _ in 0..<Int.random(in: herdSizes[kind]!, using: &rng) {
          let x = min(right, max(left, centre.x + Double.random(in: -12...12, using: &rng)))
          let z = min(far, max(near, centre.z + Double.random(in: -26...26, using: &rng)))
          // Most of a herd faces roughly one way, as it grazes along the parcel.
          let y = -z, turn = Double.random(in: -1.1...1.1, using: &rng)
          let down = Double.random(in: 0..<1, using: &rng) < lying[kind]!
          // Drawn before the bounds check, so every square of ground sees the same herd.
          guard x >= minX, x < minX + size, y >= minY, y < minY + size, grazing(x, y, map: map) else { continue }
          var animal = LifeSpot(kind: kind, x: x, y: y, heading: facing + turn)
          animal.variant = breed + (down ? LifeSpot.lyingVariant : 0)
          out.append(animal)
        }
      }
    }
    return out
  }

  /// Sheep on the meadows, heath and dunes: a flock in about one cell in five where that grazing is.
  static func flocks(minX: Double, minY: Double, size: Double, map: WorldMap) -> [LifeSpot] {
    var out: [LifeSpot] = []
    for i in Int(floor(minX / flockCellM))...Int(floor((minX + size) / flockCellM)) {
      for j in Int(floor(minY / flockCellM))...Int(floor((minY + size) / flockCellM)) {
        var rng = random(i, j, 66)
        guard Double.random(in: 0..<1, using: &rng) < 0.2 else { continue }
        let cx = (Double(i) + Double.random(in: 0.2...0.8, using: &rng)) * flockCellM
        let cy = (Double(j) + Double.random(in: 0.2...0.8, using: &rng)) * flockCellM
        let open = IslandTerrain.cover(.meadow, x: cx, y: cy) + IslandTerrain.cover(.heath, x: cx, y: cy)
          + IslandTerrain.cover(.dunes, x: cx, y: cy)
        guard open > 0.6, IslandTerrain.forest(x: cx, y: cy, elevationM: map.terrain(x: cx, y: cy)) < 0.25 else { continue }
        let facing = Double.random(in: 0..<(2 * .pi), using: &rng)
        for _ in 0..<Int.random(in: 6...14, using: &rng) {
          let x = cx + Double.random(in: -18...18, using: &rng), y = cy + Double.random(in: -18...18, using: &rng)
          let turn = Double.random(in: -1.4...1.4, using: &rng), breed = Int.random(in: 0..<2, using: &rng)
          let down = Double.random(in: 0..<1, using: &rng) < lying[.sheep]!
          guard x >= minX, x < minX + size, y >= minY, y < minY + size, grazing(x, y, map: map) else { continue }
          var sheep = LifeSpot(kind: .sheep, x: x, y: y, heading: facing + turn)
          sheep.variant = breed + (down ? LifeSpot.lyingVariant : 0)
          out.append(sheep)
        }
      }
    }
    return out
  }
}
