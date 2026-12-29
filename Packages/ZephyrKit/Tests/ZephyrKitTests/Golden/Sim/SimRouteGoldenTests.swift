import Foundation
import Testing
@testable import ZephyrKit

/// Routes as the sim reads them, and what a route answers along its length: the Rust `Route`'s parity.
@Suite struct SimRouteGoldenTests {
  /// The routes the sim's other goldens ride: a flat crit, a cobbled classic, an alpine loop and a classic climb.
  static let routeIDs = ["harbour-crit", "polder-classic", "col-du-vent", "alpe-dhuez"]
  static func route(_ id: String) -> Route { RouteLibrary.route(id: id)! }

  static func probes(_ route: Route) -> [[String: AnyEncodable]] {
    stride(from: -35.0, to: route.lengthM * 1.3, by: route.lengthM / 37).map { d in
      let p = route.position(at: d)
      var o = goldenObject([
        "d": d, "wrap": route.wrap(d), "position": [p.x, p.y, p.elevationM, p.heading], "grade": route.smoothedGrade(at: d),
        "grade200": route.smoothedGrade(at: d, ahead: 200), "halfWidth": route.halfWidth(at: d), "laneShift": route.laneShift(at: d),
        "surface": SimJSON.surface(route.surface(at: d)),
      ])
      if let ahead = route.segmentAhead(of: d) { o["segmentAhead"] = AnyEncodable([AnyEncodable(ahead.segment.id), AnyEncodable(ahead.metres)]) }
      if let k = route.climbKilometre(at: d) { o["climbKilometre"] = AnyEncodable([k.startM, k.endM, Double(k.kmToGo), k.grade]) }
      if let c = route.climb(near: d) { o["climbNear"] = AnyEncodable(c.startM) }
      return o
    }
  }

  @Test func routes() throws {
    let cases = Self.routeIDs.map { id in
      let route = Self.route(id)
      return Golden.Case(id, input: SimJSON.route(route), output: goldenObject([
        "lengthM": route.lengthM, "gainM": route.gainM, "summitM": route.summitM, "climbs": route.climbs.map(SimJSON.climb),
        "steadySections": route.steadySections.map(SimJSON.climb), "probes": Self.probes(route),
      ]))
    }
    try SimGolden.check("routes", cases)
  }

  /// Road samples resampled into routes, open and looped.
  @Test func resampling() throws {
    var cases: [Golden.Case] = []
    for (k, isLoop) in [false, true, false, true].enumerated() {
      var random = Golden.Seeded(state: UInt64(70 + k))
      var x = 0.0, y = 0.0, z = 5.0, heading = 0.0
      var samples = [RoadSample(x: 0, y: 0, elevationM: 5)]
      for _ in 0..<(120 + k * 40) {
        heading += (random.unit() - 0.5) * 0.4
        let step = 3 + random.unit() * 14
        x += cos(heading) * step
        y += sin(heading) * step
        z += (random.unit() - 0.35) * step * 0.12
        samples.append(RoadSample(x: x, y: y, elevationM: z))
      }
      if isLoop { samples.append(samples[0]) }
      let route = Route(id: "r\(k)", name: "R\(k)", style: .hills, samples: samples, isLoop: isLoop)
      cases.append(Golden.Case("samples-\(k)", input: goldenObject([
        "isLoop": isLoop, "samples": samples.map { [$0.x, $0.y, $0.elevationM] },
      ]), output: goldenObject([
        "points": route.points.map(SimJSON.point), "climbs": route.climbs.map(SimJSON.climb),
        "steadySections": route.steadySections.map(SimJSON.climb),
      ])))
    }
    try SimGolden.check("route-resampling", cases)
  }
}
