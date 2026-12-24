import Foundation

/// The kind of country a route runs through: sets its climbing and the world's scenery.
public enum RouteStyle: String, Codable, CaseIterable, Sendable, Identifiable {
  case flats, coast, hills, alpine

  public var id: String { rawValue }

  public var title: String {
    switch self {
    case .flats: "Flats"
    case .coast: "Coast"
    case .hills: "Hills"
    case .alpine: "Alpine"
    }
  }

  public var symbol: String {
    switch self {
    case .flats: "wind"
    case .coast: "water.waves"
    case .hills: "mountain.2"
    case .alpine: "mountain.2.fill"
    }
  }
}

/// A named climb on a route.
public struct Climb: Hashable, Sendable, Identifiable {
  public let startM: Double
  public let lengthM: Double
  public let averageGrade: Double
  public let maxGrade: Double
  public var id: Double { startM }
  public var endM: Double { startM + lengthM }
  public var gainM: Double { lengthM * averageGrade }
}

/// One point of a route every `Route.spacing` metres: where it is, how high, which way it heads.
public struct RoutePoint: Hashable, Sendable {
  public let distanceM: Double
  public let x: Double
  public let y: Double
  public let elevationM: Double
  /// Rise over run to the next point.
  public let grade: Double
  public let heading: Double
}

/// A closed loop generated from a seed: the same seed and style give the same road every time.
public struct Route: Hashable, Sendable, Identifiable {
  public let id: String
  public let name: String
  public let style: RouteStyle
  public let seed: UInt64
  public let points: [RoutePoint]
  public let climbs: [Climb]

  public static let spacing = 10.0

  public var lengthM: Double { Double(points.count) * Self.spacing }
  public var gainM: Double {
    zip(points, points.dropFirst()).reduce(0) { $0 + max(0, $1.1.elevationM - $1.0.elevationM) }
  }

  /// Distance wrapped onto the loop, for laps.
  public func wrap(_ distanceM: Double) -> Double {
    let length = lengthM
    return (distanceM.truncatingRemainder(dividingBy: length) + length).truncatingRemainder(dividingBy: length)
  }

  public func point(at distanceM: Double) -> RoutePoint {
    points[min(points.count - 1, Int(wrap(distanceM) / Self.spacing))]
  }

  /// Interpolated elevation, so the camera and the profile glide rather than step.
  public func elevation(at distanceM: Double) -> Double {
    let d = wrap(distanceM) / Self.spacing
    let i = Int(d), f = d - Double(i)
    let a = points[i % points.count].elevationM, b = points[(i + 1) % points.count].elevationM
    return a + (b - a) * f
  }

  /// The grade the trainer simulates: the average over the next `ahead` metres, so the road has no steps.
  public func smoothedGrade(at distanceM: Double, ahead: Double = Route.gradeSmoothingM) -> Double {
    (elevation(at: distanceM + ahead) - elevation(at: distanceM)) / ahead
  }

  public static let gradeSmoothingM = 50.0

  /// The climb under or just ahead of the rider.
  public func climb(near distanceM: Double, within: Double = 1000) -> Climb? {
    let d = wrap(distanceM)
    return climbs.first { d >= $0.startM - within && d < $0.endM }
  }

  public init(id: String, name: String, style: RouteStyle, lengthKm: Double, seed: UInt64) {
    self.id = id
    self.name = name
    self.style = style
    self.seed = seed
    points = RouteGenerator.points(style: style, lengthM: lengthKm * 1000, seed: seed)
    climbs = RouteGenerator.climbs(in: points)
  }
}

/// SplitMix64: small, fast and the same on every platform, so a seed always makes the same route.
public struct SeededRandom: RandomNumberGenerator, Sendable {
  private var state: UInt64
  public init(seed: UInt64) { state = seed }
  public mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
  }
}

enum RouteGenerator {
  /// Per style: how often a climb starts (per km), its length range (m), its grade range and the background roll.
  struct Terrain {
    let climbsPerKm: Double
    let climbLength: ClosedRange<Double>
    let climbGrade: ClosedRange<Double>
    let roll: Double
  }

  static func terrain(_ style: RouteStyle) -> Terrain {
    switch style {
    case .flats: Terrain(climbsPerKm: 0.04, climbLength: 300...700, climbGrade: 0.02...0.04, roll: 0.006)
    case .coast: Terrain(climbsPerKm: 0.12, climbLength: 300...1200, climbGrade: 0.04...0.08, roll: 0.01)
    case .hills: Terrain(climbsPerKm: 0.18, climbLength: 800...3500, climbGrade: 0.04...0.08, roll: 0.015)
    case .alpine: Terrain(climbsPerKm: 0.06, climbLength: 4000...11000, climbGrade: 0.055...0.09, roll: 0.012)
    }
  }

