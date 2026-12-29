import Foundation
import Testing
@testable import ZephyrKit

/// The polder's main roads carry Dutch cycle facilities: red strips on the dykes' carriageway, a fietspad beside the
/// polder road, sized as real ones are.
struct PolderCycleLaneTests {
  private let world = WorldMap.aeolia

  private func road(_ name: String) throws -> Road { try #require(world.roads.first { $0.name == name }) }

  /// A point `side` metres right of a road (negative: left) at `metres` along it.
  private func beside(_ road: Road, _ metres: Double, _ side: Double) -> (x: Double, y: Double) {
    let s = road.samples, i = min(s.count - 2, max(1, Int(metres / Route.spacing)))
    let dx = s[i + 1].x - s[i - 1].x, dy = s[i + 1].y - s[i - 1].y, l = max(1e-6, hypot(dx, dy))
    return (s[i].x + dy / l * side, s[i].y - dx / l * side)
  }

  @Test func theDykesAndThePolderRoadCarryCycleLanes() throws {
    for name in ["Long Dyke", "South Dyke", "Canal Road"] {
      #expect(try road(name).roadClass == .dyke, "\(name)")
    }
    #expect(try road("Sluice Road").roadClass == .polder)
    // A dyke road is 5.8 m with red strips about 1.45 m wide (fietsstroken run 1.25–1.75 m).
    let strip = RoadClass.dyke.halfWidth - RoadClass.dykeStripM
    #expect(RoadClass.dyke.halfWidth * 2 == 5.8 && (1.25...1.75).contains(strip))
    // The fietspad: two-way, 2.5 m of red asphalt, a 2.5 m verge from a 6 m road.
    let path = RoadClass.polderPathM
    #expect(path.upperBound - path.lowerBound == 2.5 && path.lowerBound - RoadClass.polder.halfWidth == 2.5)
  }

  @Test func theGroupRidesTheCarriagewayNotTheFietspad() throws {
    for name in ["Long Dyke", "Sluice Road"] {
      let hw = try road(name).roadClass.halfWidth, shift = max(0, WorldMap.roadHalfWidth - hw) * 0.95
      #expect(GroupRide.laneRange.upperBound - shift < hw, "\(name)")
      #expect(GroupRide.laneRange.upperBound - shift < RoadClass.polderPathM.lowerBound, "\(name)")
    }
  }

  @Test func theFietspadPushesTheVergeDitchAndWillowsOut() throws {
    let sluice = try road("Sluice Road")
    let asphalt = stride(from: 200.0, to: sluice.lengthM - 200, by: 50).filter { sluice.hasPath(at: $0) && !sluice.isBridge(at: $0) }
    #expect(asphalt.count > 20)
    for metres in asphalt {
      // On the path's side the verge starts past the path, so roadside rules (ditches, hedges, scenery) stand clear.
      let right = beside(sluice, metres, 7), left = beside(sluice, metres, -7)
      guard let r = world.nearestRoad(x: right.x, y: right.y), r.road == sluice.id,
            let l = world.nearestRoad(x: left.x, y: left.y), l.road == sluice.id else { continue }
      #expect(r.roadsideM < 7.3 && l.roadsideM > 10)
      // The ground under the path stays level with the road: no ditch digs into it.
      for side in stride(from: RoadClass.polderPathM.lowerBound, through: RoadClass.polderPathM.upperBound, by: 0.5) {
        let p = beside(sluice, metres, side)
        guard let hit = world.nearestRoad(x: p.x, y: p.y), hit.road == sluice.id else { continue }
        #expect(abs(world.height(x: p.x, y: p.y) - (hit.elevationM - 0.12)) < 0.15, "\(metres) m, \(side) m out")
      }
    }
  }

  @Test func theDykesRunAboveAPolderDitchAtTheirFoot() throws {
    let points = try ["Long Dyke", "Canal Road"].flatMap { name -> [(x: Double, y: Double)] in
      let dyke = try road(name)
      let out = RoadBanks.ditchMiddleM - RoadSurface.asphalt.vergeM(halfWidth: WorldMap.roadHalfWidth)
        + RoadSurface.asphalt.vergeM(halfWidth: dyke.halfWidth)
      return stride(from: 100.0, to: dyke.lengthM - 100, by: 40).flatMap { [beside(dyke, $0, out), beside(dyke, $0, -out)] }
    }
    let ditched = points.filter { world.roadsideDitch(x: $0.x, y: $0.y) > 0.6 }
    #expect(ditched.count > points.count / 8, "\(ditched.count) of \(points.count)")
  }
}
