import Foundation

/// The island's roads as drawn: junctions and the bends between them, in kilometres
/// (spec/composites/aeolia-world-design.md, Regions and Road character).
nonisolated enum RoadLayout {
  /// How a road runs between its bends.
  enum Character {
    /// Smooth sweeping curves through the drawn bends.
    case road
    /// Winding: the curve swings `amplitude` metres either side over a `wavelength`, easing out near its junctions.
    case winding(amplitude: Double, wavelength: Double)
    /// Polder roads: dead straight between the bends, turning at square corners of this radius in metres.
    case grid(radius: Double)
  }

  /// How wide a road is.
  enum Width {
    /// Two lanes and a red cycle lane each side, kerbs and footpaths.
    case main
    /// A country lane: two narrow lanes, no cycle lanes, grass verges.
    case lane

    var halfWidth: Double {
      switch self {
      case .main: WorldMap.roadHalfWidth
      case .lane: 3.0
      }
    }
  }

  struct Plan {
    let name: String
    let from: String
    let to: String
    let via: [(Double, Double)]
    var character: Character = .road
    var width: Width = .main
    /// Climbs at an even grade between its junctions, as a pass road does, rather than following the ground.
    var steady = false
    /// Steepest it may be: walls get steeper than the island's other roads.
    var maxGrade = RoadBuilder.maxGrade
    /// Samples the ground is averaged over each way; walls follow the ground more closely.
    var smoothing = RoadBuilder.smoothing
  }

  static let lane = Character.winding(amplitude: 45, wavelength: 520)
  static let ridge = Character.winding(amplitude: 30, wavelength: 720)
  static let coastal = Character.winding(amplitude: 35, wavelength: 900)
  static let polder = Character.grid(radius: 30)

  static let junctions: [(id: String, name: String, x: Double, y: Double)] = [
    ("havenmouth", "Havenmouth", 0.0, -8.4),
    ("saltpans", "Saltpans", -5.5, -7.0),
    ("polder-cross", "Polder Cross", -7.5, -2.0),
    ("north-dyke", "North Dyke", -6.5, 4.0),
    ("windmill-corner", "Windmill Corner", -3.8, 1.0),
    ("market", "Market Square", 0.0, -2.5),
    ("beech-crossing", "Beech Crossing", 2.5, 1.5),
    ("north-bay", "North Bay", -1.0, 7.8),
    ("ridge-foot", "Ridge Foot", 4.6, 3.2),
    ("col", "Col du Vent", 6.3, 5.7),
    ("east-bay", "East Bay", 8.9, 3.9),
    ("east-cross", "East Cross", 8.3, -1.0),
    ("lighthouse", "Lighthouse Point", 6.0, -6.6),
    ("quay", "Havenmouth Quay", 0.75, -9.05),
    ("fort-hill", "Fort Hill", 1.0, -7.6),
    ("chapel-hill", "Chapel Hill", 1.9, -4.2),
    ("vintners-cross", "Vintner's Cross", 4.3, -4.9),
    ("beacon", "Beacon Hill", 1.5, 5.1),
  ]

  static let plans: [Plan] = [
    Plan(name: "Harbour Road", from: "havenmouth", to: "saltpans", via: [(-1.6, -8.5), (-3.6, -8.1)], character: coastal),
    Plan(name: "Saltmarsh Lane", from: "saltpans", to: "polder-cross", via: [(-6.9, -6.0), (-6.9, -3.4), (-7.5, -3.4)],
         character: polder),
    Plan(name: "Long Dyke", from: "polder-cross", to: "north-dyke", via: [(-8.4, -0.4), (-8.3, 1.6), (-7.6, 3.0)]),
    // Inland of the Long Dyke, so the polders have a loop with no climb at all.
    Plan(name: "Sluice Road", from: "polder-cross", to: "north-dyke", via: [(-7.15, -1.5), (-7.15, 2.4), (-6.5, 2.4)], character: polder),
    Plan(name: "Mill Road", from: "north-dyke", to: "windmill-corner", via: [(-5.3, 4.0), (-5.3, 1.9), (-3.9, 1.9)],
         character: polder),
    Plan(name: "Canal Road", from: "polder-cross", to: "windmill-corner", via: [(-6.0, -2.0), (-6.0, -0.3), (-5.0, -0.3)],
         character: polder),
    Plan(name: "Market Road", from: "windmill-corner", to: "market", via: [(-2.6, 0.0), (-1.3, -1.4)], character: lane),
    Plan(name: "Old Salt Road", from: "saltpans", to: "market", via: [(-4.2, -5.6), (-2.4, -4.6), (-1.0, -3.4)],
         character: lane, width: .lane),
    Plan(name: "Harbour Hill", from: "fort-hill", to: "market", via: [(0.4, -6.5), (-0.1, -5.4), (0.5, -4.0)],
         character: .winding(amplitude: 55, wavelength: 460)),
    Plan(name: "Beech Road", from: "market", to: "beech-crossing", via: [(1.2, -1.6), (1.5, -0.2)], character: lane),
    Plan(name: "North Coast Road", from: "north-dyke", to: "north-bay", via: [(-5.6, 5.6), (-3.8, 6.8), (-2.2, 7.5)],
         character: coastal),
    Plan(name: "Bay Road", from: "windmill-corner", to: "north-bay", via: [(-3.2, 2.8), (-2.4, 4.6), (-1.8, 6.2)],
         character: .winding(amplitude: 40, wavelength: 650)),
    Plan(name: "Ridgeway", from: "beech-crossing", to: "beacon", via: [(2.0, 3.2), (1.7, 4.3)], character: ridge, width: .lane),
    Plan(name: "North Ridge", from: "beacon", to: "north-bay", via: [(0.4, 6.6)], character: ridge, width: .lane),
    Plan(name: "Valley Road", from: "beech-crossing", to: "ridge-foot", via: [(3.4, 2.0), (4.0, 2.4)], character: lane, width: .lane),
    Plan(name: "Col du Vent, south side", from: "ridge-foot", to: "col",
         via: switchbacks(from: (4.6, 3.2), to: (6.3, 5.7), legs: 18, width: 0.5), steady: true),
    Plan(name: "Col du Vent, east side", from: "col", to: "east-bay",
         via: switchbacks(from: (6.3, 5.7), to: (8.9, 3.9), legs: 14, width: 0.45), steady: true),
    Plan(name: "Col du Vent, north side", from: "col", to: "north-bay",
         via: switchbacks(from: (6.3, 5.7), to: (4.4, 7.6), legs: 14, width: 0.45, flip: true) + [(2.6, 8.0), (1.0, 8.0)],
         steady: true),
    Plan(name: "Pine Road", from: "ridge-foot", to: "east-cross", via: [(5.8, 2.4), (7.0, 1.2), (7.9, 0.2)],
         character: .winding(amplitude: 40, wavelength: 380), width: .lane),
    Plan(name: "East Coast Road", from: "east-bay", to: "east-cross", via: [(9.8, 2.6), (9.8, 0.6)], character: coastal),
    Plan(name: "Cross Island Road", from: "market", to: "east-cross", via: [(1.8, -3.0), (3.8, -2.4), (6.0, -1.8)],
         character: .winding(amplitude: 40, wavelength: 650)),
    Plan(name: "Cliff Road", from: "east-cross", to: "lighthouse", via: [(8.8, -2.8), (8.4, -4.6), (7.3, -5.8)],
         character: coastal),
    Plan(name: "South Cliffs", from: "lighthouse", to: "quay", via: [(4.6, -7.4), (2.8, -8.2), (1.7, -9.15)],
         character: coastal),
    // Havenmouth's crit: the seafront sprint, Fort Street up out of the harbour, the Ramparts back down.
    Plan(name: "The Promenade", from: "havenmouth", to: "quay", via: [(0.4, -8.8)]),
    Plan(name: "Fort Street", from: "quay", to: "fort-hill", via: [(1.25, -8.75), (1.3, -8.1)],
         character: .winding(amplitude: 20, wavelength: 300), width: .lane, maxGrade: 0.12),
    Plan(name: "Ramparts", from: "fort-hill", to: "havenmouth", via: [(0.55, -7.75), (0.2, -8.05)], width: .lane),
    // The vineyards: the Chapel Wall up its knoll from Market Square, lanes on through the vines.
    Plan(name: "Chapel Wall", from: "market", to: "chapel-hill", via: [(0.6, -3.2), (1.3, -3.7)],
         character: .winding(amplitude: 20, wavelength: 360), width: .lane, maxGrade: 0.14, smoothing: 4),
    Plan(name: "Vine Lane", from: "chapel-hill", to: "vintners-cross", via: [(2.9, -4.3), (3.6, -4.95)], character: lane, width: .lane),
    Plan(name: "Coombe Lane", from: "chapel-hill", to: "fort-hill", via: [(2.2, -5.4), (1.7, -6.6)], character: lane, width: .lane),
    Plan(name: "Cellar Road", from: "vintners-cross", to: "lighthouse", via: [(5.0, -5.8)], character: lane, width: .lane),
    Plan(name: "Terrace Road", from: "vintners-cross", to: "east-cross", via: [(5.6, -3.9), (7.0, -2.6)], character: lane, width: .lane),
    Plan(name: "Beacon Road", from: "beacon", to: "ridge-foot", via: [(2.7, 4.8), (3.7, 4.1)], character: lane, width: .lane),
  ]

  /// Hairpins up a slope: legs across the fall line, each a little higher than the last.
  static func switchbacks(from a: (Double, Double), to b: (Double, Double), legs: Int, width: Double,
                          flip: Bool = false) -> [(Double, Double)] {
    let dx = b.0 - a.0, dy = b.1 - a.1
    let length = (dx * dx + dy * dy).squareRoot()
    let px = -dy / length, py = dx / length
    return (1..<legs).map { leg in
      let t = Double(leg) / Double(legs)
      let side = (leg % 2 == 0) != flip ? -0.5 : 0.5
      return (a.0 + dx * t + px * width * side, a.1 + dy * t + py * width * side)
    }
  }
}