  static func points(style: RouteStyle, lengthM: Double, seed: UInt64) -> [RoutePoint] {
    var rng = SeededRandom(seed: seed)
    let count = max(100, Int(lengthM / Route.spacing))
    let terrain = terrain(style)

    // Grade: a slow random roll plus climbs, each followed by an equal descent so the loop comes back down.
    var grades = [Double](repeating: 0, count: count)
    var roll = 0.0
    for i in 0..<count {
      roll = roll * 0.98 + Double.random(in: -1...1, using: &rng) * terrain.roll * 0.2
      grades[i] = roll
    }
    var i = Int(Double.random(in: 1000...3000, using: &rng) / Route.spacing)
    while i < count {
      let length = Int(Double.random(in: terrain.climbLength, using: &rng) / Route.spacing)
      let grade = Double.random(in: terrain.climbGrade, using: &rng)
      let descent = Int(Double(length) * Double.random(in: 0.7...1.1, using: &rng))
      for j in 0..<length where i + j < count {
        // Climbs ease in and out over their first and last fifth, and vary a little along the way.
        let edge = min(Double(j), Double(length - j)) / max(1, Double(length) / 5)
        grades[i + j] += grade * min(1, edge) * Double.random(in: 0.85...1.15, using: &rng)
      }
      for j in 0..<descent where i + length + j < count {
        grades[i + length + j] -= grade * Double(length) / Double(max(1, descent)) * 0.9
      }
      let gapKm = -log(Double.random(in: 0.05...1, using: &rng)) / terrain.climbsPerKm
      i += length + descent + Int(gapKm * 1000 / Route.spacing)
    }
    grades = smooth(grades, radius: 5)
    // Close the loop in height: what goes up comes back down by the finish.
    let drift = grades.reduce(0, +) / Double(count)
    grades = grades.map { min(0.15, max(-0.15, $0 - drift)) }

    // Heading: gentle random bends, normalised so the road turns one full circle and closes on itself.
    var curvature = [Double](repeating: 0, count: count)
    var bend = 0.0
    for k in 0..<count {
      bend = bend * 0.97 + Double.random(in: -1...1, using: &rng) * 0.004
      curvature[k] = bend
    }
    let turn = (2 * Double.pi - curvature.reduce(0, +)) / Double(count)
    var heading = Double.random(in: 0..<(2 * .pi), using: &rng)
    var x = 0.0, y = 0.0, elevation = Double.random(in: 5...400, using: &rng)
    var raw: [(x: Double, y: Double, z: Double, heading: Double)] = []
    for k in 0..<count {
      raw.append((x, y, elevation, heading))
      heading += curvature[k] + turn
      x += cos(heading) * Route.spacing
      y += sin(heading) * Route.spacing
      elevation += grades[k] * Route.spacing
    }
    // Spread the leftover gap back over the loop so its end meets its start.
    let gapX = x, gapY = y
    return raw.enumerated().map { k, p in
      let share = Double(k) / Double(count)
      return RoutePoint(distanceM: Double(k) * Route.spacing, x: p.x - gapX * share, y: p.y - gapY * share,
                        elevationM: p.z, grade: grades[k], heading: p.heading)
    }
  }

  static func smooth(_ values: [Double], radius: Int) -> [Double] {
    values.indices.map { i in
      let window = (i - radius...i + radius).map { values[($0 + values.count) % values.count] }
      return window.reduce(0, +) / Double(window.count)
    }
  }

  /// Stretches averaging 3% or more over at least 400 m, merged across short flattenings.
  static func climbs(in points: [RoutePoint]) -> [Climb] {
    let grades = smooth(points.map(\.grade), radius: 10)
    var climbs: [Climb] = []
    var start: Int?
    for (i, grade) in grades.enumerated() {
      if grade >= RouteWorkout.climbGrade, start == nil { start = i }
      if grade < RouteWorkout.climbGrade * 0.6 || i == grades.count - 1, let s = start {
        let length = Double(i - s) * Route.spacing
        let gain = points[i].elevationM - points[s].elevationM
        if length >= 400, gain / length >= RouteWorkout.climbGrade {
          climbs.append(Climb(startM: points[s].distanceM, lengthM: length, averageGrade: gain / length,
                              maxGrade: points[s...i].map(\.grade).max() ?? 0))
        }
        start = nil
      }
    }
    return climbs
  }
}
