import Foundation
import Testing
@testable import ZephyrKit

/// Islets (spec/composites/aeolia-world-design.md, Coast): rings of coast of their own off the island, the land the
/// union of the coast and every islet, so one laid over the shore joins it as a causeway does.
struct IsletTests {
  /// Open sea well off the south coast, inside the map: about 2.7 km past the cliffs, 30 m deep.
  static let sea = (x: 4.0, y: -10.8)

  private func ring(_ x: Double, _ y: Double, radius r: Double, kind: String, height: Double? = nil) -> [IslandEdit.CoastRow] {
    (0..<8).map { k in
      let a = Double(k) / 8 * 2 * .pi
      return IslandEdit.CoastRow(x: x + r * cos(a), y: y + r * sin(a), kind: kind, height: height)
    }
  }

  @Test func anIsletRaisesLandOutAtSeaWithSeaRoundIt() throws {
    var e = try IslandEditor.shipped()
    let (x, y) = Self.sea
    #expect(try e.preview().ground(x: x * 1000, y: y * 1000) < IslandTerrain.seaLevel - 5)
    try e.apply(.addIslet(name: "Test Rock", coast: ring(x, y, radius: 0.5, kind: "cliff", height: 40)))
    let p = try e.preview()
    // A cliff-girt top above the sea, open water between it and the coast.
    #expect(p.ground(x: x * 1000, y: y * 1000) > 20)
    #expect(p.ground(x: x * 1000, y: (y + 0.8) * 1000) < IslandTerrain.seaLevel)
    #expect(p.land.inland(x: x * 1000, y: y * 1000) > 300)
    #expect(p.land.seaCliff(x: x * 1000, y: (y + 0.47) * 1000) > 0.5)
    let listed = try IslandQueries.run("list", args: .object([("what", .string("islets"))]), editor: e)
    #expect(listed.array?.first?["name"]?.string == "Test Rock")
    try e.apply(.removeIslet(.name("Test Rock")))
    #expect(e.text == (try String(contentsOf: #require(AeoliaDesign.bundledURL), encoding: .utf8)))
  }

  @Test func anIsletOverTheShoreJoinsTheIslandAsACauseway() throws {
    var e = try IslandEditor.shipped()
    let (x, y) = Self.sea
    // A straight strip from inland out to sea: dyke points keep it ruled and unroughened.
    let strip: [IslandEdit.CoastRow] = [
      .init(x: x - 0.08, y: y + 3.3, kind: "dyke"), .init(x: x + 0.08, y: y + 3.3, kind: "dyke"),
      .init(x: x + 0.08, y: y, kind: "dyke"), .init(x: x - 0.08, y: y, kind: "dyke"),
    ]
    try e.apply(.addIslet(name: "Test Causeway", coast: strip))
    let p = try e.preview()
    for t in stride(from: 0.2, through: 2.6, by: 0.3) {
      #expect(p.ground(x: x * 1000, y: (y + t) * 1000) > IslandTerrain.seaLevel, "\(t) km along")
    }
    // Still sea either side of it.
    #expect(p.ground(x: (x + 0.5) * 1000, y: (y + 0.4) * 1000) < IslandTerrain.seaLevel)
  }

  @Test func anIsletNeedsANameAndAShore() throws {
    var e = try IslandEditor.shipped()
    let (x, y) = Self.sea
    #expect(throws: IslandEditor.EditError.self) { try e.apply(.addIslet(name: "", coast: ring(x, y, radius: 0.3, kind: "beach"))) }
    #expect(throws: IslandEditor.EditError.self) { try e.apply(.addIslet(name: "Two", coast: Array(ring(x, y, radius: 0.3, kind: "beach").prefix(2)))) }
    #expect(throws: IslandEditor.EditError.self) { try e.apply(.addIslet(name: "Bare", coast: ring(x, y, radius: 0.3, kind: "cliff"))) }
    #expect(throws: IslandEditor.EditError.self) { try e.apply(.addIslet(name: "Far", coast: ring(99, y, radius: 0.3, kind: "beach"))) }
    try e.apply(.addIslet(name: "Once", coast: ring(x, y, radius: 0.3, kind: "beach")))
    #expect(throws: IslandEditor.EditError.self) { try e.apply(.addIslet(name: "Once", coast: ring(x, y, radius: 0.3, kind: "beach"))) }
  }
}
