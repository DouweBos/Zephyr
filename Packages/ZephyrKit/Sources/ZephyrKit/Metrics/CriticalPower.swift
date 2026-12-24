import Foundation

/// The two-parameter critical power model fitted to the power curve, which gives an FTP estimate without a test.
public struct CriticalPowerEstimate: Hashable, Sendable {
  /// Critical power in watts: what you can sustain for a long time.
  public let criticalPower: Double
  /// W′ in joules: the work you can do above CP before you're empty.
  public let wPrime: Double
  /// Estimated FTP.
  public let eFTP: Double
  public let method: Method
  /// Durations that fed the fit.
  public let pointsUsed: Int

  public enum Method: String, Sendable {
    case criticalPower, twentyMinute, insufficientData
  }
}

public enum CriticalPower {
  /// Efforts between 3 and 20 minutes fit the model best; shorter ones are anaerobic, longer ones fatigue-limited.
  public static let fitRange = 180...1200
  /// Lactate steady state sits 5–11% below CP; 0.95 also agrees with the 0.93 × 20-minute factor on the same ride.
  public static let ftpFactor = 0.95

  /// Least squares on work = CP·t + W′ over the curve's points in `fitRange`.
  public static func estimate(curve: [Int: Double]) -> CriticalPowerEstimate {
    let points = curve.filter { fitRange.contains($0.key) && $0.value > 0 }.sorted { $0.key < $1.key }
    if points.count >= 3 {
      let n = Double(points.count)
      let t = points.map { Double($0.key) }
      let work = points.map { Double($0.key) * $0.value }
      let meanT = t.reduce(0, +) / n
      let meanW = work.reduce(0, +) / n
      let covariance = zip(t, work).reduce(0.0) { $0 + ($1.0 - meanT) * ($1.1 - meanW) }
      let variance = t.reduce(0.0) { $0 + ($1 - meanT) * ($1 - meanT) }
      if variance > 0 {
        let cp = covariance / variance
        let wPrime = meanW - cp * meanT
        // A fit on submaximal efforts can come out absurd; only trust a physiological one.
        if cp > 50, wPrime > 2_000, wPrime < 60_000 {
          return CriticalPowerEstimate(
            criticalPower: cp, wPrime: wPrime, eFTP: (cp * ftpFactor).rounded(), method: .criticalPower,
            pointsUsed: points.count)
        }
      }
    }
    if let twenty = curve[1200], twenty > 0 {
      return CriticalPowerEstimate(
        criticalPower: twenty * FitnessTest.twentyMinuteFactor / ftpFactor, wPrime: 0, eFTP: (twenty * FitnessTest.twentyMinuteFactor).rounded(), method: .twentyMinute, pointsUsed: 1)
    }
    return CriticalPowerEstimate(criticalPower: 0, wPrime: 0, eFTP: 0, method: .insufficientData, pointsUsed: 0)
  }

  /// FTP over time: the estimate from the trailing 90-day curve at the end of each week.
  public static func history(activities: [Activity], weeks: Int, endingAt end: Date, calendar: Calendar = .training) -> [(Date, Double)] {
    (0..<weeks).reversed().compactMap { offset in
      guard let date = calendar.date(byAdding: .day, value: -7 * offset, to: end),
            let since = calendar.date(byAdding: .day, value: -90, to: date) else { return nil }
      let curve = PowerCurve.merge(activities.filter { $0.startDate >= since && $0.startDate <= date }.compactMap(\.meanMax))
      let estimate = estimate(curve: curve)
      return estimate.eFTP > 0 ? (date, estimate.eFTP) : nil
    }
  }
}
