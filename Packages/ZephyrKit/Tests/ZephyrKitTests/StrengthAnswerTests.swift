import Foundation
import Testing
@testable import ZephyrKit

struct StrengthAnswerTests {
  static let answer = """
    {"equipment":"home","last":{"squat":{"performedAt":"2027-01-07T17:00:00.000Z","templateID":"str-foundation-a",
    "isTimed":false,"sets":[{"reps":8,"weightKg":16}]}},"next":{"str-foundation-a":{"squat":{"reps":6,"weightKg":18,
    "reason":"addWeight"},"plank":{"reps":45,"reason":"start"}}},"recent":[{"activityId":"strength-1",
    "templateID":"str-foundation-a","name":"Whole Body A","performedAt":"2027-01-07T17:00:00.000Z","durationMinutes":45,
    "completedSets":12,"volumeKg":640,"tss":38.5}],"last28Days":1}
    """

  @Test func decodesTheBackendsStrengthView() async throws {
    let transport = StubTransport()
    transport.responses["GET /api/strength"] = (200, Self.answer)
    let api = ZephyrAPI(baseURL: URL(string: "https://zephyr.test/")!, transport: transport, token: { "tok" })
    let answer = try await api.strength()
    #expect(answer.equipment == .home)
    #expect(answer.last["squat"]?.sets == [.init(reps: 8, weightKg: 16)])
    #expect(answer.target(session: "str-foundation-a", exercise: "squat") == .init(reps: 6, weightKg: 18, reason: .addWeight))
    #expect(answer.target(session: "str-foundation-a", exercise: "plank")?.weightKg == nil)
    #expect(answer.recent.first?.completedSets == 12)
  }
}
