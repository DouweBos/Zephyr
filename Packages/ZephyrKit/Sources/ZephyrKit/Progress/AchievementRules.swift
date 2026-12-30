import Foundation

/// The achievement thresholds a ride needs live (the backend's engine awards them); none rewards riding more days in a
/// row or harder than planned.
public enum AchievementRules {
  /// Kept days in a row that earn a consistency badge; rest days count.
  public static let streakLengths = [7, 14, 30, 60, 100]
  /// Share of a block's sessions done for it to count as completed.
  public static let blockShare = 0.8
  /// Interval compliance for the first VO2max session badge.
  public static let vo2Compliance = 0.95
  /// Recovery rides at no more than this share of their planned load, and how many earn the badge.
  public static let easyLoadShare = 1.2
  public static let easyRides = 5
  public static let everestM = 8848.0
  /// Zephyr Ride events of any kind for the Regular badge.
  public static let regularEvents = 10
}
