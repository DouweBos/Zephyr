import Foundation
import Testing
@testable import ZephyrKit

struct RoadSurfaceTests {
  private let world = WorldMap.aeolia

  @Test func everyRoadIsSurfacedEndToEnd() {
    for road in world.roads {
      let first = road.surfaces.first, last = road.surfaces.last
      #expect(first?.startM == 0, "\(road.name)")
      #expect(abs((last?.endM ?? 0) - road.lengthM) < 0.01, "\(road.name)")
      for (a, b) in zip(road.surfaces, road.surfaces.dropFirst()) {
        #expect(abs(a.endM - b.startM) < 0.01, "\(road.name) has a gap")
        #expect(a.surface != b.surface || a.name != b.name, "\(road.name) repeats a stretch")
      }
    }
    #expect(WorldMap().roads.map(\.surfaces) == world.roads.map(\.surfaces))
  }

  @Test func theIslandHasEverySurface() {
    let laid = Set(world.roads.flatMap { $0.surfaces.map(\.surface) })
    #expect(laid == Set(RoadSurface.allCases))
    let canal = world.roads.first { $0.name == "Cobbler's Wall" }
    let wall = canal?.surfaces.first { $0.name == "Cobbler's Wall" }
    #expect(wall?.surface == .cobbles)
    // The wall is a climb: it gains height off the polder.
    if let canal, let wall {
      let rise = canal.samples[Int(wall.endM / Route.spacing)].elevationM - canal.samples[Int(wall.startM / Route.spacing)].elevationM
      #expect(rise / wall.lengthM > 0.04)
    }
  }

  @Test func routesFollowTheirRoadsSurfaces() throws {
    let classic = try #require(RouteLibrary.route(id: "polder-classic"))
    let gravel = try #require(RouteLibrary.route(id: "pinewood-gravel"))
    #expect(classic.surfaceShares.first?.surface == .cobbles)
    #expect(Set(classic.surfaceShares.map(\.surface)).isSuperset(of: [.cobbles, .bricks, .boardwalk]))
    #expect(gravel.surfaceShares.first?.surface == .gravel)
    #expect((gravel.surfaceShares.first?.metres ?? 0) > 5000)
    // Each point of the route sits on the surface of the road under it, but for a few metres at a change.
    var mismatches = 0
    for point in classic.points.striding(by: 7) {
      guard let road = world.roads.min(by: { distance($0, point) < distance($1, point) }),
            let index = road.samples.indices.min(by: { hypot(road.samples[$0].x - point.x, road.samples[$0].y - point.y)
              < hypot(road.samples[$1].x - point.x, road.samples[$1].y - point.y) })
      else { continue }
      if road.surface(at: Double(index) * Route.spacing) != classic.surface(at: point.distanceM) { mismatches += 1 }
    }
    #expect(mismatches <= 3)
  }

  private func distance(_ road: Road, _ p: RoutePoint) -> Double {
    road.samples.map { hypot($0.x - p.x, $0.y - p.y) }.min() ?? .infinity
  }

  @Test func roughSurfacesSlowTheRider() {
    var physics = RidePhysics(riderKg: 75)
    let asphalt = physics.steadySpeed(power: 200, grade: 0)
    physics.crr = RoadSurface.cobbles.crr
    let cobbles = physics.steadySpeed(power: 200, grade: 0)
    physics.crr = RoadSurface.gravel.crr
    let gravel = physics.steadySpeed(power: 200, grade: 0)
    #expect(cobbles < asphalt * 0.95)
    #expect(gravel < cobbles)
    #expect(RoadSurface.allCases.allSatisfy { $0.crr >= RoadSurface.asphalt.crr })
  }
}
