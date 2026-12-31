import Foundation
import Testing
@testable import ZephyrKit

/// The ride summary's report as `POST /api/ride-report` answers it, and the ride the app sends for it.
struct RideReportAPITests {
  @Test func theReportDecodesAsTheBackendAnswersAndTheRideGoesWithoutItsStreams() async throws {
    let stub = StubTransport()
    stub.responses["POST /api/ride-report"] = (200, """
      {"week":{"start":"2026-12-28T00:00:00Z","plannedMinutes":300,"doneMinutes":190,"plannedTSS":300,"doneTSS":230,
      "rideMinutes":62,"rideTSS":88},"streak":{"weeks":3,"thisWeekCounts":true,"share":0.77},
      "form":{"before":{"fitness":50,"fatigue":44,"form":7,"state":"fresh"},
      "after":{"fitness":52.1,"fatigue":56.6,"form":-4.5,"state":"neutral"}},
      "bests":{"windowDays":90,"durations":[{"seconds":5,"ride":812,"best":790},{"seconds":60,"ride":402,"best":431},
      {"seconds":1200}]}}
      """)
    let api = ZephyrAPI(baseURL: URL(string: "https://zephyr.test/")!, transport: stub, token: { "tok" })
    var ride = Activity(id: "zephyr-1", source: .zephyr, name: "Polder Loop in Aeolia", sport: .virtualRide, startDate: .now,
                        durationSec: 3_720, streams: ActivityStreams(time: [0, 1], power: [200, 210]), tss: 88)
    ride.visibility = .private
    let report = try await api.rideReport(ride)
    #expect(report.week?.rideTSS == 88 && report.streak.weeks == 3)
    #expect(report.form.before.state == .fresh && report.form.after.state == .neutral)
    #expect(report.bests.durations[0].isNew && !report.bests.durations[1].isNew && report.bests.durations[2].ride == nil)
    let body = try #require(stub.requests.first?.httpBody)
    let sent = try JSONSerialization.jsonObject(with: body) as? [String: [String: Any]]
    #expect(sent?["activity"]?["streams"] == nil)
    #expect(sent?["activity"]?["visibility"] as? String == "private")
  }
}
