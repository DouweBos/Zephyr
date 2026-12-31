import Foundation
import Testing
@testable import ZephyrKit

/// The community challenges come from the server; offline ZephyrKit works out the same week from the clock.
struct WorldChallengesTests {
  static let golden = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .appending(path: "engine/test/golden/world/challenges.json")

  private struct Moment: Decodable {
    let at: Int
    let challenges: [WorldChallenges.Challenge]
  }

  @Test func theOfflineChallengesAreTheServersSeededOnes() throws {
    let moments = try JSONDecoder.zephyr.decode([Moment].self, from: Data(contentsOf: Self.golden))
    #expect(moments.count == 4)
    for moment in moments {
      #expect(WorldChallenges.seeded(at: moment.at).challenges == moment.challenges)
    }
  }

  @Test func theRidersChallengesDecodeWithProgressAndJoin() async throws {
    let body = """
      {"at":1798722000,"challenges":[{"id":"year-end-2026","kind":"distance","title":"Year's End 500",
      "detail":"Ride 500 km between 24 and 31 December.","starts":"2026-12-24T00:00:00Z","ends":"2027-01-01T00:00:00Z",
      "target":500,"unit":"km","participants":1210,"rider":{"value":312.4,"joined":true}}]}
      """
    let stub = StubTransport()
    stub.responses["GET /api/challenges"] = (200, body)
    stub.responses["POST /api/challenges/year-end-2026/join"] = (200, body)
    let api = ZephyrAPI(baseURL: URL(string: "https://zephyr.test/")!, transport: stub, token: { "t" })
    let answer = try await api.challenges()
    let yearEnd = try #require(answer.challenges.first)
    #expect(yearEnd.rider?.joined == true)
    #expect(abs((yearEnd.share ?? 0) - 0.6248) < 0.0001)
    #expect(yearEnd.daysLeft(at: Date(timeIntervalSince1970: 1_798_722_000)) == 1)
    #expect(try await api.joinChallenge(id: "year-end-2026").challenges.count == 1)
  }
}
