import Foundation

/// The fatigue time constant fitted from the rider's own year, as the fitness-fatigue model is fitted: for each
/// candidate, how well fitness and fatigue together explain the power of their hard rides. Fitted constants are
/// unstable on short histories, so it waits for a year and only moves off the default when the fit is clearly better.
public enum FatigueFit {
  public static let historyDays = 365
  static let minimumEfforts = 20
  static let candidates = Array(stride(from: 4.0, through: 12.0, by: 1.0))
  /// How much more of the variance a constant must explain than the default before it's used.
  static let margin = 0.01
  /// A ride within 15% of its 90-day best at 5 or 20 minutes counts as a performance.
  static let hardShare = 0.85
  static let durations = [300, 1200]
  /// Fitness starts from zero on the first ride; its first three months still carry that start, so they aren't fitted.
  static let settleDays = 90

  /// nil without a year of history, enough hard rides, or a constant clearly better than the default.
  public static func fit(activities: [Activity], now: Date, calendar: Calendar = .training) -> Double? {
    let rides = activities.filter { $0.startDate <= now }.sorted { $0.startDate < $1.startDate }
    guard let first = rides.first, calendar.days(from: first.startDate, to: now) >= historyDays else { return nil }
    let start = calendar.startOfDay(for: first.startDate)
    let settled = calendar.date(byAdding: .day, value: settleDays, to: start) ?? start
    let efforts = performances(rides, calendar: calendar).filter { $0.0 >= settled }
    guard efforts.count >= minimumEfforts else { return nil }
    let scores = candidates.map { days -> (Double, Double) in
      let series = FitnessModel.series(activities: rides, from: start, through: now, fatigueDays: days, calendar: calendar)
      // Yesterday's fitness and fatigue, as form uses them: today's ride doesn't make today's legs.
      var before: [Date: (Double, Double)] = [:]
      for (previous, point) in zip(series, series.dropFirst()) { before[point.date] = (previous.fitness, previous.fatigue) }
      let rows = efforts.compactMap { day, watts in before[day].map { ($0.0, $0.1, watts) } }
      return (days, explained(rows))
    }
    guard let best = scores.max(by: { $0.1 < $1.1 }),
          let standard = scores.first(where: { $0.0 == FitnessModel.fatigueDays }),
          best.1 - standard.1 >= margin else { return nil }
    return best.0
  }

  /// Each hard ride's best power at 5 or 20 minutes (whichever is closer to its 90-day best), by day.
  static func performances(_ rides: [Activity], calendar: Calendar) -> [(Date, Double)] {
    rides.indices.compactMap { index in
      let ride = rides[index]
      guard let curve = ride.meanMax else { return nil }
      let since = ride.startDate.addingTimeInterval(-90 * 86_400)
      let prior = PowerCurve.merge(rides[..<index].filter { $0.startDate >= since }.compactMap(\.meanMax))
      let shares = durations.compactMap { d -> (Double, Double)? in
        guard let watts = curve[d], let best = prior[d], best > 0, watts > 0 else { return nil }
        return (watts / best, curve[1200] ?? watts)
      }
      guard let pick = shares.max(by: { $0.0 < $1.0 }), pick.0 >= hardShare else { return nil }
      return (calendar.startOfDay(for: ride.startDate), pick.1)
    }
  }

  /// R² of power regressed on fitness and fatigue.
  static func explained(_ rows: [(Double, Double, Double)]) -> Double {
    guard rows.count > 3 else { return 0 }
    let n = Double(rows.count)
    let m1 = rows.reduce(0) { $0 + $1.0 } / n, m2 = rows.reduce(0) { $0 + $1.1 } / n, my = rows.reduce(0) { $0 + $1.2 } / n
    var s11 = 0.0, s22 = 0.0, s12 = 0.0, s1y = 0.0, s2y = 0.0, syy = 0.0
    for (a, b, y) in rows {
      let (da, db, dy) = (a - m1, b - m2, y - my)
      s11 += da * da; s22 += db * db; s12 += da * db; s1y += da * dy; s2y += db * dy; syy += dy * dy
    }
    let det = s11 * s22 - s12 * s12
    guard det > 0, syy > 0 else { return 0 }
    let k1 = (s1y * s22 - s2y * s12) / det, k2 = (s2y * s11 - s1y * s12) / det
    return (k1 * s1y + k2 * s2y) / syy
  }
}
