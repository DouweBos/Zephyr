import Foundation

/// Imported routes' islands: each moored in its own patch of sea south of Aeolia and the classic climbs, real
/// north kept up, laid west to east in the order given. No bridge reaches them; a rider starts on the route.
nonisolated extension ClimbIsland {
  /// Sea between moored islands, and between them and everything else.
  static let mooringGapM = 5000.0
  /// The lowest road on an imported island stands at least this far above the sea.
  static let mooringFloorM = 6.0

  /// The classic climbs behind Summit Isle's gates, each in its own patch of sea north of Aeolia, west to east, at
  /// real heights, as the ride engine moors them (`climb_island::moored_climbs`).
  static func mooredClimbs(_ climbs: [ClimbData]) -> [ClimbIsland] {
    let bottom = AeoliaLand.extent.maxY + mooringGapM
    var west = AeoliaLand.extent.minX, out: [ClimbIsland] = []
    for climb in climbs {
      let b = climb.bounds, road = climb.road
      let lowest = road.map(\.elevationM).min() ?? 0
      let ahead = road[min(road.count - 1, 100)]
      let heading = atan2(ahead.y - road[0].y, ahead.x - road[0].x) * 180 / .pi
      let foot = (west + road[0].x - b.minX, bottom + (road[0].y - b.minY))
      let placement = Placement(id: climb.id, bridgehead: "", bridge: .causeway, bridgeName: "",
                                foot: (foot.0 / 1000, foot.1 / 1000), heading: heading,
                                footElevationM: road[0].elevationM + max(0, mooringFloorM - lowest))
      out.append(ClimbIsland(placement, climb: climb))
      west += b.maxX - b.minX + mooringGapM
    }
    return out
  }

  static func moored(_ climbs: [ClimbData], clearOf islands: [ClimbIsland]) -> [ClimbIsland] {
    let top = min(islands.map(\.minY).min() ?? 0, AeoliaLand.extent.minY) - mooringGapM
    var west = AeoliaLand.extent.minX, out: [ClimbIsland] = []
    for climb in climbs {
      let b = climb.bounds, road = climb.road
      let lowest = road.map(\.elevationM).min() ?? 0
      let ahead = road[min(road.count - 1, 100)]
      let heading = atan2(ahead.y - road[0].y, ahead.x - road[0].x) * 180 / .pi
      let foot = (west + road[0].x - b.minX, top - (b.maxY - road[0].y))
      let placement = Placement(id: climb.id, bridgehead: "", bridge: .causeway, bridgeName: "",
                                foot: (foot.0 / 1000, foot.1 / 1000), heading: heading,
                                footElevationM: road[0].elevationM + max(0, mooringFloorM - lowest), fadesBehind: false)
      out.append(ClimbIsland(placement, climb: climb))
      west += b.maxX - b.minX + mooringGapM
    }
    return out
  }
}
