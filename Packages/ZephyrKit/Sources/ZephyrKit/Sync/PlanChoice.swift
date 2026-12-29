import Foundation

/// A plan on this device and another already in the account, met at the device's first sync: the rider keeps one
/// rather than having them merged.
public struct PlanChoice: Equatable, Sendable {
  public var local: TrainingPlan
  public var remote: TrainingPlan

  public init(local: TrainingPlan, remote: TrainingPlan) {
    self.local = local
    self.remote = remote
  }

  /// A choice when both hold sessions and they differ; nil when either is empty or they're the same plan.
  public static func needed(local: TrainingPlan?, remote records: [SyncRecord]) -> PlanChoice? {
    guard let local, local.weeks.contains(where: { !$0.sessions.isEmpty }),
          let record = records.last(where: { $0.kind == .plan && !$0.deleted }),
          let remote = try? record.payload.decode(TrainingPlan.self),
          remote.weeks.contains(where: { !$0.sessions.isEmpty }), remote.weeks != local.weeks else { return nil }
    return PlanChoice(local: local, remote: remote)
  }

  /// "4 weeks from 28 Dec, 18 sessions" for each side of the question.
  public static func summary(_ plan: TrainingPlan) -> (weeks: Int, sessions: Int, from: Date?) {
    (plan.weeks.count, plan.weeks.flatMap(\.sessions).count, plan.weeks.map(\.start).min())
  }
}
