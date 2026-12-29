import Foundation
import Testing
@testable import ZephyrKit

/// What the island editor checks and works out live (spec/composites/island-editor.md): the shipped island is clean,
/// and each kind of breakage is named.
struct IslandValidationTests {
  private func codes(_ e: IslandEditor) -> Set<String> { Set(IslandValidation.check(e).map(\.code)) }

  @Test func theShippedIslandHasNoProblems() throws {
    let issues = IslandValidation.check(try IslandEditor.shipped())
    #expect(IslandValidation.errors(issues).isEmpty, "\(issues)")
  }

  @Test func thePreviewBuildsTheSameRoadsAsTheWorld() throws {
    let preview = try IslandEditor.shipped().preview()
    let world = WorldMap.aeolia
    #expect(preview.roads.count == world.roads.count - world.islands.count * 2)
    for road in preview.roads { #expect(road.samples == world.roads[road.id].samples, "\(road.name)") }
  }

  @Test func routeLengthsAndClimbingMatchTheRouteLibrary() throws {
    let preview = try IslandEditor.shipped().preview()
    #expect(preview.routes.count == RouteLibrary.plans.count && preview.routes.allSatisfy(\.resolves))
    for route in RouteLibrary.aeolia {
      let info = try #require(preview.routes.first { $0.id == route.id })
      // Routes are resampled evenly, so their length differs from the roads' by a sample or so a road.
      #expect(abs(info.lengthM - route.lengthM) < 150, "\(route.id)")
    }
    let col = try #require(preview.segments.first { $0.id == "col-du-vent-north" })
    #expect(col.gainM > 800 && col.averageGrade > 0.08)
  }

  @Test func aProfileFollowsTheRoadFromItsStart() throws {
    let preview = try IslandEditor.shipped().preview()
    let profile = try #require(preview.profile(road: "Col du Vent, south side", step: 100))
    #expect(profile.first?.distanceM == 0)
    #expect((profile.last?.elevationM ?? 0) > 900)
    #expect(zip(profile, profile.dropFirst()).allSatisfy { $1.distanceM - $0.distanceM <= 100 })
    #expect(preview.profile(route: "tour-of-aeolia")?.last.map { $0.distanceM > 90_000 } == true)
  }

  @Test func removingARoadBreaksTheRoutesThatRideIt() throws {
    var e = try IslandEditor.shipped()
    try e.apply(.removeRoad("Fort Street"))
    let issues = IslandValidation.check(e)
    let broken = Set(issues.filter { $0.code == "route-broken" }.map(\.subject))
    #expect(broken.contains("harbour-crit"))
    #expect(issues.contains { $0.code == "segment-road-missing" && $0.subject == "fort-street" })
  }

  @Test func aRoadToNowhereSplitsTheNetwork() throws {
    var e = try IslandEditor.shipped()
    try e.apply(.addJunction(id: "far-a", name: "Far A", x: -2.0, y: -5.0, elevation: nil))
    try e.apply(.addJunction(id: "far-b", name: "Far B", x: -1.6, y: -5.3, elevation: nil))
    try e.apply(.addRoad(name: "Island Lane", from: "far-a", to: "far-b", path: [], settings: .init()))
    #expect(codes(e).contains("network-split"))
  }

  @Test func aRoadOutToSeaIsCaught() throws {
    var e = try IslandEditor.shipped()
    try e.apply(.insertRoadPoint(road: "Mill Dyke", index: 0, x: -23.5, y: 4.0, radius: nil))
    #expect(codes(e).contains("road-at-sea"))
  }

  @Test func roadsMeetingAwayFromAJunctionAreCaught() throws {
    var e = try IslandEditor.shipped()
    // A lane from Hawthorn Green straight across the Ridgeway's line to the north-east.
    try e.apply(.addJunction(id: "far-field", name: "Far Field", x: -2.2, y: 2.0, elevation: nil))
    try e.apply(.addRoad(name: "Cross Lane", from: "far-field", to: "windmill-corner", path: [[-3.5, 2.0]], settings: .init()))
    #expect(codes(e).contains("roads-cross"))
  }

  @Test func aSteepRoadIsCaught() throws {
    var e = try IslandEditor.shipped()
    // Pinned high in the middle, Fort Street can't keep under its limit.
    try e.apply(.setRoadPoint(road: "Fort Street", index: 1, radius: nil, pin: 140))
    #expect(codes(e).contains("road-too-steep"))
  }

  @Test func aFlattenedClimbIsCaught() throws {
    var e = try IslandEditor.shipped()
    try e.apply(.setJunctionElevation("chapel-hill", elevation: 25))
    #expect(codes(e).contains("climb-flattened"))
  }

  @Test func aLandmarkOnTheRoadIsCaught() throws {
    var e = try IslandEditor.shipped()
    try e.apply(.addLandmark(kind: "chapel", name: "Road chapel", spot: .point(x: -3.4, y: 0.2), heading: nil))
    #expect(codes(e).contains("landmark-on-road"))
  }

  @Test func aBridgeFromNowhereOrOntoLandIsCaught() throws {
    var e = try IslandEditor.shipped()
    var s = IslandEdit.BridgeSettings()
    s.foot = [-16.2, -8.8]
    try e.apply(.setBridge(island: "koppenberg", s))
    let found = codes(e)
    #expect(found.contains("island-on-land") && found.contains("bridge-length"))
  }

  @Test func anEditReportsWhatItChanged() throws {
    let before = try IslandEditor.shipped()
    var after = before
    try after.apply(.moveRoadPoint(road: "Ridgeway", index: 0, x: -3.25, y: 1.35))
    let changes = IslandQueries.changes(from: before, to: after)
    let routes = changes["routes"]?.array?.compactMap { $0["id"]?.string } ?? []
    #expect(routes.contains("ridgeway") && !routes.contains("polder-ring"))
    #expect(changes["errors"]?.array?.isEmpty == true)
  }
}
