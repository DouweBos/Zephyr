import Foundation

/// Power match: in ERG the trainer holds its own reading at the target, so with a power meter supplying ride power the
/// target is moved by how far the trainer reads from the meter, smoothed, so the meter lands on the target
/// (spec/engine/power-match.md).
nonisolated public struct PowerMatch: Hashable, Sendable {
  /// The offset's time constant: each second moves it 1/20th of the way to that second's difference.
  public static let smoothingS = 20.0
  /// The largest correction, as a share of the target: beyond it one of the two needs calibrating, not matching.
  public static let maxCorrection = 0.15
  /// Seconds after a new target before the trainer has settled enough to learn from.
  public static let settleS = 5.0
  /// Below this the meter's reading is coasting or noise.
  public static let minWatts = 50.0
  /// Intervals this short or shorter pause matching: the offset can't settle within them, and a correction landing
  /// mid-effort only jolts the resistance.
  public static let shortIntervalS = 30

  /// Trainer minus meter, in watts; nil until the first steady second.
  public private(set) var offset: Double?
  private var lastSampleAt: TimeInterval?
  private var targetSince: TimeInterval?
  private var target: Int?

  public init() {}

  /// A new ERG target (nil off ERG): learning waits for the trainer to settle on it.
  public mutating func setTarget(_ watts: Int?, at time: TimeInterval) {
    guard watts != target else { return }
    target = watts
    targetSince = time
  }

  /// Both readings at `time`; learns at most once a second, only while a target has been held `settleS`.
  public mutating func observe(trainer: Double, meter: Double, at time: TimeInterval) {
    guard target != nil, let targetSince, time - targetSince >= Self.settleS, meter >= Self.minWatts, trainer > 0 else { return }
    if let lastSampleAt, time - lastSampleAt < 1 { return }
    lastSampleAt = time
    let difference = trainer - meter
    guard let offset else { return offset = difference }
    self.offset = offset + (difference - offset) / Self.smoothingS
  }

  /// The target to send the trainer so the meter reads `watts`.
  public func corrected(_ watts: Int) -> Int {
    guard let offset else { return watts }
    let cap = Double(watts) * Self.maxCorrection
    return max(0, watts + Int(min(cap, max(-cap, offset)).rounded()))
  }
}
