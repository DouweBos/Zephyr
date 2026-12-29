import Foundation

/// What a test ride measures. Results come from the ride's per-second power.
public enum FitnessTest: String, Codable, Sendable, CaseIterable {
  case ramp, ftp20, criticalPower, anaerobic, aerobicDurability, anaerobicDurability, warmup

  /// Whether the ride ends when the rider can no longer hold the target, rather than at a fixed time.
  public var endsOnFailure: Bool { self == .ramp }

  /// How far a single test's FTP typically sits from the rider's true threshold, as a fraction.
  public var uncertainty: Double? {
    switch self {
    case .ramp: 0.08
    case .ftp20: 0.05
    case .criticalPower: 0.05
    default: nil
    }
  }

  /// Changes smaller than this are within test-to-test noise.
  public static let noise = 0.03

  /// Between the 95% convention and the 88–91% that matches lactate steady state; riders hold 95% for well under an hour.
  public static let twentyMinuteFactor = 0.93
  /// The same CP-to-FTP factor as the estimate from rides.
  public static var criticalPowerFactor: Double { CriticalPower.ftpFactor }

  /// The FTP the test points to, or nil for tests that don't estimate it.
  public func ftp(from power: [Double]) -> Double? {
    ftp(curve: PowerCurve.meanMax(power, durations: [60, 180, 720, 1200]))
  }

  /// The same from a ride's best powers, which every activity keeps after its streams are gone.
  public func ftp(curve: [Int: Double]) -> Double? {
    func best(_ seconds: Int) -> Double? { curve[seconds].flatMap { $0 > 0 ? $0 : nil } }
    switch self {
    case .ramp:
      return best(60).map { ($0 * 0.75).rounded() }
    case .ftp20:
      return best(1200).map { ($0 * Self.twentyMinuteFactor).rounded() }
    case .criticalPower:
      // Two-point critical power from the 3- and 12-minute efforts: the slope of work against time.
      guard let three = best(180), let twelve = best(720), twelve < three else { return nil }
      let cp = (twelve * 720 - three * 180) / 540
      return cp > 0 ? (cp * Self.criticalPowerFactor).rounded() : nil
    default:
      return nil
    }
  }

  /// Threshold heart rate from the 20-minute test: the mean over the effort's last 20 minutes, the rider's best 20
  /// minutes of power. Needs heart rate for most of it.
  public func thresholdHeartRate(power: [Double], heartRate: [Double]) -> Int? {
    let window = 1200
    guard self == .ftp20, power.count >= window, heartRate.count >= window else { return nil }
    var sum = power[0..<window].reduce(0, +)
    var best = (sum, 0)
    for i in window..<power.count {
      sum += power[i] - power[i - window]
      if sum > best.0 { best = (sum, i - window + 1) }
    }
    let end = min(best.1 + window, heartRate.count)
    let beats = heartRate[best.1..<end].filter { $0 > 0 }
    guard beats.count >= window * 8 / 10 else { return nil }
    return Int((beats.reduce(0, +) / Double(beats.count)).rounded())
  }

  /// Whether a test's FTP differs from the current one by more than test noise.
  public static func isRealChange(_ new: Double, from current: Double) -> Bool {
    current > 0 && abs(new - current) / current >= noise
  }

  /// The numbers to show after the ride.
  public func results(from power: [Double], weightKg: Double? = nil, heartRate: [Double] = []) -> [TestResult] {
    switch self {
    case .ramp, .ftp20, .criticalPower:
      let ftp = ftp(from: power).map { [TestResult(label: "FTP", watts: $0, uncertainty: uncertainty)] } ?? []
      let threshold = thresholdHeartRate(power: power, heartRate: heartRate)
        .map { [TestResult(label: "Threshold HR", value: "\($0) bpm")] } ?? []
      return ftp + threshold
    case .anaerobic:
      let bests = PowerCurve.meanMax(power, durations: [20, 60, 300])
      return [20, 60, 300].compactMap { seconds in
        bests[seconds].map { TestResult(label: PowerCurve.label(for: seconds), watts: $0.rounded()) }
      }
    case .aerobicDurability, .anaerobicDurability:
      return durability(power, weightKg: weightKg)
    case .warmup:
      return []
    }
  }

  private func durability(_ power: [Double], weightKg: Double?) -> [TestResult] {
    let duration = self == .aerobicDurability ? 720 : 20
    let half = power.count / 2
    guard half > duration,
          let fresh = best(Array(power[..<half]), duration),
          let (tired, start) = bestWithStart(Array(power[half...]), duration), fresh > 0 else { return [] }
    let ratio = tired / fresh
    var results = [
      TestResult(label: "Fresh \(PowerCurve.label(for: duration))", watts: fresh.rounded()),
      TestResult(label: "Tired \(PowerCurve.label(for: duration))", watts: tired.rounded()),
      TestResult(label: "Durability", percent: (ratio * 100).rounded(),
                 note: abs(1 - ratio) < Self.noise ? "Within test noise: no real drop" : nil),
    ]
    // The drop only means something next to how much work came before it.
    if let weightKg, weightKg > 0 {
      let joules = power[..<(half + start)].reduce(0, +)
      results.append(TestResult(label: "Work before", value: "\(Int((joules / 1000 / weightKg).rounded())) kJ/kg"))
    }
    return results
  }

  private func best(_ power: [Double], _ seconds: Int) -> Double? {
    PowerCurve.meanMax(power, durations: [seconds])[seconds].flatMap { $0 > 0 ? $0 : nil }
  }

  private func bestWithStart(_ power: [Double], _ seconds: Int) -> (Double, Int)? {
    guard power.count >= seconds else { return nil }
    var window = power[0..<seconds].reduce(0, +)
    var best = (window, 0)
    for i in seconds..<power.count {
      window += power[i] - power[i - seconds]
      if window > best.0 { best = (window, i - seconds + 1) }
    }
    return best.0 > 0 ? (best.0 / Double(seconds), best.1) : nil
  }
}

public struct TestResult: Hashable, Sendable {
  public let label: String
  public let watts: Double?
  public let percent: Double?
  /// A value that is neither watts nor a percentage, already formatted.
  public let value: String?
  /// Typical error of the number, as a fraction.
  public let uncertainty: Double?
  public let note: String?

  public init(
    label: String, watts: Double? = nil, percent: Double? = nil, value: String? = nil, uncertainty: Double? = nil,
    note: String? = nil
  ) {
    self.label = label
    self.watts = watts
    self.percent = percent
    self.value = value
    self.uncertainty = uncertainty
    self.note = note
  }

  /// "285 W ± 14", "91%", or the preformatted value.
  public var formatted: String {
    if let watts {
      return uncertainty.map { "\(Int(watts)) W ± \(Int((watts * $0).rounded()))" } ?? "\(Int(watts)) W"
    }
    if let percent { return "\(Int(percent))%" }
    return value ?? "–"
  }
}
