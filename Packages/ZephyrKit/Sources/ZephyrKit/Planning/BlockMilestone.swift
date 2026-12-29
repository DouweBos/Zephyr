import Foundation

/// The next landmark in the block for the rider to aim at: the coming recovery week or the next fitness test.
public struct BlockMilestone: Hashable, Sendable {
  public enum Kind: Hashable, Sendable { case recoveryWeek, test }

  public let kind: Kind
  /// The recovery week's Monday or the test's day.
  public let date: Date
  /// "Recovery week" or the test's name.
  public let name: String
  public let sessionID: String?

  public init(kind: Kind, date: Date, name: String, sessionID: String?) {
    self.kind = kind
    self.date = date
    self.name = name
    self.sessionID = sessionID
  }

  /// Whichever comes first; the recovery week the rider is in doesn't count, so the next one is named.
  public static func next(in plan: TrainingPlan, today: Date, calendar: Calendar = .training) -> BlockMilestone? {
    let day = calendar.startOfDay(for: today)
    let thisWeek = calendar.startOfWeek(for: today)
    let recovery = plan.weeks.first { $0.phase == .recovery && $0.start > thisWeek }
      .map { BlockMilestone(kind: .recoveryWeek, date: $0.start, name: "Recovery week", sessionID: nil) }
    let test = plan.weeks.flatMap(\.sessions)
      .filter { $0.status == .planned && $0.date >= day && $0.kind.isRide }
      .sorted { $0.date < $1.date }
      .lazy.compactMap { session -> BlockMilestone? in
        guard let template = WorkoutLibrary.template(id: session.kind.templateID), template.test != nil else { return nil }
        return BlockMilestone(kind: .test, date: session.date, name: template.name, sessionID: session.id)
      }
      .first
    switch (recovery, test) {
    case let (recovery?, test?): return test.date <= recovery.date ? test : recovery
    case let (recovery, test): return test ?? recovery
    }
  }
}
