import Foundation

/// Aeolia, Zephyr Ride's island, as a height field in metres, shaped from its design (`AeoliaLand`,
/// spec/composites/aeolia-world-design.md): polders in the west behind their dykes, the Downs and the Ridgeway, the
/// Vale with its river and lake, vineyards on a south slope, Pinewood, and the Vent Massif in the north-east.
/// x runs east and y north, in metres from the island's centre.
nonisolated public enum IslandTerrain {
  public static let seaLevel = 0.0
  /// The polders' fields sit a few metres above the sea behind the dykes: the low polder at 2.5 m, the high at 4 m.
  public static let polderLevel = 2.5
  /// Where Aeolia's design is drawn, and the grid its regions are blended on, metres: the land cover's resolution.
  public static let extent = AeoliaLand.extent
  public static let gridStep = AeoliaLand.step

  static var land: AeoliaLand { .shared }

  /// The country a point belongs to; routes and scenery read it.
  public static func style(x: Double, y: Double) -> RouteStyle {
    if land.biome(.alpine, x: x, y: y) > 0.4, height(x: x, y: y) > 300 { return .alpine }
    if land.biome(.polder, x: x, y: y) > 0.5 { return .flats }
    if land.inland(x: x, y: y) < 900 { return .coast }
    return .hills
  }

  /// How much a point is reclaimed polder (0 to 1): flat parcels of crops and ditches.
  public static func polder(x: Double, y: Double) -> Double { land.biome(.polder, x: x, y: y) }

  /// Metres inland from the shore; negative out at sea.
  public static func inland(x: Double, y: Double) -> Double { land.inland(x: x, y: y) }

  /// How much a point is of a biome (0 to 1).
  public static func cover(_ biome: Biome, x: Double, y: Double) -> Double { land.biome(biome, x: x, y: y) }

  /// How much a point is woodland (0 to 1).
  public static func forest(x: Double, y: Double, elevationM: Double) -> Double {
    land.forest(x: x, y: y, elevationM: elevationM)
  }

  /// Metres out from the nearest lake's edge (negative in the lake), up to `beyond`.
  public static func lakeDistance(x: Double, y: Double, beyond: Double = 400) -> Double {
    land.lakeDistance(x: x, y: y, beyond: beyond)
  }

  /// How much a point lies on a sea cliff's face or brink (0 to 1).
  public static func seaCliff(x: Double, y: Double) -> Double { land.seaCliff(x: x, y: y) }

  /// The surface of a river, canal or lake at a point, metres; nil on dry land or at sea.
  public static func waterLevel(x: Double, y: Double) -> Double? { land.waterLevel(x: x, y: y) }

  /// The ground before any road is cut into it.
  public static func height(x: Double, y: Double) -> Double { land.height(x: x, y: y) }

}

/// What a stretch of Aeolia grows and how it's farmed: sets the ground's paint and its scenery.
nonisolated public enum Biome: String, Decodable, Sendable, CaseIterable {
  case meadow, polder, dunes, marsh, fields, heath, vineyard, forest, alpine
}
