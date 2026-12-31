import Foundation
import Testing
@testable import ZephyrKit

/// The lobby the apps show comes from the server's `/api/world/lobby`, decoded as served.
struct WorldLobbyTests {
  static let body = """
    {"at":1800000000,"riding":148,"pacers":[{"id":900,"name":"Wren Calloway","country":"NL","wattsPerKg":1.5,
    "routeID":"polder-ring","look":0}],"riders":[
    {"id":1,"name":"Lena Ostrow","country":"DE","kg":61,"wattsPerKg":2.4,"build":1,"kit":3,"habit":"steady",
    "routeID":"polder-ring","onAt":1799999000,"offAt":1800003000,"startFraction":0,"leader":900},
    {"id":2,"name":"Kenji Morita","country":"JP","kg":70,"wattsPerKg":3.1,"build":2,"kit":7,"habit":"hammer",
    "routeID":"ridgeway","onAt":1799999500,"offAt":1800002000,"startFraction":0.4,"leader":null},
    {"id":3,"name":"Ines Duarte","country":"PT","kg":58,"wattsPerKg":2.9,"build":0,"kit":11,"habit":"sprinter",
    "routeID":"harbour-loop","onAt":1799999900,"offAt":1800004000,"startFraction":0.1,"leader":null}]}
    """

  @Test func theLobbyDecodesAsServedAndCountsEachPacersGroup() async throws {
    let stub = StubTransport()
    stub.responses["GET /api/world/lobby"] = (200, Self.body)
    let lobby = try await ZephyrAPI(baseURL: URL(string: "https://zephyr.test/")!, transport: stub, token: { nil }).lobby()
    #expect(lobby.riding == 148)
    #expect(lobby.groupSize(pacerID: 900, name: "Wren Calloway") == 1)
    #expect(lobby.groupSize(pacerID: 42, name: "Wren Calloway") == 1)
    #expect(lobby.latest(5).map(\.name) == ["Ines Duarte", "Kenji Morita"])
  }
}
