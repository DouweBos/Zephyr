import Foundation

/// What each workout destination last received for each planned ride, so a replan sends only the rides it changed.
public struct DeliveryLedger: Codable, Equatable, Sendable {
  private var sent: [String: [String: PlannedWorkout]] = [:]

  public init() {}

  /// The rides a destination hasn't received in this form: new ones, and ones moved or reworked since.
  public func changed(_ upcoming: [PlannedWorkout], for provider: ProviderID) -> [PlannedWorkout] {
    let known = sent[provider.rawValue] ?? [:]
    return upcoming.filter { known[$0.id] != $0 }
  }

  /// Records what went through; rides no longer coming up are forgotten, so the ledger stays a week long.
  public mutating func record(_ delivered: [PlannedWorkout], results: [WorkoutDeliveryResult], upcoming: [PlannedWorkout],
                              for provider: ProviderID) {
    let ok = Set(results.filter { $0.status == .sent }.map(\.id))
    let wanted = Set(upcoming.map(\.id))
    var known = (sent[provider.rawValue] ?? [:]).filter { wanted.contains($0.key) }
    for workout in delivered where ok.contains(workout.id) { known[workout.id] = workout }
    sent[provider.rawValue] = known
  }

  public mutating func forget(_ provider: ProviderID) { sent[provider.rawValue] = nil }
}
