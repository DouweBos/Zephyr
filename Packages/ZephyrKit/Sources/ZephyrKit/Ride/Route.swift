import Foundation

/// The kind of country a route runs through, for picking one.
nonisolated public enum RouteStyle: String, Codable, CaseIterable, Sendable, Identifiable {
  case flats, coast, hills, alpine, classic

  public var id: String { rawValue }

  public var title: String {
    switch self {
    case .flats: "Flats"
    case .coast: "Coast"
    case .hills: "Hills"
    case .alpine: "Alpine"
    case .classic: "Classic climbs"
    }
  }

  public var symbol: String {
    switch self {
    case .flats: "wind"
    case .coast: "water.waves"
    case .hills: "mountain.2"
    case .alpine: "mountain.2.fill"
    case .classic: "flag.pattern.checkered"
    }
  }
}

/// A named climb on a route.
nonisolated public struct Climb: Hashable, Sendable, Identifiable {
  public let startM: Double
  public let lengthM: Double
  public let averageGrade: Double
  public let maxGrade: Double
  public var id: Double { startM }
  public var endM: Double { startM + lengthM }
  public var gainM: Double { lengthM * averageGrade }
}

/// One point of a route every `Route.spacing` metres: where it is, how high, which way it heads.
nonisolated public struct RoutePoint: Hashable, Sendable {
  public let distanceM: Double
  public let x: Double
  public let y: Double
  public let elevationM: Double
  /// Rise over run to the next point.
  public let grade: Double
  public let heading: Double
}

/// Where a rider is between two route points.
nonisolated public struct RoutePosition: Hashable, Sendable {
  public let x: Double
  public let y: Double
  public let elevationM: Double
  public let heading: Double

  public init(x: Double, y: Double, elevationM: Double, heading: Double) {
    self.x = x
    self.y = y
    self.elevationM = elevationM
    self.heading = heading
  }
}

