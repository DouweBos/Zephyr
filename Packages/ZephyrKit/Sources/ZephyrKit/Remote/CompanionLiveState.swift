import Foundation

/// What the iPhone's lock screen and Dynamic Island show of the Mac's ride: power, the interval and its time left, the
/// distance. Its clocks are dates, so they count on their own between updates and after the phone stops hearing the Mac.
nonisolated public struct CompanionLiveState: Codable, Hashable, Sendable {
  /// The ride's name, which changes when a workout starts from the Mac's controls.
  public var title: String
  public var phase: RideRemoteStatus.Phase
  /// Watts now; finished, the ride's normalized power.
  public var power: Int?
  public var distanceM: Double
  /// When the ride's clock read zero, so elapsed time counts by itself; nil unless riding, when `elapsedSec` holds.
  public var started: Date?
  public var elapsedSec: Int
  public var interval: Interval?

  public struct Interval: Codable, Hashable, Sendable {
    public var label: String
    public var targetWatts: Int?
    /// The target's power zone, 1–7.
    public var zone: Int?
    /// When it ends; nil unless riding, when `secondsLeft` holds.
    public var ends: Date?
    public var secondsLeft: Int
    public var next: String?
    public var isErg: Bool
    /// A max-sustainable rep's guide watts: it reads "By feel", not "All out".
    public var guideWatts: Int?

    public var targetText: String { RideRemoteStatus.targetText(watts: targetWatts, guide: guideWatts) }
  }

  public init(status: RideRemoteStatus, now: Date) {
    let riding = status.phase == .riding
    title = status.title
    phase = status.phase
    // Finished, the trainer's last watts mean nothing: the ride's normalized power stands in.
    power = status.phase == .finished ? status.summary?.normalizedPower.map { Int($0.rounded()) } : status.power
    distanceM = status.summary.map(\.distanceM).flatMap { $0 > 0 ? $0 : nil } ?? status.distance
    elapsedSec = status.summary.map(\.durationSec).flatMap { $0 > 0 ? $0 : nil } ?? status.elapsedSec
    started = riding ? now.addingTimeInterval(-Double(status.elapsedSec)) : nil
    interval = status.phase == .finished ? nil : status.interval.map {
      Interval(label: $0.label, targetWatts: $0.targetWatts, zone: $0.zone,
               ends: riding ? now.addingTimeInterval(Double($0.secondsLeft)) : nil, secondsLeft: $0.secondsLeft, next: $0.next,
               isErg: status.isErg && $0.note == nil, guideWatts: $0.guideWatts)
    }
  }

  /// Seconds a clock may drift before it's worth correcting: the Mac's whole seconds against the phone's.
  public static let clockSlack: TimeInterval = 2
  /// Power and distance move every second; the lock screen takes them at most this often.
  public static let numbersEvery: TimeInterval = 2

  /// Whether to update the live activity from `sent` (last shown `sentAt`) to this: at once for a new phase or interval
  /// or a clock that has drifted, otherwise only once the numbers are due.
  public func isWorthShowing(over sent: CompanionLiveState?, sentAt: Date, now: Date) -> Bool {
    guard let sent else { return true }
    if phase != sent.phase || title != sent.title || interval?.label != sent.interval?.label || interval?.isErg != sent.interval?.isErg
      || interval?.targetWatts != sent.interval?.targetWatts || interval?.guideWatts != sent.interval?.guideWatts
      || interval?.next != sent.interval?.next { return true }
    if Self.drifted(started, sent.started) || Self.drifted(interval?.ends, sent.interval?.ends) { return true }
    return now.timeIntervalSince(sentAt) >= Self.numbersEvery && (power != sent.power || distanceM != sent.distanceM)
  }

  /// Keeps the shown clocks unless they've drifted, so the lock screen's timers don't jitter by a second each update.
  public func keepingClocks(of sent: CompanionLiveState?) -> CompanionLiveState {
    guard let sent else { return self }
    var kept = self
    if !Self.drifted(started, sent.started) { kept.started = sent.started }
    if !Self.drifted(interval?.ends, sent.interval?.ends), interval?.label == sent.interval?.label { kept.interval?.ends = sent.interval?.ends }
    return kept
  }

  private static func drifted(_ a: Date?, _ b: Date?) -> Bool {
    switch (a, b) {
    case (nil, nil): false
    case let (a?, b?): abs(a.timeIntervalSince(b)) > clockSlack
    default: true
    }
  }
}
