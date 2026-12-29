import Foundation
import Testing
@testable import ZephyrKit

/// A drawn route reshaped in the builder: points moved, inserted on the line and taken out, the legs either side
/// routed again, and its points kept with its island so the builder can reopen it.
struct DrawnRouteEditingTests {
  static let p = (0..<6).map { RoadRouter.Point(lat: 50, lon: 5 + Double($0) * 0.01) }

  static func leg(_ a: RoadRouter.Point, _ b: RoadRouter.Point) -> RoadRouter.Leg {
    RoadRouter.Leg(points: [a, b], lengthM: 700)
  }

  static func route(_ shape: DrawnRoute.Shape = .outAndBack) -> DrawnRoute {
    var route = DrawnRoute()
    route.shape = shape
    route.start(at: p[0])
    route.add(leg(p[0], p[1]))
    route.add(leg(p[1], p[2]))
    if shape == .loop { route.close(with: leg(p[2], p[0])) }
    return route
  }

  @Test func movingAPointTakesTheLegsEitherSideWithIt() {
    var route = Self.route()
    let moved = RoadRouter.Point(lat: 50.01, lon: 5.01)
    route.move(1, to: moved, arriving: Self.leg(Self.p[0], moved), leaving: Self.leg(moved, Self.p[2]))
    #expect(route.waypoints == [Self.p[0], moved, Self.p[2]] && route.legs.count == 2)
    #expect(route.line == [Self.p[0], moved, Self.p[2]])
    // Moving a loop's first point works its closing way out again.
    var loop = Self.route(.loop)
    loop.move(0, to: moved, arriving: nil, leaving: Self.leg(moved, Self.p[1]))
    #expect(loop.waypoints.first == moved && loop.needsClosing)
  }

  @Test func aPointInsertedOnALegSplitsIt() {
    var route = Self.route()
    route.insert(at: 1, arriving: Self.leg(Self.p[0], Self.p[4]), leaving: Self.leg(Self.p[4], Self.p[1]))
    #expect(route.waypoints == [Self.p[0], Self.p[4], Self.p[1], Self.p[2]] && route.legs.count == 3)
    #expect(route.line == [Self.p[0], Self.p[4], Self.p[1], Self.p[2]] && route.drawnM == 2100)
    // Inserted into a loop's closing way, it becomes the last point and the way back starts from it.
    var loop = Self.route(.loop)
    loop.insert(at: 3, arriving: Self.leg(Self.p[2], Self.p[5]), leaving: Self.leg(Self.p[5], Self.p[0]))
    #expect(loop.waypoints.last == Self.p[5] && loop.closing?.points == [Self.p[5], Self.p[0]] && !loop.needsClosing)
    #expect(loop.line == [Self.p[0], Self.p[1], Self.p[2], Self.p[5], Self.p[0]])
  }

  @Test func removingAPointJoinsItsNeighbours() {
    var route = Self.route()
    route.remove(1, joining: Self.leg(Self.p[0], Self.p[2]))
    #expect(route.waypoints == [Self.p[0], Self.p[2]] && route.legs.map(\.points) == [[Self.p[0], Self.p[2]]])
    route.remove(1, joining: nil)
    #expect(route.waypoints == [Self.p[0]] && route.legs.isEmpty && route.drawnM == 0)
    var loop = Self.route(.loop)
    loop.remove(0, joining: nil)
    #expect(loop.waypoints == [Self.p[1], Self.p[2]] && loop.legs.count == 1 && loop.needsClosing)
  }

  @Test func aDrawnRoutesPointsAreKeptWithItsIsland() async throws {
    let plan = DrawnRoute.Plan(points: [Self.p[0], Self.p[1]], shape: .loop, name: "Huy hills")
    #expect(Self.route(.loop).plan(name: " ") == DrawnRoute.Plan(points: Array(Self.p.prefix(3)), shape: .loop, name: nil))
    let built = try await ImportFixtures.builder().build(ImportFixtures.gpx("loop"), name: nil, plan: plan)
    #expect(built.climb.plan == plan && ClimbData.read(built.json)?.plan == plan)
    #expect(try await ImportFixtures.build("loop").climb.plan == nil)
  }
}
