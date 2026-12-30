import Foundation

/// The two-parameter critical power model fitted to the power curve, which gives an FTP estimate without a test.
public struct CriticalPowerEstimate: Codable, Hashable, Sendable {
  /// Critical power in watts: what you can sustain for a long time.
  public let criticalPower: Double
  /// W′ in joules: the work you can do above CP before you're empty.
  public let wPrime: Double
  /// Estimated FTP.
  public let eFTP: Double
  public let method: Method
  /// Durations that fed the fit.
  public let pointsUsed: Int
  /// Days since the last ride with a near-best effort in the fit range; nil when it wasn't looked at.
  public var lastHardEffortDaysAgo: Int?
  public var confidence: Confidence = .good

  public enum Method: String, Codable, Sendable {
    case criticalPower, twentyMinute, insufficientData
  }

  /// "Last hard effort 6 weeks ago, so it may read low"; nil while it's fresh.
  public var confidenceNote: String? {
    guard confidence != .good, let days = lastHardEffortDaysAgo else { return nil }
    return "Last hard effort \(days / 7) weeks ago, so it may read \(confidence == .low ? "well " : "")low"
  }

  /// Before the backend has answered: no estimate.
  public static let none = CriticalPowerEstimate(criticalPower: 0, wPrime: 0, eFTP: 0, method: .insufficientData, pointsUsed: 0)

  /// How far to trust it: bests from training alone run low as they age.
  public enum Confidence: String, Codable, Sendable {
    case good, lowered, low
  }
}

public enum CriticalPower {
  /// Efforts between 3 and 20 minutes fit the model best; shorter ones are anaerobic, longer ones fatigue-limited.
  public static let fitRange = 180...1200
  /// Lactate steady state sits 5–11% below CP; 0.95 also agrees with the 0.93 × 20-minute factor on the same ride.
  public static let ftpFactor = 0.95
  /// A fit needs an effort this long: fits on shorter ones alone overestimate CP.
  public static let longestEffortNeeded = 720
}
