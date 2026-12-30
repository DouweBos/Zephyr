import Foundation

/// Climbs found on an imported road by its gradient, for WorldMap's segments the minimap and HUD still read.
nonisolated public enum ImportedClimbs {
  /// A climb averages this grade or more over at least `minLengthM`, gaining `minGainM`, merged across flattenings
  /// shorter than `mergeM`.
  public static let minGrade = 0.03, minLengthM = 500.0, minGainM = 25.0, mergeM = 200.0

  /// "Col du Tourmalet climb 2", or just the route's name for its only climb, where the map named none.
  public static func name(_ index: Int, of count: Int, route: String) -> String {
    count == 1 ? route : "\(route) climb \(index + 1)"
  }

  /// A climb found on the world's road takes the map's name whose top lies within this of its own.
  public static let namedTopM = 300.0

  public static func detect(_ samples: [RoadSample]) -> [Climb] {
    guard samples.count > 2 else { return [] }
    let grades = Smoothing.mean(zip(samples, samples.dropFirst()).map { ($1.elevationM - $0.elevationM) / Route.spacing }, radius: 5)
    var runs: [(Int, Int)] = [], start: Int?
    for (i, g) in (grades + [0]).enumerated() {
      if g >= minGrade, start == nil { start = i }
      if g < minGrade * 0.6, let s = start {
        runs.append((s, i))
        start = nil
      }
    }
    // Short flattenings don't end a climb.
    var merged: [(Int, Int)] = []
    for run in runs {
      if let last = merged.last, Double(run.0 - last.1) * Route.spacing < mergeM,
         samples[run.0].elevationM >= samples[last.0].elevationM {
        merged[merged.count - 1].1 = run.1
      } else {
        merged.append(run)
      }
    }
    return merged.compactMap { s, e in
      let e = min(e, samples.count - 1), length = Double(e - s) * Route.spacing
      let gain = samples[e].elevationM - samples[s].elevationM
      guard length >= minLengthM, gain >= minGainM, gain / length >= minGrade else { return nil }
      return Climb(startM: Double(s) * Route.spacing, lengthM: length, averageGrade: gain / length,
                   maxGrade: grades[s..<min(e, grades.count)].max() ?? 0)
    }
  }
}

nonisolated enum Smoothing {
  /// A centred running mean, the ends held.
  static func mean(_ v: [Double], radius: Int) -> [Double] {
    guard v.count > 1, radius > 0 else { return v }
    var prefix = [0.0]
    for x in v { prefix.append(prefix[prefix.count - 1] + x) }
    return v.indices.map { i in
      let a = i - radius, b = i + radius
      var sum = prefix[min(v.count, b + 1)] - prefix[max(0, a)]
      if a < 0 { sum += Double(-a) * v[0] }
      if b >= v.count { sum += Double(b - v.count + 1) * v[v.count - 1] }
      return sum / Double(2 * radius + 1)
    }
  }
}
