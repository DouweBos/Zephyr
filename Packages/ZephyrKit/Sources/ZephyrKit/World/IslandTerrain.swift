import Foundation

/// Aeolia, Zephyr Ride's island, as a height field in metres: polders in the west, rolling hills in the middle, a
/// mountain massif in the north-east and the sea all round, with cliffs and beaches where the land meets it.
/// x runs east and y north, in metres from the island's centre.
nonisolated public enum IslandTerrain {
  public static let seaLevel = 0.0
  /// Reclaimed land sits a few metres above the sea, behind its dykes.
  public static let polderLevel = 5.5
  /// The island fits in an ellipse this wide and tall (half-axes, metres).
  public static let radiusX = 12_500.0, radiusY = 10_500.0
  static let seed: UInt64 = 0xAE0_11A

  /// The country a point belongs to; routes and scenery read it.
  public static func style(x: Double, y: Double) -> RouteStyle {
    let w = weights(x: x, y: y)
    if w.mountain > 0.35 { return .alpine }
    if w.polder > 0.5 { return .flats }
    if w.coast > 0.55 { return .coast }
    return .hills
  }

  /// How much a point is reclaimed polder (0 to 1): flat parcels of crops and ditches.
  public static func polder(x: Double, y: Double) -> Double { weights(x: x, y: y).polder }

  /// How much a point is woodland (0 to 1): forests on the hills, thinning out on the polders and up high.
  public static func forest(x: Double, y: Double, elevationM: Double) -> Double {
    let w = weights(x: x, y: y)
    let patches = smoothstep(0.02, 0.3, Noise.fbm(x / 1100, y / 1100, octaves: 3, seed: seed &+ 9))
    return patches * (1 - w.polder * 0.9) * smoothstep(1200, 950, elevationM) * smoothstep(3, 8, elevationM)
  }

  struct Weights { let land: Double, polder: Double, mountain: Double, coast: Double }

  static func weights(x: Double, y: Double) -> Weights {
    let kx = x / 1000, ky = y / 1000
    let r = ((x / radiusX) * (x / radiusX) + (y / radiusY) * (y / radiusY)).squareRoot()
    let coastline = Noise.fbm(kx * 0.16, ky * 0.16, octaves: 4, seed: seed) * 0.13
    let land = smoothstep(1.0 + coastline, 0.9 + coastline, r)
    // The polders' edge wanders, as dykes were built out field by field.
    let edge = Noise.fbm(kx * 0.3, ky * 0.3, octaves: 3, seed: seed &+ 5) * 1.4
    let polder = smoothstep(-3.2, -5.6, kx + edge) * smoothstep(8.5, 5.5, abs(ky) - edge * 0.6)
    let dx = kx - 7, dy = ky - 6.6
    let mountain = exp(-(dx * dx + dy * dy) / (2 * 2.6 * 2.6))
    let coast = smoothstep(0.72 + coastline, 0.9 + coastline, r)
    return Weights(land: land, polder: polder, mountain: mountain, coast: coast)
  }

  /// The ground before any road is cut into it.
  public static func height(x: Double, y: Double) -> Double {
    let kx = x / 1000, ky = y / 1000
    let w = weights(x: x, y: y)
    let hills = Noise.fbm(kx * 0.32, ky * 0.32, octaves: 5, seed: seed &+ 1) * 0.5 + 0.5
    let detail = Noise.fbm(kx * 2.5, ky * 2.5, octaves: 3, seed: seed &+ 2)
    var h = 18 + hills * 190 + detail * 6
    h += w.mountain * (780 + Noise.ridged(kx * 0.55, ky * 0.55, seed: seed &+ 3) * 420)
    // Polders: reclaimed land just above the sea, dead flat apart from dykes and ditches.
    h += (polderLevel + detail * 0.3 - h) * w.polder
    h = Landforms.shape(h, kx: kx, ky: ky)
    // Towards the coast the land falls away: gently to beaches, or steeply where the hills run into the sea.
    return seaLevel - 30 + (h + 30) * w.land * Landforms.land(kx: kx, ky: ky)
  }
}
