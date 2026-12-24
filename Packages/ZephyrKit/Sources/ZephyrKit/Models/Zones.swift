import Foundation

/// A training zone as a fraction of FTP (power) or threshold heart rate.
public struct Zone: Hashable, Sendable, Identifiable {
  public let index: Int
  public let name: String
  public let lower: Double
  /// nil for the open top zone.
  public let upper: Double?

  public var id: Int { index }

  public func contains(_ fraction: Double) -> Bool {
    fraction >= lower && (upper.map { fraction < $0 } ?? true)
  }
}

/// Coggan's seven power zones, which the workout library's targets are written against.
public enum PowerZones {
  public static let all: [Zone] = [
    Zone(index: 1, name: "Recovery", lower: 0, upper: 0.56),
    Zone(index: 2, name: "Endurance", lower: 0.56, upper: 0.76),
    Zone(index: 3, name: "Tempo", lower: 0.76, upper: 0.91),
    Zone(index: 4, name: "Threshold", lower: 0.91, upper: 1.06),
    Zone(index: 5, name: "VO2max", lower: 1.06, upper: 1.21),
    Zone(index: 6, name: "Anaerobic", lower: 1.21, upper: 1.50),
    Zone(index: 7, name: "Neuromuscular", lower: 1.50, upper: nil),
  ]

  public static func zone(forFraction fraction: Double) -> Zone {
    all.last { fraction >= $0.lower } ?? all[0]
  }

  /// The zone's watt range for a given FTP, rounded to whole watts.
  public static func watts(for zone: Zone, ftp: Double) -> ClosedRange<Int> {
    let low = Int((zone.lower * ftp).rounded())
    let high = Int(((zone.upper ?? 2.0) * ftp).rounded())
    return low...max(low, high - 1)
  }
}

/// Five heart-rate zones as fractions of lactate threshold heart rate (Friel).
public enum HeartRateZones {
  public static let all: [Zone] = [
    Zone(index: 1, name: "Recovery", lower: 0, upper: 0.81),
    Zone(index: 2, name: "Aerobic", lower: 0.81, upper: 0.90),
    Zone(index: 3, name: "Tempo", lower: 0.90, upper: 0.94),
    Zone(index: 4, name: "Threshold", lower: 0.94, upper: 1.00),
    Zone(index: 5, name: "VO2max", lower: 1.00, upper: nil),
  ]
}
