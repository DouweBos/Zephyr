import Foundation
import Testing
@testable import ZephyrKit

/// The ride's ghosts come from the server: the shape of `/api/world/segments`.
struct SegmentsAPITests {
  @Test func yourBestsComeWithTheirTraces() async throws {
    let stub = StubTransport()
    let trace = (0...100).map { String(Double($0) * 3.5) }.joined(separator: ",")
    stub.responses["GET /api/world/segments"] = (200, """
      {"segments":[{"segmentID":"beacon-hill","best":{"seconds":350,"riddenAt":"2027-01-01T08:00:00Z","erg":false,"trace":[\(trace)]},"board":[{"name":"Mara Kessel","seconds":340},{"name":"Sam","seconds":350,"you":true}]}]}
      """)
    let api = ZephyrAPI(baseURL: URL(string: "https://zephyr.test/")!, transport: stub, token: { "tok" })
    let answer = try await api.worldSegments()
    #expect(stub.requests[0].value(forHTTPHeaderField: "Authorization") == "Bearer tok")
    #expect(answer.segments.first?.best?.trace.count == 101 && answer.segments.first?.best?.seconds == 350)
    #expect(answer.segments.first?.board.map(\.name) == ["Mara Kessel", "Sam"] && answer.segments.first?.board.last?.you == true)
  }

  @Test func oneRoutesSegmentsAndAnOlderAnswerWithoutBoards() async throws {
    let stub = StubTransport()
    stub.responses["GET /api/world/segments"] = (200, #"{"segments":[{"segmentID":"alpe-dhuez","best":null}]}"#)
    let api = ZephyrAPI(baseURL: URL(string: "https://zephyr.test/")!, transport: stub, token: { "tok" })
    let answer = try await api.worldSegments(route: "alpe-dhuez")
    #expect(stub.requests[0].url?.query == "route=alpe-dhuez")
    #expect(answer.segments.first?.board == [])
  }
}
