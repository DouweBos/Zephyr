import Foundation

/// A ride's power distribution as the ride engine counts it: seconds ridden in each `binWatts` band from 0.
public struct PowerHistogram: Codable, Hashable, Sendable {
  public var binWatts: Double
  public var seconds: [Int]

  public init(binWatts: Double, seconds: [Int]) {
    self.binWatts = binWatts
    self.seconds = seconds
  }

  /// Each band's lower edge in watts, beside its seconds.
  public var bands: [(watts: Double, seconds: Int)] {
    seconds.enumerated().map { (Double($0.offset) * binWatts, $0.element) }
  }

  /// The band holding most of the ride, for the chart's scale.
  public var peak: Int { seconds.max() ?? 0 }
}
