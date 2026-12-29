import Foundation
import Testing
@testable import ZephyrKit

struct BlockMilestoneTests {
  init() { TestCatalog.load() }

  let calendar = Calendar.training
  var monday: Date { calendar.startOfWeek(for: Date(timeIntervalSince1970: 1_767_000_000)) }

  private func week(_ offset: Int, _ phase: TrainingPhase, sessions: [PlannedSession] = []) -> TrainingWeek {
    TrainingWeek(start: day(7 * offset), phase: phase, cycle: 1, weekInCycle: offset + 1, targetTSS: 400, sessions: sessions)
  }

  private func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: monday)! }

  private func test(on offset: Int) -> PlannedSession {
    PlannedSession(id: "test", date: day(offset), kind: .ride(templateID: "test-ftp20", variant: .indoor), plannedTSS: 70,
                   durationMinutes: 60, isKey: true)
  }

  @Test func theRecoveryWeekIsNamedWhenItComesFirst() throws {
    let plan = TrainingPlan(anchor: monday, weeks: [week(0, .base), week(1, .base), week(2, .recovery, sessions: [test(on: 17)])])
    let next = try #require(BlockMilestone.next(in: plan, today: day(2)))
    #expect(next.kind == .recoveryWeek)
    #expect(next.date == day(14))
  }

  @Test func aTestBeforeTheRecoveryWeekIsNamedInstead() throws {
    let plan = TrainingPlan(anchor: monday, weeks: [week(0, .base, sessions: [test(on: 4)]), week(1, .recovery)])
    let next = try #require(BlockMilestone.next(in: plan, today: day(1)))
    #expect(next.kind == .test)
    #expect(next.sessionID == "test")
    #expect(next.name == WorkoutLibrary.template(id: "test-ftp20")?.name)
  }

  @Test func inARecoveryWeekTheNextOneIsNamedAndDoneTestsDontCount() throws {
    var done = test(on: 1)
    done.status = .completed
    let plan = TrainingPlan(anchor: monday, weeks: [week(0, .recovery, sessions: [done]), week(1, .base), week(4, .recovery)])
    let next = try #require(BlockMilestone.next(in: plan, today: day(2)))
    #expect(next.kind == .recoveryWeek)
    #expect(next.date == day(28))
    #expect(BlockMilestone.next(in: TrainingPlan(anchor: monday, weeks: [week(0, .recovery)]), today: day(2)) == nil)
  }
}
