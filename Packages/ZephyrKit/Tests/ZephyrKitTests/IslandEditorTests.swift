import Foundation
import Testing
@testable import ZephyrKit

/// The island editor's edits (spec/composites/island-editor.md): each changes just its part of `aeolia.json`, the
/// world reads the result, and undo puts it back.
struct IslandEditorTests {
  private func editor() throws -> IslandEditor { try IslandEditor.shipped() }
  private func shippedText() throws -> String { try String(contentsOf: #require(AeoliaDesign.bundledURL), encoding: .utf8) }

  /// The lines of the file that differ, before and after.
  private func changedLines(_ a: String, _ b: String) -> Int {
    let x = a.split(separator: "\n", omittingEmptySubsequences: false), y = b.split(separator: "\n", omittingEmptySubsequences: false)
    let prefix = zip(x, y).prefix { $0 == $1 }.count
    let suffix = zip(x.reversed(), y.reversed()).prefix { $0 == $1 }.count
    return max(x.count, y.count) - min(prefix + suffix, min(x.count, y.count))
  }

  @Test func anUneditedDesignSavesExactlyAsItWasWritten() throws {
    let e = try editor()
    #expect(e.text == (try shippedText()))
    #expect(!e.isEdited)
  }

  @Test func movingARoadPointChangesOnlyThatLineAndTheRoadFollows() throws {
    var e = try editor()
    try e.apply(.moveRoadPoint(road: "Ridgeway", index: 0, x: -3.25, y: 1.35))
    #expect(changedLines(try shippedText(), e.text) == 1)
    #expect(e.text.contains("\"path\": [[-3.25, 1.35], [-2.7, 2.6]"))
    let road = try #require(try e.preview().road(named: "Ridgeway"))
    #expect(road.samples.contains { hypot($0.x + 3250, $0.y - 1350) < 120 })
  }

  @Test func undoAndRedoStepThroughTheEdits() throws {
    var e = try editor()
    let original = e.text
    try e.apply(.moveJunction("hawthorn", x: -3.3, y: 0.25))
    try e.apply(.renameJunction("hawthorn", name: "Hawthorn End"))
    let edited = e.text
    #expect(e.undo() == .renameJunction("hawthorn", name: "Hawthorn End"))
    #expect(e.undo() == .moveJunction("hawthorn", x: -3.3, y: 0.25))
    #expect(e.text == original)
    #expect(e.undo() == nil)
    e.redo()
    e.redo()
    #expect(e.text == edited)
    try e.apply(.setJunctionElevation("hawthorn", elevation: 52))
    #expect(!e.canRedo)
  }

  @Test func aFailedEditLeavesTheDesignAsItWas() throws {
    var e = try editor()
    #expect(throws: IslandEditor.EditError.self) { try e.apply(.moveRoadPoint(road: "Ridgeway", index: 9, x: 0, y: 0)) }
    #expect(throws: IslandEditor.EditError.self) { try e.apply(.moveJunction("nowhere", x: 0, y: 0)) }
    #expect(throws: IslandEditor.EditError.self) { try e.apply(.moveJunction("hawthorn", x: 40, y: 0)) }
    #expect(throws: IslandEditor.EditError.self) { try e.apply([.removeRoad("Ridgeway"), .removeRoad("Ridgeway")]) }
    #expect(!e.isEdited && !e.canUndo)
  }

  @Test func junctionsAreAddedMovedPinnedAndRemoved() throws {
    var e = try editor()
    try e.apply(.addJunction(id: "dune-end", name: "Dune End", x: -6, y: 7, elevation: nil))
    #expect(throws: IslandEditor.EditError.self) { try e.apply(.addJunction(id: "dune-end", name: "Again", x: -6, y: 7, elevation: nil)) }
    #expect(throws: IslandEditor.EditError.self) { try e.apply(.addJunction(id: "Dune End", name: "Bad id", x: -6, y: 7, elevation: nil)) }
    try e.apply(.setJunctionElevation("dune-end", elevation: 12))
    #expect(e.document["junctions"]?.array?.last?["elevation"]?.number == 12)
    try e.apply(.setJunctionElevation("dune-end", elevation: nil))
    #expect(e.document["junctions"]?.array?.last?["elevation"] == nil)
    try e.apply(.removeJunction("dune-end"))
    #expect(throws: IslandEditor.EditError.self) { try e.apply(.removeJunction("hawthorn")) }
  }

  @Test func roadsAreAddedReshapedAndRemoved() throws {
    var e = try editor()
    var lane = IslandEdit.RoadSettings()
    lane.roadClass = "lane"
    lane.radius = 80
    try e.apply(.addJunction(id: "hawthorn-farm", name: "Hawthorn Farm", x: -2.55, y: 0.75, elevation: nil))
    try e.apply(.addRoad(name: "Farm Lane", from: "hawthorn", to: "hawthorn-farm", path: [[-3.0, 0.55]], settings: lane))
    #expect(e.text.contains("\"name\": \"Farm Lane\",\n      \"class\": \"lane\""))
    try e.apply(.insertRoadPoint(road: "Farm Lane", index: 1, x: -2.8, y: 0.6, radius: 60))
    try e.apply(.setRoadPoint(road: "Farm Lane", index: 1, radius: 70, pin: 48))
    let farmIndex = (e.document["roads"]?.array?.count ?? 0) - 1
    #expect(e.document.at([.key("roads"), .index(farmIndex), .key("path")])?.array?.map { $0.numbers ?? [] } == [[-3.0, 0.55], [-2.8, 0.6, 70, 48]])
    try e.apply(.removeRoadPoint(road: "Farm Lane", index: 0))
    let farm = try #require(try e.preview().road(named: "Farm Lane"))
    #expect(farm.roadClass == .lane && farm.lengthM > 500)
    #expect(throws: IslandEditor.EditError.self) { try e.apply(.insertRoadPoint(road: "River Road", index: 0, x: 0, y: 0, radius: nil)) }
    try e.apply(.removeRoad("Farm Lane"))
    try e.apply(.removeJunction("hawthorn-farm"))
    #expect(e.text == (try shippedText()))
  }

  @Test func renamingARoadTakesItsLandmarksAndStreets() throws {
    var e = try editor()
    var s = IslandEdit.RoadSettings()
    s.name = "Promenade Parade"
    try e.apply(.setRoad("The Promenade", s))
    #expect(e.document["streets"]?.array?.first?["road"]?.string == "Promenade Parade")
    var bad = IslandEdit.RoadSettings()
    bad.maxGrade = 0.16
    #expect(throws: IslandEditor.EditError.self) { try e.apply(.setRoad("Chapel Wall", bad)) }
    var unknown = IslandEdit.RoadSettings()
    unknown.roadClass = "motorway"
    #expect(throws: IslandEditor.EditError.self) { try e.apply(.setRoad("Chapel Wall", unknown)) }
  }

  @Test func landCoverIsPaintedAndReshaped() throws {
    var e = try editor()
    var heath = IslandEdit.RegionSettings()
    heath.biome = "heath"
    try e.apply(.paintRegion(polygon: [[-2, -1], [-1, -1], [-1.5, 0]], settings: heath))
    let painted = try #require(e.document["regions"]?.array?.last)
    #expect(painted["biome"]?.string == "heath" && painted["name"]?.string == "Painted heath")
    // Unset ground comes from the region under it: the Downs.
    #expect(painted["base"]?.number == 48 && painted["relief"]?.number == 55 && painted["weight"]?.number == 4)
    let index = (e.document["regions"]?.array?.count ?? 0) - 1
    try e.apply(.insertRegionPoint(.index(index), index: 3, x: -2.2, y: -0.4))
    try e.apply(.moveRegionPoint(.name("Painted heath"), index: 0, x: -2.1, y: -1.1))
    try e.apply(.removeRegionPoint(.index(index), index: 3))
    #expect(throws: IslandEditor.EditError.self) { try e.apply(.removeRegionPoint(.index(index), index: 0)) }
    var forest = IslandEdit.RegionSettings()
    forest.forest = 0.4
    try e.apply(.setRegion(.name("The Downs"), forest))
    #expect(e.document["regions"]?.array?.first { $0["name"]?.string == "The Downs" }?["forest"]?.number == 0.4)
    try e.apply(.removeRegion(.name("Painted heath")))
    var bad = IslandEdit.RegionSettings()
    bad.biome = "tundra"
    #expect(throws: IslandEditor.EditError.self) { try e.apply(.setRegion(.index(0), bad)) }
  }

  @Test func aPaintedRegionChangesTheGround() throws {
    var e = try editor()
    var heath = IslandEdit.RegionSettings()
    heath.biome = "heath"
    try e.apply(.paintRegion(polygon: [[-3, -2], [-1, -2], [-1, 0], [-3, 0]], settings: heath))
    #expect(try e.preview().cover(x: -2000, y: -1000).biome == .heath)
    #expect(try e.baselinePreview().cover(x: -2000, y: -1000).biome == .fields)
  }

  @Test func townsAndCentresArePlacedAtJunctions() throws {
    var e = try editor()
    try e.apply(.setTown(junction: "east-cross", kind: "village"))
    #expect(e.document["towns"]?.array?.first { $0.array?.first?.string == "east-cross" }?.array?.last?.string == "village")
    try e.apply(.setCentre(junction: "east-cross", paving: "cobbles", metres: 120))
    #expect(e.document["centres"]?.array?.last?.array?.first?.string == "east-cross")
    try e.apply(.setCentre(junction: "east-cross", paving: "cobbles", metres: 0))
    try e.apply(.removeTown(junction: "east-cross"))
    #expect(e.document["towns"]?.array?.contains { $0.array?.first?.string == "east-cross" } == false)
    #expect(throws: IslandEditor.EditError.self) { try e.apply(.setTown(junction: "east-cross", kind: "city")) }
  }

  @Test func landmarksArePlacedMovedAndRemoved() throws {
    var e = try editor()
    try e.apply(.addLandmark(kind: "windmill", name: "Hawthorn mill", spot: .point(x: -2.75, y: 0.95), heading: 0))
    let index = (e.document["landmarks"]?.array?.count ?? 0) - 1
    try e.apply(.moveLandmark(.name("Hawthorn mill"), spot: .road("Ridgeway", fraction: 0.1, side: 30), heading: nil))
    let moved = try #require(e.document["landmarks"]?.array?[index])
    #expect(moved["road"]?.string == "Ridgeway" && moved["point"] == nil && moved["heading"]?.number == 0)
    let mark = try #require(try e.preview().landmarks.first { $0.name == "Hawthorn mill" })
    #expect(hypot(mark.x + 3000, mark.y - 1500) < 900)
    #expect(throws: IslandEditor.EditError.self) { try e.apply(.moveLandmark(.name("Havenmouth boat"), spot: .moored(x: 0.3, y: -8.9),
        heading: nil)) }
    #expect(throws: IslandEditor.EditError.self) { try e.apply(.addLandmark(kind: "castle", name: "No", spot: .point(x: 0, y: 0), heading: nil)) }
    try e.apply(.removeLandmark(.index(index)))
    #expect(e.text == (try shippedText()))
  }

  @Test func aBridgeIsReAnchored() throws {
    var e = try editor()
    var s = IslandEdit.BridgeSettings()
    s.bridgehead = "lighthouse"
    s.foot = [12.5, -9.0]
    s.footElevation = .some(nil)
    try e.apply(.setBridge(island: "alpe-dhuez", s))
    let bridge = try #require(e.document["bridges"]?.array?.first { $0["island"]?.string == "alpe-dhuez" })
    #expect(bridge["bridgehead"]?.string == "lighthouse" && bridge["foot"]?.numbers == [12.5, -9] && bridge["footElevation"] == nil)
    let line = try #require(try e.preview().bridges.first { $0.island == "alpe-dhuez" })
    #expect(line.from == SIMD2(6000, -6600))
    #expect(throws: IslandEditor.EditError.self) { try e.apply(.setBridge(island: "mont-blanc", s)) }
  }

  @Test func theCoastIsMovedReshapedAndRetyped() throws {
    var e = try editor()
    let points = (e.document["coast"]?.array ?? []).compactMap { $0.array }
    let count = points.count
    // The outer dyke's point nearest y = 0: pushing it out to sea grows the land there.
    let west = points.indices.filter { (points[$0][0].number ?? 0) < -20 }.min { abs(points[$0][1].number ?? 0) < abs(points[$1][1].number ?? 0) }
    let k = try #require(west)
    let (x, y) = (try #require(points[k][0].number), try #require(points[k][1].number))
    #expect(try e.preview().ground(x: (x - 0.6) * 1000, y: y * 1000) < 0)
    try e.apply(.moveCoastPoint(index: k, x: x - 1.2, y: y))
    #expect(try e.preview().ground(x: (x - 0.6) * 1000, y: y * 1000) > 0)
    try e.apply(.insertCoastPoint(index: k + 1, x: x - 1.2, y: y + 1.5, kind: "cliff", height: 30))
    #expect(e.document["coast"]?.array?.count == count + 1)
    #expect(e.document["coast"]?.array?[k + 1].array?.count == 4)
    try e.apply(.setCoastPoint(index: k + 1, kind: "beach", height: nil))
    #expect(e.document["coast"]?.array?[k + 1].array?.count == 3 && e.document["coast"]?.array?[k + 1].array?[2].string == "beach")
    try e.apply(.removeCoastPoint(index: k + 1))
    try e.apply(.moveCoastPoint(index: k, x: x, y: y))
    #expect(e.document["coast"] == (try editor()).document["coast"])
    #expect(throws: IslandEditor.EditError.self) { try e.apply(.insertCoastPoint(index: 1, x: x, y: y, kind: "cliff", height: nil)) }
    #expect(throws: IslandEditor.EditError.self) { try e.apply(.setCoastPoint(index: 0, kind: "reef", height: nil)) }
    #expect(throws: IslandEditor.EditError.self) { try e.apply(.moveCoastPoint(index: count, x: x, y: y)) }
    let coast = try IslandQueries.run("coast", args: .object([]), editor: e)
    #expect(coast.array?.count == count && coast.array?[k]["kind"]?.string == points[k][2].string)
  }

  @Test func aRidgeRaisesTheGround() throws {
    var e = try editor()
    let before = try e.preview().ground(x: -2500, y: -1500)
    try e.apply(.addRidge(name: "Test Knoll", line: [[-2.5, -1.5, 160]], slope: 150))
    #expect(try e.preview().ground(x: -2500, y: -1500) > before + 50)
    #expect(throws: IslandEditor.EditError.self) { try e.apply(.addRidge(name: "Flat", line: [[-2, -1]], slope: 100)) }
    #expect(throws: IslandEditor.EditError.self) { try e.apply(.addRidge(name: "Flat", line: [[-2, -1, 50]], slope: 0)) }
    try e.apply(.removeRidge(.name("Test Knoll")))
    #expect(e.text == (try shippedText()))
  }

  @Test func flatsAndLakesShapeTheGround() throws {
    var e = try editor()
    let (x, y) = (-3.0, -1.0)
    let before = (try e.preview().ground(x: x * 1000, y: y * 1000)).rounded()
    try e.apply(.addFlat(name: "Test Flat", x: x, y: y, inner: 0.3, outer: 0.8, level: before + 25))
    #expect(abs(try e.preview().ground(x: x * 1000, y: y * 1000) - (before + 25)) < 3)
    try e.apply(.removeFlat(.name("Test Flat")))
    try e.apply(.addLake(name: "Test Mere", level: before - 4, polygon: [[x - 0.3, y - 0.3], [x + 0.3, y - 0.3], [x + 0.3, y + 0.3], [x - 0.3, y + 0.3]]))
    let p = try e.preview()
    #expect(p.land.waterLevel(x: x * 1000, y: y * 1000) == before - 4 && p.ground(x: x * 1000, y: y * 1000) < before - 4)
    #expect(throws: IslandEditor.EditError.self) { try e.apply(.addFlat(name: "Bad", x: x, y: y, inner: 0.8, outer: 0.3, level: 3)) }
    #expect(throws: IslandEditor.EditError.self) { try e.apply(.addLake(name: "Bad", level: 3, polygon: [[0, 0], [1, 1]])) }
    try e.apply(.removeLake(.name("Test Mere")))
    #expect(e.text == (try shippedText()))
  }

  @Test func theShippedBridgesAreTheOnesTheWorldBuilds() {
    #expect(ClimbIsland.all.map(\.bridgehead) == ["east-bay", "east-cross", "north-bay", "hook-sluice"])
    #expect(ClimbIsland.all.map(\.bridgeName) == ["Vent Viaduct", "Oisans Bridge", "North Bay Bridge", "Hook Causeway"])
  }

  @Test func everyEditReadsBackFromItsCommandAndArguments() throws {
    var road = IslandEdit.RoadSettings()
    road.roadClass = "lane"
    road.patched = true
    var region = IslandEdit.RegionSettings()
    region.biome = "dunes"
    region.forest = 0
    var bridge = IslandEdit.BridgeSettings()
    bridge.foot = [1, 2]
    bridge.footElevation = .some(nil)
    let edits: [IslandEdit] = [
      .addJunction(id: "a", name: "A", x: 1, y: 2, elevation: 3), .moveJunction("a", x: 1, y: 2), .renameJunction("a", name: "B"),
      .setJunctionElevation("a", elevation: nil), .removeJunction("a"),
      .addRoad(name: "R", from: "a", to: "b", path: [[1, 2], [3, 4, 50]], settings: road), .removeRoad("R"), .setRoad("R", road),
      .moveRoadPoint(road: "R", index: 1, x: 2, y: 3), .insertRoadPoint(road: "R", index: 0, x: 1, y: 1, radius: 40),
      .removeRoadPoint(road: "R", index: 2), .setRoadPoint(road: "R", index: 0, radius: 30, pin: 100),
      .paintRegion(polygon: [[0, 0], [1, 0], [0, 1]], settings: region), .setRegion(.name("X"), region), .removeRegion(.index(2)),
      .moveRegionPoint(.index(1), index: 0, x: 1, y: 1), .insertRegionPoint(.name("X"), index: 1, x: 2, y: 2),
      .removeRegionPoint(.index(0), index: 1), .setTown(junction: "a", kind: "village"), .removeTown(junction: "a"),
      .setCentre(junction: "a", paving: "bricks", metres: 100),
      .addLandmark(kind: "chapel", name: "C", spot: .road("R", fraction: 0.5, side: -12), heading: nil),
      .moveLandmark(.index(3), spot: .point(x: 1, y: 2), heading: 1.5), .removeLandmark(.name("C")),
      .setBridge(island: "koppenberg", bridge),
      .moveCoastPoint(index: 3, x: -12, y: 1), .insertCoastPoint(index: 4, x: -12, y: 2, kind: "cliff", height: 40),
      .removeCoastPoint(index: 4), .setCoastPoint(index: 2, kind: "dune", height: nil),
      .addRidge(name: "K", line: [[1, 2, 80]], slope: 120), .removeRidge(.name("K")),
      .addIslet(name: "I", coast: [.init(x: 1, y: 2, kind: "cliff", height: 30), .init(x: 2, y: 2, kind: "beach"), .init(x: 1.5, y: 3, kind: "dune")]),
      .removeIslet(.name("I")),
      .addFlat(name: "F", x: 1, y: 2, inner: 0.2, outer: 0.6, level: 3), .removeFlat(.name("F")),
      .addLake(name: "L", level: 30, polygon: [[0, 0], [1, 0], [0, 1]]), .removeLake(.index(1)),
    ]
    #expect(Set(edits.map(\.command)) == Set(IslandCommand.edits.map(\.name)))
    for edit in edits { #expect(try IslandEdit(command: edit.command, args: edit.args) == edit, "\(edit.command)") }
    #expect(throws: IslandEditor.EditError.self) { try IslandEdit(command: "move-junction",
        args: try DesignJSON(parsing: #"{"junction": "a", "x": 1}"#)) }
    #expect(throws: IslandEditor.EditError.self) {
      try IslandEdit(command: "move-junction", args: try DesignJSON(parsing: #"{"junction": "a", "x": 1, "y": 2, "z": 3}"#))
    }
  }
}
