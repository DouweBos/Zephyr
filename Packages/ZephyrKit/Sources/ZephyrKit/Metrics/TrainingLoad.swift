import Foundation

/// Training stress for one activity: power first, heart rate when there's no power, duration as a last resort.
public enum TrainingLoad {
  public enum Method: String, Sendable {
    case power, heartRate, strength, estimate
  }

  /// 30-second rolling average to the fourth power, averaged, fourth root (Coggan's normalized power).
  public nonisolated static func normalizedPower(_ power: [Double]) -> Double? {
    guard power.count >= 30 else { return power.isEmpty ? nil : power.reduce(0, +) / Double(power.count) }
    var window = power[0..<30].reduce(0, +)
    var sum = pow(window / 30, 4)
    for i in 30..<power.count {
      window += power[i] - power[i - 30]
      sum += pow(window / 30, 4)
    }
    return pow(sum / Double(power.count - 29), 0.25)
  }

  public nonisolated static func tss(durationSec: Int, normalizedPower: Double, ftp: Double) -> Double {
    guard ftp > 0 else { return 0 }
    let intensity = normalizedPower / ftp
    return Double(durationSec) * normalizedPower * intensity / (ftp * 3600) * 100
  }

  /// hrTSS: time-weighted (HR / threshold HR)² per hour, the heart-rate analogue of power TSS.
  public nonisolated static func heartRateTSS(heartRate: [Double], thresholdHR: Double) -> Double {
    guard thresholdHR > 0, !heartRate.isEmpty else { return 0 }
    let sum = heartRate.reduce(0.0) { $0 + pow(min($1 / thresholdHR, 1.15), 2) }
    return sum / 3600 * 100
  }

  public nonisolated static func heartRateTSS(durationSec: Int, averageHR: Double, thresholdHR: Double) -> Double {
    guard thresholdHR > 0 else { return 0 }
    // Averages hide spikes; a small uplift keeps steady and variable rides comparable.
    let intensity = min(averageHR / thresholdHR, 1.1) * 1.03
    return Double(durationSec) / 3600 * intensity * intensity * 100
  }

  /// Fills in an activity's TSS (and NP and mean-max from streams) for the rider's FTP.
  public static func score(_ activity: Activity, ftp: Double, profile: AthleteProfile) -> (Activity, Method) {
    var activity = activity
    if let power = activity.streams?.power, !power.isEmpty {
      if activity.normalizedPower == nil { activity.normalizedPower = normalizedPower(power) }
      if activity.avgPower == nil { activity.avgPower = power.reduce(0, +) / Double(power.count) }
      if activity.meanMax == nil { activity.meanMax = PowerCurve.meanMax(power) }
    }
    if let log = activity.strength {
      let template = StrengthLibrary.session(id: log.templateID)
      activity.tss = StrengthLoad.estimate(log: log, template: template, calibration: profile.rpeCalibration ?? .conventional)
      return (activity, .strength)
    }
    if let np = activity.normalizedPower ?? activity.avgPower, np > 0 {
      activity.tss = tss(durationSec: activity.movingSec ?? activity.durationSec, normalizedPower: np, ftp: ftp)
      return (activity, .power)
    }
    if let hr = activity.streams?.heartRate, !hr.isEmpty {
      activity.tss = heartRateTSS(heartRate: hr, thresholdHR: profile.thresholdHeartRate)
      return (activity, .heartRate)
    }
    if let avg = activity.avgHeartRate, avg > 0 {
      activity.tss = heartRateTSS(durationSec: activity.durationSec, averageHR: avg, thresholdHR: profile.thresholdHeartRate)
      return (activity, .heartRate)
    }
    // Nothing measured: an easy-endurance guess per hour.
    activity.tss = Double(activity.durationSec) / 3600 * (activity.sport.isRide ? 50 : 35)
    return (activity, .estimate)
  }
}
