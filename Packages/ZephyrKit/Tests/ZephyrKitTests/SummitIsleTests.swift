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
    #expect(route.side(at: 150) == 0 && route.side(at: 304) == 0 && route.side(at: 306) == 1 && route.side(at: 800) == 2)
    #expect(route.piece(side: 0).count == 31)
    #expect(route.piece(side: 1).first?.x == 310)
    #expect(route.piece(side: 1).last?.x == 700)
    #expect(route.piece(side: 2).first?.x == 710)
    // On a loop the stretch past the last gate is the first one's island: the map shows both as one.
    var loop = Route(id: "gated", name: "Gated", style: .alpine, isLoop: true, points: points, track: points.map { SIMD2(Float($0.x), 0) })
    loop.portalsM = [300, 700]
    #expect(loop.piece(side: 2).map(\.x) == loop.piece(side: 0).map(\.x))
    #expect(loop.piece(side: 0).count == 29 + 31)
  }

  @Test func aProfileDrawsAGateAsALevelJoin() {
    // The plaza at sea level, then the climb's foot 700 m up past the gate, climbing on.
    let points = (0..<100).map { (i: Int) -> RoutePoint in
      let height: Double = i > 30 ? 700 + Double(i - 31) : 0
      return RoutePoint(distanceM: Double(i) * 10, x: Double(i) * 10, y: 0, elevationM: height, grade: 0, heading: 0)
    }
    var route = Route(id: "gated", name: "Gated", style: .alpine, isLoop: false, points: points,
                      track: points.map { SIMD2(Float($0.x), 0) })
    route.portalsM = [300]
    route.profileLiftsM = [-700]
    #expect(route.profileElevation(at: 200) == 0)
    #expect(abs(route.profileElevation(at: 320) - 1) < 1e-9)
    let steps = stride(from: 0.0, to: 980, by: 2.5).map { abs(route.profileElevation(at: $0 + 2.5) - route.profileElevation(at: $0)) }
    #expect(steps.allSatisfy { $0 <= 0.2501 })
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
