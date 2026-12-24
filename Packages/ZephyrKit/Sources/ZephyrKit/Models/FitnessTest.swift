import Foundation

/// What a test ride measures. Results come from the ride's per-second power.
public enum FitnessTest: String, Codable, Sendable, CaseIterable {
  case ramp, ftp20, ftp12, anaerobic, aerobicDurability, anaerobicDurability, warmup

  /// Whether the ride ends when the rider can no longer hold the target, rather than at a fixed time.
  public var endsOnFailure: Bool { self == .ramp }

  /// The FTP the test points to, or nil for tests that don't estimate it.
  public func ftp(from power: [Double]) -> Double? {
    let (duration, factor): (Int, Double)
    switch self {
    case .ramp: (duration, factor) = (60, 0.75)
    case .ftp20: (duration, factor) = (1200, 0.95)
    case .ftp12: (duration, factor) = (720, 0.92)
    default: return nil
    }
    guard let best = PowerCurve.meanMax(power, durations: [duration])[duration], best > 0 else { return nil }
    return (best * factor).rounded()
  }

  /// The numbers to show after the ride, as label and value pairs.
  public func results(from power: [Double]) -> [TestResult] {
    switch self {
    case .ramp, .ftp20, .ftp12:
      return ftp(from: power).map { [TestResult(label: "FTP", watts: $0)] } ?? []
    case .anaerobic:
      let bests = PowerCurve.meanMax(power, durations: [20, 60, 300])
      return [20, 60, 300].compactMap { seconds in
        bests[seconds].map { TestResult(label: PowerCurve.label(for: seconds), watts: $0.rounded()) }
      }
    case .aerobicDurability, .anaerobicDurability:
      let duration = self == .aerobicDurability ? 720 : 20
      let half = power.count / 2
      guard half > duration,
            let fresh = PowerCurve.meanMax(Array(power[..<half]), durations: [duration])[duration],
            let tired = PowerCurve.meanMax(Array(power[half...]), durations: [duration])[duration], fresh > 0 else { return [] }
      return [
        TestResult(label: "Fresh \(PowerCurve.label(for: duration))", watts: fresh.rounded()),
        TestResult(label: "Tired \(PowerCurve.label(for: duration))", watts: tired.rounded()),
        TestResult(label: "Durability", percent: (tired / fresh * 100).rounded()),
      ]
    case .warmup:
      return []
    }
  }
}

public struct TestResult: Hashable, Sendable {
  public let label: String
  public let watts: Double?
  public let percent: Double?

  public init(label: String, watts: Double? = nil, percent: Double? = nil) {
    self.label = label
    self.watts = watts
    self.percent = percent
  }
}
