import Foundation

/// What the phone needs once per ride rather than twice a second: the road, the workout and the partners on offer.
/// The Mac sends it on connecting and again only when its `key` changes.
nonisolated public struct RideRemoteSetup: Codable, Hashable, Sendable {
  /// Changes when the road, the workout or the partners do.
  public var key: String
  public var routeID: String
  public var routeName: String
  public var style: RouteStyle
  public var isLoop: Bool
  /// The Mac's route length, to map its metres onto the road the phone rebuilds.
  public var lengthM: Double
  /// x, y and elevation of each point in decimetres, each the difference from the point before.
  public var road: [Int]
  /// The workout's indoor steps and where its intervals fall on the road, in the Mac's metres.
  public var steps: [WorkoutStep]?
  public var intervals: [Interval]?
  /// Zone partners the rider can switch to; nil when the partner can't be changed.
  public var partners: [PacePartner]?

  public struct Interval: Codable, Hashable, Sendable {
    public var startM: Double
    public var endM: Double
    public var target: Double
    public var isHard: Bool
  }

  /// The most road points sent: a 90 km route still frames well under the message limit.
  public static let maxPoints = 1500

  public init(route: Route, workout: RouteWorkout?, steps: [WorkoutStep]?, partners: [PacePartner]?) {
    routeID = route.id
    routeName = route.name
    style = route.style
    isLoop = route.isLoop
    lengthM = route.lengthM
    road = Self.encode(route)
    self.steps = steps
    intervals = workout?.placements.map { Interval(startM: $0.startM, endM: $0.endM, target: $0.target, isHard: $0.isHard) }
    self.partners = partners
    key = Self.key(route: route, workout: workout, steps: steps, partners: partners)
  }

  /// The setup's key without building it, for the Mac to stamp each status with cheaply.
  public static func key(route: Route, workout: RouteWorkout?, steps: [WorkoutStep]?, partners: [PacePartner]?) -> String {
    [route.id, "\(route.points.count)", steps.map { "\($0.count)-\($0.reduce(0) { $0 + $1.durationSec })" } ?? "free",
     "\(workout?.startM ?? -1)", partners.map { $0.map(\.name).joined(separator: ",") } ?? "-"].joined(separator: "|")
  }

  static func encode(_ route: Route) -> [Int] {
    let stride = max(1, Int((Double(route.points.count) / Double(maxPoints - 1)).rounded(.up)))
    var picked = Swift.stride(from: 0, to: route.points.count, by: stride).map { route.points[$0] }
    if let last = route.points.last, picked.last != last { picked.append(last) }
    var out: [Int] = []
    out.reserveCapacity(picked.count * 3)
    var previous = (0, 0, 0)
    for point in picked {
      let p = (Int((point.x * 10).rounded()), Int((point.y * 10).rounded()), Int((point.elevationM * 10).rounded()))
      out += [p.0 - previous.0, p.1 - previous.1, p.2 - previous.2]
      previous = p
    }
    return out
  }

  /// The road's points, back from decimetre differences.
  public var samples: [RoadSample] {
    var out: [RoadSample] = []
    var x = 0, y = 0, z = 0
    for k in Swift.stride(from: 0, to: road.count - 2, by: 3) {
      x += road[k]
      y += road[k + 1]
      z += road[k + 2]
      out.append(RoadSample(x: Double(x) / 10, y: Double(y) / 10, elevationM: Double(z) / 10))
    }
    return out
  }

  /// The ride's road on the phone: the library's own route when it's the same one, else rebuilt from the points.
  public func course() -> RideRemoteCourse {
    if let known = RouteLibrary.route(id: routeID), abs(known.lengthM - lengthM) < 1 {
      return RideRemoteCourse(setup: self, route: known)
    }
    var line = samples
    if isLoop, let first = line.first { line.append(first) }
    return RideRemoteCourse(setup: self, route: Route(id: routeID, name: routeName, style: style, samples: line, isLoop: isLoop))
  }
}

/// The Mac's road rebuilt on the phone, with the Mac's metres mapped onto it.
nonisolated public struct RideRemoteCourse: Hashable, Sendable {
  public let setup: RideRemoteSetup
  public let route: Route
  /// Phone metres per Mac metre: a rebuilt road cuts the corners its fewer points skip.
  public let scale: Double
  public let placements: [RouteWorkout.Placement]

  init(setup: RideRemoteSetup, route: Route) {
    self.setup = setup
    self.route = route
    let scale = setup.lengthM > 0 && route.lengthM > 0 ? route.lengthM / setup.lengthM : 1
    self.scale = scale
    placements = (setup.intervals ?? []).map {
      RouteWorkout.Placement(startM: $0.startM * scale, endM: $0.endM * scale, target: $0.target, isHard: $0.isHard)
    }
  }

  /// A distance in the Mac's metres along its route, on this road.
  public func local(_ macMetres: Double) -> Double { macMetres * scale }
}
