import Foundation
import Testing
@testable import ZephyrKit

struct RouteTunnelTests {
  private let json = """
  {"id": "t", "name": "T", "isLoop": false,
   "points": [[0, 0, 0, 10, 0, 0], [10, 10, 0, 10, 0, 0], [20, 20, 0, 10, 0, 0], [30, 30, 0, 10, 0, 0]],
   "tunnels": [{"startM": 8, "endM": 22, "style": "masonry", "name": "Ridgeway Tunnel"}]}
  """

  @Test func theEnginesTunnelsAreRead() throws {
    let route = try #require(Route(engineJSON: Data(json.utf8)))
    #expect(route.tunnels == [TunnelStretch(startM: 8, endM: 22, style: "masonry", name: "Ridgeway Tunnel")])
    #expect(route.tunnel(at: 15)?.name == "Ridgeway Tunnel")
    #expect(route.tunnel(at: 5) == nil)
    let back = try JSONSerialization.data(withJSONObject: route.engineJSON)
    #expect(Route(engineJSON: back)?.tunnels == route.tunnels)
  }
}
