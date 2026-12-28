import Foundation

/// The harbour towns' basins: the sea is dug in to within a narrow quay of each town's streets, so the houses front
/// the water across a quay instead of looking over a paved plain to a distant shore.
nonisolated extension WorldMap {
  /// Out to here from a harbour town's centre its basin is dug, fading over the outer 60 m, metres: far enough to
  /// take in the Promenade between Havenmouth and its quay.
  public static let basinRadiusM = 650.0
  /// The quay between a street's edge and the basin's wall: a pavement and a few metres of stone, metres.
  public static let quayWidthM = 9.0

  /// `h` dug to the basin's depth where a harbour's water reaches: seaward of its streets, past their quay.
  func harbourBasin(x: Double, y: Double, ground h: Double) -> Double {
    let land = AeoliaLand.shared, r = Self.basinRadiusM
    // Only the low shore: a hill seaward of a road keeps its own coast.
    let near = land.harbours.map { smoothstep(r, r - 60, hypot($0.x - x, $0.y - y)) }.max() ?? 0
    guard near > 0, h < 7 else { return h }
    let inland = land.inland(x: x, y: y)
    guard inland < 320 else { return h }
    let dug: Double
    // A bridge out of the harbour stands in the water, so its road gives no quay.
    if let road = nearestRoad(x: x, y: y), decks[road.road] == nil, !road.bridge {
      // Seaward when the road lies inland of the point, not alongside it: streets running down to the water keep
      // land on both sides, like a mole.
      let right = (x: sin(road.heading), y: -cos(road.heading))
      let foot = (x: x - right.x * road.side * road.distanceM, y: y - right.y * road.side * road.distanceM)
      let seaward = (land.inland(x: foot.x, y: foot.y) - inland) / max(1, road.distanceM)
      dug = smoothstep(Self.quayWidthM, Self.quayWidthM + 2.5, road.distanceM - road.halfWidth) * smoothstep(0.35, 0.65, seaward)
    } else {
      dug = smoothstep(220, 180, inland)
    }
    return h + (min(h, AeoliaLand.basinDepth) - h) * near * dug * smoothstep(7, 5, h)
  }
}
