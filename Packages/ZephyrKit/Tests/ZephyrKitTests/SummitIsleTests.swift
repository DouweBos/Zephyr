import Foundation
import Testing
@testable import ZephyrKit

/// The shipped design's climbs wait behind Summit Isle's gates (the rest of the tests read the frozen bridged design).
@Suite struct SummitIsleTests {
  @Test func theShippedDesignListsTheHubsClimbsInTheGatesOrder() throws {
    let url = try #require(AeoliaDesign.bundledURL)
    let design = try JSONDecoder().decode(AeoliaDesign.self, from: Data(contentsOf: url))
    #expect(design.hubClimbs == ["ventoux-bedoin", "alpe-dhuez", "stelvio-prato", "koppenberg"])
    #expect(design.bridges.isEmpty)
  }

  @Test func aMapOfWhereYouAreStopsAtTheGates() {
    let points = (0..<100).map { RoutePoint(distanceM: Double($0) * 10, x: Double($0) * 10, y: 0, elevationM: 0, grade: 0, heading: 0) }
    var route = Route(id: "gated", name: "Gated", style: .alpine, isLoop: false, points: points,
                      track: points.map { SIMD2(Float($0.x), 0) })
    route.portalsM = [300, 700]
    #expect(route.piece(containing: 150).count == 31)
    #expect(route.piece(containing: 500).first?.x == 310)
    #expect(route.piece(containing: 500).last?.x == 700)
    #expect(route.piece(containing: 800).first?.x == 710)
  }

  @Test func theGradeReadsOnlyThisSideOfAGate() {
    // Level up to the gate, then 700 m higher on the far island.
    let points = (0..<100).map { i in
      RoutePoint(distanceM: Double(i) * 10, x: Double(i) * 10, y: 0, elevationM: i > 30 ? 700 : 0, grade: 0, heading: 0)
    }
    var route = Route(id: "gated", name: "Gated", style: .alpine, isLoop: false, points: points,
                      track: points.map { SIMD2(Float($0.x), 0) })
    route.portalsM = [300]
    #expect(route.smoothedGrade(at: 280) == 0)
    #expect(route.smoothedGrade(at: 305) == 0)
  }
}
