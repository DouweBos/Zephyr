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
    // The frozen design predates Heuvelland's concrete slabs (`heuvelland.rs#the_plateau_lanes_are_concrete_slabs`)
    // and gravel's grades (`gravel.rs#a_tracks_grade_and_class_lay_its_surface_and_width`).
    #expect(laid.union([.concrete]).union(RoadSurface.allCases.filter { $0.isGravel && $0 != .gravel }) == Set(RoadSurface.allCases))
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
    let classic = try #require(TestRoutes.route(id: "polder-classic"))
    let gravel = try #require(TestRoutes.route(id: "pinewood-gravel"))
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
    physics.roll(on: .cobbles)
    let cobbles = physics.steadySpeed(power: 200, grade: 0)
    physics.roll(on: .gravel)
    let gravel = physics.steadySpeed(power: 200, grade: 0)
    #expect(cobbles < asphalt * 0.95)
    #expect(gravel < cobbles)
    #expect(RoadSurface.allCases.allSatisfy { $0.crr >= RoadSurface.asphalt.crr })
  }

  @Test func vibrationLosesEnergyWithSpeedSquaredOnItsOwnTerm() {
    var cobbles = RidePhysics(riderKg: 75)
    cobbles.roll(on: .cobbles)
    var tyre = RidePhysics(riderKg: 75)
    tyre.crr = cobbles.crr
    let shaking = { (v: Double) in (cobbles.resistance(speed: v, grade: 0) - tyre.resistance(speed: v, grade: 0)) * v }
    // Its own term beside the tyre's: the power it takes quadruples when speed doubles.
    #expect(cobbles.vibration > 0 && cobbles.crr == RoadSurface.asphalt.crr)
    #expect(abs(shaking(10) / shaking(5) - 4) < 0.001)
    // At 27.5 km/h it sums to the surface's measured Crr, which the trainer gets.
    var lumped = RidePhysics(riderKg: 75)
    lumped.crr = RoadSurface.cobbles.crr
    let reference = RidePhysics.vibrationReferenceSpeed
    #expect(abs(cobbles.resistance(speed: reference, grade: 0) - lumped.resistance(speed: reference, grade: 0)) < 1e-9)
    // So slow on the cobbles costs less than a lumped Crr, fast costs more.
    #expect(cobbles.resistance(speed: 4, grade: 0) < lumped.resistance(speed: 4, grade: 0))
    #expect(cobbles.resistance(speed: 11, grade: 0) > lumped.resistance(speed: 11, grade: 0))
    // Smooth surfaces don't shake.
    #expect(RoadSurface.asphalt.vibrationCrr == 0 && RoadSurface.boardwalk.vibrationCrr == 0)
  }

  @Test func eachGravelGradeHasItsOwnChip() {
    let grades: [RoadSurface] = [.hardpack, .gravel, .chunky, .sand, .forest]
    #expect(grades.map(\.title) == ["Hardpack", "Fine gravel", "Chunky gravel", "Sand", "Forest dirt"])
    #expect(Set(grades.map(\.symbol)).count == grades.count)
    #expect(grades.allSatisfy(\.isGravel) && !RoadSurface.cobbles.isGravel)
    // Rougher grades roll harder; sand hardest of all.
    #expect(RoadSurface.hardpack.crr < RoadSurface.gravel.crr && RoadSurface.gravel.crr < RoadSurface.chunky.crr)
    #expect(RoadSurface.chunky.crr < RoadSurface.sand.crr)
  }
}

struct RouteFilterTests {
  @Test func gravelAndCobblesChipsShowOnlyRoutesWithThatSurface() throws {
    let gravel = TestRoutes.all.filter(RouteFilter.surface(.gravel).matches).map(\.id)
    let cobbles = TestRoutes.all.filter(RouteFilter.surface(.cobbles).matches).map(\.id)
    #expect(gravel.contains("pinewood-gravel") && cobbles.contains("polder-classic") && cobbles.contains("koppenberg"))
    #expect(!gravel.contains("polder-loop") && !cobbles.contains("col-du-vent"))
    // A village centre's paving alone doesn't make a route cobbled.
    for id in cobbles {
      let route = try #require(TestRoutes.route(id: id))
      #expect(route.surfaceShares.contains { $0.surface == .cobbles && $0.metres >= RouteFilter.surfaceMinimumM })
    }
    #expect(!cobbles.contains("ridgeway"))
    // Styles still filter by style, All shows everything.
    #expect(TestRoutes.all.filter(RouteFilter.style(.alpine).matches).allSatisfy { $0.style == .alpine })
    #expect(TestRoutes.all.filter(RouteFilter.all.matches).count == TestRoutes.all.count)
  }
}
