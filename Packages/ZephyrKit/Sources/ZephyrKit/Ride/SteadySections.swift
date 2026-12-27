import Foundation

/// Steady stretches of a route's climbs, where a long threshold or sweet-spot interval can sit at one power.
nonisolated extension Route {
  /// Steady stretches run at least this long.
  public static let steadyMinM = 1000.0
  /// Their 200 m grade stays within this band, top to bottom.
  public static let steadyBand = 0.03

  /// Greedy windows, front to back, inside each climb whose grade, smoothed over 200 m, stays within the band.
  static func steadySections(in points: [RoutePoint], climbs: [Climb], isLoop: Bool) -> [Climb] {
    let grades = smooth(points.map(\.grade), radius: 10, wrapping: isLoop)
    var out: [Climb] = []
    for climb in climbs {
      let first = Int(climb.startM / spacing), last = min(points.count - 1, Int(climb.endM / spacing))
      var i = first
      while i < last {
        guard grades[i] >= RouteWorkout.climbGrade else { i += 1; continue }
        var low = grades[i], high = grades[i], j = i
        while j + 1 <= last {
          let g = grades[j + 1]
          guard g >= RouteWorkout.climbGrade, max(high, g) - min(low, g) <= steadyBand else { break }
          low = min(low, g)
          high = max(high, g)
          j += 1
        }
        let length = Double(j - i) * spacing
        if length >= steadyMinM {
          let gain = points[j].elevationM - points[i].elevationM
          out.append(Climb(startM: points[i].distanceM, lengthM: length, averageGrade: gain / length,
                           maxGrade: points[i...j].map(\.grade).max() ?? 0))
        }
        i = j + 1
      }
    }
    return out
  }

  /// The steady stretch under `distanceM`, if any.
  public func steadySection(at distanceM: Double) -> Climb? {
    let d = wrap(distanceM)
    return steadySections.first { d >= $0.startM && d < $0.endM }
  }
}
