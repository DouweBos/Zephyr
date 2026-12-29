import Foundation

nonisolated extension IslandBuilder {
  /// OpenMapTiles' classes as the world's: main roads are country roads, the rest lanes; a road with a long climb
  /// on it is a pass.
  static func roadClass(_ classes: [String?], climbs: [Climb]) -> RoadClass {
    var metres: [RoadClass: Int] = [:]
    for cls in classes.compactMap({ $0 }) {
      metres[["trunk", "primary", "secondary", "tertiary", "busway"].contains(cls) ? .country : .lane, default: 0] += 1
    }
    let main = metres.max { $0.value < $1.value }?.key ?? .country
    let alpine = climbs.contains { $0.lengthM >= 4000 && $0.averageGrade >= 0.05 }
    return main == .country && alpine ? .pass : main
  }

  /// Unpaved stretches of 30 m or more, as gravel.
  static func surfaces(_ unpaved: [Bool]) -> [ClimbFile.Stretch] {
    var out: [ClimbFile.Stretch] = [], start: Int?
    for (i, rough) in (unpaved + [false]).enumerated() {
      if rough, start == nil { start = i }
      if !rough, let s = start {
        if Double(i - s) * Route.spacing >= 30 {
          out.append(ClimbFile.Stretch(start: Double(s) * Route.spacing, end: Double(i) * Route.spacing, surface: "gravel"))
        }
        start = nil
      }
    }
    return out
  }

  /// Length, climbing and the steepest 100 m.
  static func stats(_ heights: [Double], source: String) -> ClimbStats {
    let length = Double(max(1, heights.count - 1)) * Route.spacing
    var gain = 0.0, rising = 0.0
    for (a, b) in zip(heights, heights.dropFirst()) where b > a {
      gain += b - a
      rising += Route.spacing
    }
    let grades = Smoothing.mean(zip(heights, heights.dropFirst()).map { ($1 - $0) / Route.spacing }, radius: 5)
    return ClimbStats(lengthKm: (length / 10).rounded() / 100, gainM: gain.rounded(),
                      averagePct: rising > 0 ? (gain / rising * 1000).rounded() / 10 : 0,
                      maxPct: ((grades.max() ?? 0) * 1000).rounded() / 10, source: source)
  }

  // swiftlint:disable:next function_parameter_count
  static func file(track: GPXTrack, name fallback: String?, frame: GeoFrame, line: MapFeatures.Snapped, heights: [Double], loop: Bool,
                   grid: (nx: Int, ny: Int, values: [Double]), cover: (nx: Int, ny: Int, classes: [UInt8]), steps: (grid: Double, cover: Double),
                   bounds: (minX: Double, minY: Double, maxX: Double, maxY: Double), map: MapFeatures) -> ClimbFile {
    let stats = stats(heights, source: "GPX file")
    let samples = zip(line.line, heights).map { RoadSample(x: $0.0.x, y: $0.0.y, elevationM: $0.1) }
    let climbs = ImportedClimbs.detect(samples)
    let tops = climbs.map { samples[min(samples.count - 1, Int(($0.endM / Route.spacing).rounded()))] }
    // A named route's only climb is the route ("Col du Tourmalet"); otherwise each takes the map's name at its top.
    let names = track.name != nil && climbs.count == 1 ? [nil] : map.climbNames(tops: tops.map { ($0.x, $0.y) })
    let named = zip(climbs, names).compactMap { climb, name in
      name.map { ClimbFile.NamedClimb(top: (climb.endM * 10).rounded() / 10, name: $0) }
    }
    let place = map.place(near: line.line[0])
    let round1 = { (v: Double) in (v * 10).rounded() / 10 }
    var file = ClimbFile(
      id: id(for: track), name: track.name ?? fallback ?? ClimbNames.route(startingFrom: place, isLoop: loop),
      side: place.map { "from \($0)" } ?? "from the start", country: "",
      published: stats, simulated: stats, origin: ClimbFile.Origin(lat: frame.lat0, lon: frame.lon0),
      attribution: MapTileSource.attribution, surfaces: surfaces(line.unpaved),
      road: ClimbFile.Line(x: line.line.map { round1($0.x) }, y: line.line.map { round1($0.y) },
                           h: heights.map { ($0 * 100).rounded() / 100 }),
      grid: ClimbFile.HeightGrid(minX: bounds.minX, minY: bounds.minY, step: steps.grid,
                                 nx: grid.nx, ny: grid.ny, decimetres: pack(heights: grid.values, nx: grid.nx)),
      cover: ClimbFile.CoverGrid(minX: bounds.minX, minY: bounds.minY, step: steps.cover, nx: cover.nx, ny: cover.ny, classes: pack(Data(cover.classes))),
      source: "gpx", loop: loop, roadClass: roadClass(line.classes, climbs: climbs).rawValue)
    file.climbs = named
    return file
  }
}

/// Climbs found on an imported road by its gradient, each timed as a climb segment.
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