nonisolated extension RoadBuilder {
  /// Straight legs through the points, each corner rounded to `radius` metres.
  static func filleted(_ points: [(Double, Double)], radius: Double) -> [(Double, Double)] {
    guard points.count > 2 else { return points }
    var out = [points[0]]
    for i in 1..<(points.count - 1) {
      let p = points[i], a = points[i - 1], b = points[i + 1]
      let ina = (a.0 - p.0, a.1 - p.1), inb = (b.0 - p.0, b.1 - p.1)
      let la = hypot(ina.0, ina.1), lb = hypot(inb.0, inb.1)
      let ua = (ina.0 / la, ina.1 / la), ub = (inb.0 / lb, inb.1 / lb)
      let angle = acos(max(-1, min(1, ua.0 * ub.0 + ua.1 * ub.1)))
      let cut = min(la / 2, lb / 2, radius / tan(angle / 2))
      let start = (p.0 + ua.0 * cut, p.1 + ua.1 * cut), end = (p.0 + ub.0 * cut, p.1 + ub.1 * cut)
      // A quadratic Bézier through the corner stands in for the arc.
      for k in 0...8 {
        let t = Double(k) / 8, u = 1 - t
        out.append((u * u * start.0 + 2 * u * t * p.0 + t * t * end.0, u * u * start.1 + 2 * u * t * p.1 + t * t * end.1))
      }
    }
    out.append(points[points.count - 1])
    return out
  }

  /// The line swung side to side by two sine waves with seeded phases, easing to nothing within 400 m of either end
  /// so junctions stay clean.
  static func winding(_ line: [(Double, Double)], amplitude: Double, wavelength: Double, seed: Int) -> [(Double, Double)] {
    var rng = SeededRandom(seed: 0x00B3_7D00 &+ UInt64(seed))
    let phase1 = Double.random(in: 0..<(2 * .pi), using: &rng), phase2 = Double.random(in: 0..<(2 * .pi), using: &rng)
    var along = [0.0]
    for (a, b) in zip(line, line.dropFirst()) { along.append(along[along.count - 1] + hypot(b.0 - a.0, b.1 - a.1)) }
    let total = along.last ?? 0
    return line.indices.map { i in
      let a = line[max(0, i - 1)], b = line[min(line.count - 1, i + 1)]
      let length = max(1e-6, hypot(b.0 - a.0, b.1 - a.1))
      let nx = -(b.1 - a.1) / length, ny = (b.0 - a.0) / length
      let s = along[i]
      let ease = smoothstep(0, 400, s) * smoothstep(0, 400, total - s)
      let swing = 0.65 * sin(2 * .pi * s / wavelength + phase1) + 0.35 * sin(2 * .pi * s / (wavelength * 0.47) + phase2)
      let offset = amplitude * ease * swing
      return (line[i].0 + nx * offset, line[i].1 + ny * offset)
    }
  }
}
