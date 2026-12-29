import Foundation

/// A route the rider draws in the route builder: their points, the roads between them, and whether it closes into
/// a loop or rides out and back. It becomes a GPX track for `IslandBuilder`, as an imported file would.
nonisolated public struct DrawnRoute: Hashable, Sendable {
  public enum Shape: String, Sendable, CaseIterable {
    /// Ridden to its end and back, as every route that isn't a loop rides.
    case outAndBack
    /// The last point routed back to the first.
    case loop
  }

  /// The points, each on a road.
  public private(set) var waypoints: [RoadRouter.Point] = []
  /// `legs[i]` joins `waypoints[i]` to `waypoints[i + 1]`.
  public private(set) var legs: [RoadRouter.Leg] = []
  /// For a loop, the way from the last point back to the first.
  public private(set) var closing: RoadRouter.Leg?
  public var shape = Shape.outAndBack

  public init() {}

  public var isEmpty: Bool { waypoints.isEmpty }

  /// Starts again from one point, keeping the shape.
  public mutating func start(at point: RoadRouter.Point) {
    clear()
    waypoints = [point]
  }

  /// The next point, reached along `leg`; a loop's closing way is worked out again for it.
  public mutating func add(_ leg: RoadRouter.Leg) {
    guard let end = leg.points.last else { return }
    waypoints.append(end)
    legs.append(leg)
    closing = nil
  }

  public mutating func close(with leg: RoadRouter.Leg?) { closing = leg }

  /// Takes the last point off.
  public mutating func undo() {
    guard !waypoints.isEmpty else { return }
    waypoints.removeLast()
    if !legs.isEmpty { legs.removeLast() }
    closing = nil
  }

  public mutating func clear() {
    let shape = shape
    self = DrawnRoute()
    self.shape = shape
  }

  /// A loop needs its closing way before it's complete.
  public var needsClosing: Bool { shape == .loop && legs.count >= 1 && closing == nil }

  /// The whole line as drawn, joints not repeated; a loop's closing way included.
  public var line: [RoadRouter.Point] {
    var out: [RoadRouter.Point] = waypoints.prefix(1).map { $0 }
    for leg in legs + (shape == .loop ? [closing].compactMap { $0 } : []) {
      out.append(contentsOf: leg.points.drop { $0 == out.last })
    }
    return out
  }

  /// The drawn line's length.
  public var drawnM: Double { (legs + (shape == .loop ? [closing].compactMap { $0 } : [])).reduce(0) { $0 + $1.lengthM } }

  /// A lap as it rides: a loop round once, anything else there and back.
  public var lapM: Double { shape == .loop ? drawnM : drawnM * 2 }

  /// Long and short enough to build, and closed if it's a loop.
  public var canBuild: Bool {
    !needsClosing && drawnM >= GPXTrack.minLengthM && drawnM <= GPXTrack.maxLengthM
  }

  /// The line as a GPX track with no heights, so the terrain shapes its road.
  public func track(name: String) -> GPXTrack {
    GPXTrack(name: name.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
             points: line.map { GPXTrack.Point(lat: $0.lat, lon: $0.lon, elevationM: nil) })
  }

  /// The line every 10 m, as latitude and longitude, for its heights.
  public var resampled: [RoadRouter.Point] {
    let track = track(name: "")
    guard track.points.count >= 2 else { return line }
    let frame = track.frame
    return track.resampled(smoothingM: 0).map { frame.latLon(x: $0.x, y: $0.y) }.map { RoadRouter.Point(lat: $0.lat, lon: $0.lon) }
  }

  /// The drawn line as a route for its profile, with heights for each of `resampled`'s points.
  public func profile(heights: [Double]) -> Route? {
    let track = track(name: "")
    guard track.points.count >= 2 else { return nil }
    let line = track.resampled(smoothingM: 0)
    guard line.count == heights.count, line.count >= 2 else { return nil }
    let samples = zip(line, heights).map { RoadSample(x: $0.0.x, y: $0.0.y, elevationM: $0.1) }
    return Route(id: "drawn", name: "", style: .hills, samples: samples, isLoop: false)
  }

  /// Climbing over a lap: a loop's rises, or an out-and-back's rises both ways.
  public func lapGainM(heights: [Double]) -> Double {
    var up = 0.0, down = 0.0
    for (a, b) in zip(heights, heights.dropFirst()) {
      if b > a { up += b - a } else { down += a - b }
    }
    return shape == .loop ? up : up + down
  }
}
