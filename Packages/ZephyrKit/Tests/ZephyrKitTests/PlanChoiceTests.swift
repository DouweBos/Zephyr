import Foundation
import Testing
@testable import ZephyrKit

struct PlanChoiceTests {
  private let monday = Calendar.training.date(from: DateComponents(year: 2026, month: 12, day: 28)) ?? .now

  private func plan(sessions: Int, id: String = "plan") -> TrainingPlan {
    let list = (0..<sessions).map { day in
      PlannedSession(id: "s\(day)", date: monday.addingTimeInterval(Double(day) * 86_400), kind: .ride(templateID: "endurance-90", variant: .outdoor),
                     plannedTSS: 60, durationMinutes: 90, isKey: false)
    }
    return TrainingPlan(id: id, anchor: monday, weeks: [TrainingWeek(start: monday, phase: .base, cycle: 1, weekInCycle: 1,
                                                                     targetTSS: 300, sessions: list)])
  }

  private func record(_ plan: TrainingPlan, deleted: Bool = false) throws -> SyncRecord {
    SyncRecord(kind: .plan, id: plan.id, updatedAt: .now, deleted: deleted, payload: try JSONValue(encoding: plan))
  }

  @Test func aDifferentPlanInTheAccountIsAskedAbout() throws {
    let local = plan(sessions: 4), remote = plan(sessions: 2)
    let choice = try #require(PlanChoice.needed(local: local, remote: [try record(remote)]))
    #expect(choice.local == local && choice.remote.weeks == remote.weeks)
    #expect(PlanChoice.summary(local).sessions == 4 && PlanChoice.summary(local).weeks == 1)
  }

  @Test func nothingToAskWithoutTwoDifferentPlans() throws {
    let local = plan(sessions: 3)
    #expect(PlanChoice.needed(local: local, remote: []) == nil)
    #expect(PlanChoice.needed(local: nil, remote: [try record(local)]) == nil)
    #expect(PlanChoice.needed(local: local, remote: [try record(local)]) == nil, "the same plan")
    #expect(PlanChoice.needed(local: local, remote: [try record(plan(sessions: 0))]) == nil, "an empty account plan")
    #expect(PlanChoice.needed(local: plan(sessions: 0), remote: [try record(local)]) == nil, "nothing planned here")
    #expect(PlanChoice.needed(local: local, remote: [try record(plan(sessions: 1), deleted: true)]) == nil)
  }
}