/// A ride along the island's roads, a point every `Route.spacing` metres: a loop for a named route, or open-ended
/// for a free ride that grows at each junction.
nonisolated public struct Route: Hashable, Sendable, Identifiable {
  public let id: String
  public let name: String
  public let style: RouteStyle
  public let isLoop: Bool
  public let points: [RoutePoint]
  public let climbs: [Climb]
  /// Stretches of the climbs steady enough to hold one power on (`steadySections(in:climbs:isLoop:)`).
  public let steadySections: [Climb]
  /// The roads ridden, in order, when the route was built from the island's network.
  public var traversals: [Traversal] = []
  /// What the road is made of, end to end in route metres; empty means asphalt all the way.
  public var surfaces: [SurfaceStretch] = []
  /// Where it runs through a tunnel, in route metres round a lap.
  public var tunnels: [TunnelStretch] = []
  /// The timed segments it rides, in order round a lap.
  public var segments: [RouteSegment] = []
  /// Where one road meets the next, in route metres round a lap: where riders join and leave a group.
  public var junctionsM: [Double] = []
  /// Where each of Summit Isle's gates starts, in route metres: a level 10 m step from one island to another.
  public var portalsM: [Double] = []

  public static let spacing = 10.0

  /// The height each gate lifts a profile past it, summed from the start (the engine's `profile_lifts`).
  public var profileLiftsM: [Double] = []

  /// How many gates `distanceM` is past the middle of, on its lap: which island a map of where you are shows, as the
  /// ride's camera cuts.
  public func side(at distanceM: Double) -> Int {
    let d = wrap(distanceM)
    return portalsM.filter { $0 + Self.spacing / 2 <= d }.count
  }

  /// The points of the island between the gates either side of `side` (all of them without gates), for a map of where
  /// you are; on a loop the stretch past the last gate runs on into the first.
  public func piece(side: Int) -> [RoutePoint] {
    guard !portalsM.isEmpty else { return points }
    let last = portalsM.count
    func span(_ k: Int) -> [RoutePoint] {
      let start = k > 0 ? Int(((portalsM[k - 1] + Self.spacing) / Self.spacing).rounded()) : 0
      let end = k < last ? min(points.count - 1, Int((portalsM[k] / Self.spacing).rounded())) : points.count - 1
      return start <= end ? Array(points[start...end]) : []
    }
    guard isLoop, side == 0 || side >= last else { return span(max(0, side)) }
    return span(last) + span(0)
  }

  /// The height a profile draws: the road's, lifted past each gate's middle by the engine's `profileLiftsM`, so a gate
  /// is a level join rather than a cliff to the far island's sea or foot.
  public func profileElevation(at distanceM: Double) -> Double {
    let d = wrap(distanceM)
    let lift = { (passed: Int) in passed > 0 && passed <= profileLiftsM.count ? profileLiftsM[passed - 1] : 0 }
    // Level through the gate itself, at the near side's height.
    if let k = portalsM.firstIndex(where: { d >= $0 && d < $0 + Self.spacing }) {
      return points[min(points.count - 1, Int((portalsM[k] / Self.spacing).rounded()))].elevationM + lift(k)
    }
    return elevation(at: d) + lift(side(at: d))
  }

  public var lengthM: Double { Double(isLoop ? points.count : points.count - 1) * Self.spacing }
  /// Route metres at the top of its last KOM in a lap: where a summit finish puts the line.
  public var summitM: Double? { segments.filter { $0.segment.kind == .climb }.map(\.endM).max() }
  public var gainM: Double {
    zip(points, points.dropFirst()).reduce(0) { $0 + max(0, $1.1.elevationM - $1.0.elevationM) }
  }

  /// Distance on the route: wrapped onto a loop for laps, held to the ends of an open route.
  public func wrap(_ distanceM: Double) -> Double {
    let length = lengthM
    guard isLoop else { return min(length, max(0, distanceM)) }
    return (distanceM.truncatingRemainder(dividingBy: length) + length).truncatingRemainder(dividingBy: length)
  }

  public func point(at distanceM: Double) -> RoutePoint {
    points[min(points.count - 1, Int(wrap(distanceM) / Self.spacing))]
  }

  /// Where the route turns back down the road it came, in route metres (a climb's top, an out-and-back's end).
  public var turnaroundsM: [Double] = []
  /// The line every `trackStep` metres, so a rider's metres along it are metres on the ground round a tight bend too,
  /// where the 10 m points' curve would run them fast and slow.
  public let track: [SIMD2<Float>]
  public static let trackStep = 1.0
  /// How far a rider's centre may sit right and left of the route's line every `roomSpacing` metres and stay on the
  /// drawn tarmac (`edgeMarginM` inside it), where a junction's corner or a hairpin's inside leaves less than the width.
  public var roomRight: [Float] = []
  public var roomLeft: [Float] = []

  public func elevation(at distanceM: Double) -> Double { position(at: distanceM).elevationM }

  /// The grade the trainer simulates: the average over the next `ahead` metres, so the road has no steps.
  public func smoothedGrade(at distanceM: Double, ahead: Double = Route.gradeSmoothingM) -> Double {
    let from = wrap(distanceM)
    var to = isLoop ? from + ahead : min(lengthM, from + ahead)
    // A gate is level, and the far island's heights are no slope: read only this side of it.
    if portalsM.contains(where: { from >= $0 && from < $0 + Self.spacing }) { return 0 }
    if let gate = portalsM.filter({ $0 > from && $0 < to }).min() { to = gate }
    guard to > from + 1 else { return point(at: from).grade }
    return (elevation(at: to) - elevation(at: from)) / (to - from)
  }

  public static let gradeSmoothingM = 50.0

  /// The climb under or just ahead of the rider.
  public func climb(near distanceM: Double, within: Double = 1000) -> Climb? {
    let d = wrap(distanceM)
    return climbs.first { d >= $0.startM - within && d < $0.endM }
  }

  /// A route through these road samples, resampled every `spacing` metres. A loop's last sample meets its first.
  public init(id: String, name: String, style: RouteStyle, samples: [RoadSample], isLoop: Bool) {
    self.id = id
    self.name = name
    self.style = style
    self.isLoop = isLoop
    var line = isLoop ? Self.resampleEvenly(samples) : Self.resample(samples)
    if isLoop, line.count > 1 { line.removeLast() }
    points = line.indices.map { i in
      let a = line[i]
      let next: RoadSample? = isLoop ? line[(i + 1) % line.count] : (i + 1 < line.count ? line[i + 1] : nil)
      let heading = next.map { atan2($0.y - a.y, $0.x - a.x) } ?? atan2(a.y - line[max(0, i - 1)].y, a.x - line[max(0, i - 1)].x)
      return RoutePoint(distanceM: Double(i) * Self.spacing, x: a.x, y: a.y, elevationM: a.elevationM,
                        grade: ((next ?? a).elevationM - a.elevationM) / Self.spacing, heading: heading)
    }
    climbs = Self.climbs(in: points, isLoop: isLoop)
    steadySections = Self.steadySections(in: points, climbs: climbs, isLoop: isLoop)
    var dense = isLoop ? Self.resampleEvenly(samples, split: Int(Self.spacing / Self.trackStep))
      : Self.resample(samples, step: Self.trackStep)
    if isLoop, dense.count > 1 { dense.removeLast() }
    track = dense.map { SIMD2(Float($0.x), Float($0.y)) }
  }

  /// A route from points already every `spacing` metres and its 1 m track, as the ride engine builds them; climbs
  /// and steady stretches are found from the points.
  public init(id: String, name: String, style: RouteStyle, isLoop: Bool, points: [RoutePoint], track: [SIMD2<Float>]) {
    self.id = id
    self.name = name
    self.style = style
    self.isLoop = isLoop
    self.points = points
    climbs = Self.climbs(in: points, isLoop: isLoop)
    steadySections = Self.steadySections(in: points, climbs: climbs, isLoop: isLoop)
    self.track = track
  }

  static func resample(_ samples: [RoadSample], step spacing: Double = spacing) -> [RoadSample] {
    guard var previous = samples.first else { return [] }
    var out = [previous]
    var carried = 0.0
    for sample in samples.dropFirst() {
      var segment = hypot(sample.x - previous.x, sample.y - previous.y)
      while carried + segment >= spacing, segment > 0 {
        let w = (spacing - carried) / segment
        previous = RoadSample(x: previous.x + (sample.x - previous.x) * w, y: previous.y + (sample.y - previous.y) * w,
                              elevationM: previous.elevationM + (sample.elevationM - previous.elevationM) * w)
        out.append(previous)
        segment = hypot(sample.x - previous.x, sample.y - previous.y)
        carried = 0
      }
      carried += segment
      previous = sample
    }
    return out
  }

  /// A loop's points spread evenly round it, the last on the first, so it closes without a short step.
  /// `split` points between each of the 10 m ones, for the track.
  static func resampleEvenly(_ samples: [RoadSample], split: Int = 1) -> [RoadSample] {
    let lengths = zip(samples, samples.dropFirst()).map { hypot($1.x - $0.x, $1.y - $0.y) }
    let total = lengths.reduce(0, +)
    let count = max(1, Int((total / spacing).rounded())) * split
    var out: [RoadSample] = []
    var segment = 0, walked = 0.0
    for k in 0..<count {
      let target = Double(k) * total / Double(count)
      while segment < lengths.count - 1, walked + lengths[segment] < target {
        walked += lengths[segment]
        segment += 1
      }
      let w = lengths[segment] > 0 ? (target - walked) / lengths[segment] : 0
      let a = samples[segment], b = samples[segment + 1]
      out.append(RoadSample(x: a.x + (b.x - a.x) * w, y: a.y + (b.y - a.y) * w,
                            elevationM: a.elevationM + (b.elevationM - a.elevationM) * w))
    }
    if let last = samples.last { out.append(last) }
    return out
  }

  static func smooth(_ values: [Double], radius: Int, wrapping: Bool = true) -> [Double] {
    values.indices.map { i in
      let window = (i - radius...i + radius).map { j in
        wrapping ? values[(j % values.count + values.count) % values.count] : values[min(values.count - 1, max(0, j))]
      }
      return window.reduce(0, +) / Double(window.count)
    }
  }

  /// Stretches averaging 3% or more over at least 400 m, merged across short flattenings.
  static func climbs(in points: [RoutePoint], isLoop: Bool) -> [Climb] {
    let grades = smooth(points.map(\.grade), radius: 10, wrapping: isLoop)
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

/// SplitMix64: small, fast and the same on every platform, so a seed always scatters the same trees.
nonisolated public struct SeededRandom: RandomNumberGenerator, Sendable {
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
