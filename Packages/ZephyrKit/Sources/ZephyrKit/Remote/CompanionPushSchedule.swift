import Foundation

/// When the Mac pushes the companion's Live Activity through the Worker while the phone's link is down: at once for a
/// new phase, interval or target, otherwise its numbers at most every `numbersEvery`, and once to end it.
nonisolated public struct CompanionPushSchedule: Hashable, Sendable {
  public enum Push: Hashable, Sendable {
    case update(CompanionLiveState, urgent: Bool)
    case end(CompanionLiveState)
  }

  /// APNs throttles a Live Activity's low-priority pushes; numbers every 15 s keep it current without hitting that.
  public static let numbersEvery: TimeInterval = 15
  public private(set) var sent: CompanionLiveState?
  public private(set) var sentAt = Date.distantPast
  public private(set) var ended = false

  public init() {}

  /// The phone has the link again and updates its activity itself.
  public mutating func reset() {
    self = CompanionPushSchedule()
  }

  public mutating func next(_ state: CompanionLiveState, now: Date) -> Push? {
    guard !ended else { return nil }
    if state.phase == .finished {
      ended = true
      return .end(state.keepingClocks(of: sent))
    }
    // With `sentAt` now, only a change of phase, interval, target or a drifted clock counts as worth showing.
    let changed = sent == nil || state.isWorthShowing(over: sent, sentAt: now, now: now)
    let numbers = now.timeIntervalSince(sentAt) >= Self.numbersEvery && state.isWorthShowing(over: sent, sentAt: .distantPast, now: now)
    guard changed || numbers else { return nil }
    let shown = state.keepingClocks(of: sent)
    sent = shown
    sentAt = now
    return .update(shown, urgent: changed)
  }
}
