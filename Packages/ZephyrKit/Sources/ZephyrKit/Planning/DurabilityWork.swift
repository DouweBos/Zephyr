import Foundation

/// Sizes the aerobic durability test's work before its tired effort to the rider: the power profile only drops after
/// about 10 kJ/kg, so a fixed block tires a light or low-FTP rider far less than a strong one.
public enum DurabilityWork {
  /// The prior work the test aims for, per kilogram.
  public static let target = 10.0...15.0
  /// Without a known FTP: a trained amateur's.
  static let assumedWattsPerKg = 3.0

  /// Work before the last all-out effort, in kJ/kg, ridden at the targets.
  public static func priorWork(_ template: WorkoutTemplate, ftp: Double, weightKg: Double) -> Double {
    let steps = template.steps(for: .indoor)
    guard weightKg > 0, let last = steps.lastIndex(where: \.allOut) else { return 0 }
    let joules = steps[..<last].reduce(0.0) { $0 + Double($1.durationSec) * ($1.powerLow + $1.powerHigh) / 2 * ftp }
    return joules / 1000 / weightKg
  }

  /// The length whose prior work sits closest to the middle of the target, among those that fit `max` minutes.
  static func template(for profile: AthleteProfile, max: Int) -> WorkoutTemplate? {
    let ftp = profile.ftpOverride ?? assumedWattsPerKg * profile.weightKg
    let middle = (target.lowerBound + target.upperBound) / 2
    let distance = { (template: WorkoutTemplate) in abs(priorWork(template, ftp: ftp, weightKg: profile.weightKg) - middle) }
    return WorkoutLibrary.templates(in: .test)
      .filter { $0.test == .aerobicDurability }
      .flatMap { WorkoutLibrary.lengths(of: $0.family) }
      .filter { $0.durationMinutes() <= max }
      .min { distance($0) < distance($1) }
  }
}
