import Foundation

/// Best average power for each duration: the mean-max power curve.
public enum PowerCurve {
  /// Durations in seconds the app tracks, from a 1 s sprint to an hour and a half.
  public nonisolated static let durations = [1, 5, 10, 15, 20, 30, 45, 60, 90, 120, 180, 240, 300, 420, 600, 720, 900, 1200, 1800, 2400, 3600, 5400]

  /// O(n) per duration with a sliding window.
  public nonisolated static func meanMax(_ power: [Double], durations: [Int] = durations) -> [Int: Double] {
    var result: [Int: Double] = [:]
    for duration in durations where duration <= power.count {
      var window = power[0..<duration].reduce(0, +)
      var best = window
      var i = duration
      while i < power.count {
        window += power[i] - power[i - duration]
        best = max(best, window)
        i += 1
      }
      result[duration] = best / Double(duration)
    }
    return result
  }

  /// The best value per duration across activities.
  public static func merge(_ curves: [[Int: Double]]) -> [Int: Double] {
    curves.reduce(into: [:]) { merged, curve in
      for (duration, watts) in curve { merged[duration] = max(merged[duration] ?? 0, watts) }
    }
  }

  /// The curve over activities that started on or after `since`.
  public static func curve(for activities: [Activity], since: Date) -> [Int: Double] {
    merge(activities.filter { $0.startDate >= since }.compactMap(\.meanMax))
  }

  public static func label(for seconds: Int) -> String {
    switch seconds {
    case ..<60: "\(seconds)s"
    case ..<3600: seconds % 60 == 0 ? "\(seconds / 60)m" : "\(seconds / 60)m\(seconds % 60)s"
    default: seconds % 3600 == 0 ? "\(seconds / 3600)h" : "\(seconds / 3600)h\((seconds % 3600) / 60)m"
    }
  }
}
