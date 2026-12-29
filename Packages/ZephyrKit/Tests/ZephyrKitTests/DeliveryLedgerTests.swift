import Foundation
import Testing
@testable import ZephyrKit

struct DeliveryLedgerTests {
  init() { TestCatalog.load() }

  private func workout(_ id: String, day: Int, minutes: Int = 60) throws -> PlannedWorkout {
    let template = try #require(WorkoutLibrary.all.first { $0.durationMinutes(for: .indoor) >= 45 })
    let date = Date(timeIntervalSince1970: 1_798_416_000 + Double(day) * 86_400)
    let session = PlannedSession(id: id, date: date, kind: .ride(templateID: template.id, variant: .indoor), plannedTSS: 60,
                                 durationMinutes: minutes, isKey: false)
    return PlannedWorkout(session: session, template: template, ftp: 250)
  }

  @Test func aReplanSendsOnlyWhatItChanged() throws {
    var ledger = DeliveryLedger()
    let week = [try workout("a", day: 0), try workout("b", day: 2)]
    #expect(ledger.changed(week, for: .garmin) == week, "a destination that never had the week gets all of it")
    ledger.record(week, results: week.map { WorkoutDeliveryResult(id: $0.id, status: .sent) }, upcoming: week, for: .garmin)
    #expect(ledger.changed(week, for: .garmin).isEmpty)
    #expect(ledger.changed(week, for: .zwift) == week, "each destination keeps its own record")

    let moved = [week[0], try workout("b", day: 3), try workout("c", day: 4)]
    #expect(ledger.changed(moved, for: .garmin).map(\.id) == ["b", "c"])
  }

  @Test func failedSendsGoAgainAndDroppedRidesAreForgotten() throws {
    var ledger = DeliveryLedger()
    let week = [try workout("a", day: 0), try workout("b", day: 2)]
    ledger.record(week, results: [WorkoutDeliveryResult(id: "a", status: .sent), WorkoutDeliveryResult(id: "b", status: .failed)],
                  upcoming: week, for: .garmin)
    #expect(ledger.changed(week, for: .garmin).map(\.id) == ["b"])
    ledger.record([], results: [], upcoming: [week[1]], for: .garmin)
    #expect(ledger.changed(week, for: .garmin).map(\.id) == ["a", "b"], "a dropped ride is forgotten, so it goes again if it returns")
    let data = try JSONEncoder().encode(ledger)
    #expect(try JSONDecoder().decode(DeliveryLedger.self, from: data) == ledger)
  }
}
