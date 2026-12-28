import Foundation

nonisolated public enum GPXError: LocalizedError, Equatable {
  case unreadable
  case tooShort
  case tooLong

  public var errorDescription: String? {
    switch self {
    case .unreadable: "That file isn't a GPX track or route Zephyr can read."
    case .tooShort: "That route is shorter than 500 m."
    case .tooLong: "That route is longer than 200 km. Split it into shorter routes to ride it."
    }
  }
}

/// A route from a GPX file: its track points (or route points when it has no track), heights where the file has them.
nonisolated public struct GPXTrack: Hashable, Sendable {
  public struct Point: Hashable, Sendable {
    public let lat: Double, lon: Double
    public let elevationM: Double?
  }

  public let name: String?
  public let points: [Point]

  /// Routes shorter or longer than this aren't imported.
  public static let minLengthM = 500.0, maxLengthM = 200_000.0
  /// A route ending this close to where it started rides as a loop.
  public static let loopGapM = 150.0
  /// Heights count when this share of points has one; otherwise the terrain alone shapes the road.
  public static let elevationShare = 0.8

  public init(name: String?, points: [Point]) {
    self.name = name
    self.points = points
  }

  public init(_ data: Data) throws {
    let reader = GPXReader()
    let parser = XMLParser(data: data)
    parser.delegate = reader
    guard parser.parse() || !reader.track.isEmpty else { throw GPXError.unreadable }
    let points = reader.track.isEmpty ? reader.route : reader.track
    guard points.count >= 2 else { throw GPXError.unreadable }
    self.init(name: reader.name?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty, points: points)
  }

  public var hasElevation: Bool {
    !points.isEmpty && Double(points.filter { $0.elevationM != nil }.count) / Double(points.count) >= Self.elevationShare
  }

  /// The frame the island is laid out in: metres east and north of the first point.
  public var frame: GeoFrame { GeoFrame(lat: points[0].lat, lon: points[0].lon) }

  /// The line in the frame's metres, consecutive duplicates dropped.
  public func line(in frame: GeoFrame) -> [(x: Double, y: Double, h: Double?)] {
    var out: [(x: Double, y: Double, h: Double?)] = []
    for p in points {
      let xy = frame.xy(lat: p.lat, lon: p.lon)
      if let last = out.last, hypot(last.x - xy.x, last.y - xy.y) < 0.5 { continue }
      out.append((xy.x, xy.y, p.elevationM))
    }
    return out
  }

  public var lengthM: Double {
    let l = line(in: frame)
    return zip(l, l.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
  }

  public var isLoop: Bool {
    guard let a = points.first, let b = points.last else { return false }
    let f = frame, end = f.xy(lat: b.lat, lon: b.lon), start = f.xy(lat: a.lat, lon: a.lon)
    return hypot(end.x - start.x, end.y - start.y) <= Self.loopGapM && lengthM > 4 * Self.loopGapM
  }

  /// Throws when the route is too short or too long to ride.
  public func validated() throws -> GPXTrack {
    let length = lengthM
    if length < Self.minLengthM { throw GPXError.tooShort }
    if length > Self.maxLengthM { throw GPXError.tooLong }
    return self
  }

  /// The line every `spacing` metres, heights interpolated and smoothed over `smoothingM` (none at 0; nil where
  /// the file has too few). Smoothing takes out GPS jitter; the terrain corrects the heights later.
  public func resampled(spacing: Double = 10, smoothingM: Double = 50) -> [(x: Double, y: Double, h: Double?)] {
    let l = line(in: frame)
    guard l.count >= 2 else { return l }
    var walked = [0.0]
    for (a, b) in zip(l, l.dropFirst()) { walked.append(walked[walked.count - 1] + hypot(b.x - a.x, b.y - a.y)) }
    let total = walked[walked.count - 1], count = max(1, Int((total / spacing).rounded()))
    let heights = hasElevation ? Self.filled(l.map(\.h)) : nil
    var out: [(x: Double, y: Double, h: Double?)] = [], k = 0
    for i in 0...count {
      let target = total * Double(i) / Double(count)
      while k < walked.count - 2, walked[k + 1] < target { k += 1 }
      let span = max(1e-9, walked[k + 1] - walked[k]), t = min(1, max(0, (target - walked[k]) / span))
      let h = heights.map { $0[k] + ($0[k + 1] - $0[k]) * t }
      out.append((l[k].x + (l[k + 1].x - l[k].x) * t, l[k].y + (l[k + 1].y - l[k].y) * t, h))
    }
    guard heights != nil, smoothingM > 0 else { return out }
    let radius = max(1, Int(smoothingM / spacing / 2))
    let smoothed = Smoothing.mean(Smoothing.mean(out.map { $0.h ?? 0 }, radius: radius), radius: radius)
    return zip(out, smoothed).map { ($0.0.x, $0.0.y, $0.1) }
  }

  /// Gaps in the heights filled from their neighbours.
  static func filled(_ heights: [Double?]) -> [Double] {
    guard let first = heights.compactMap({ $0 }).first else { return heights.map { _ in 0 } }
    var out: [Double] = [], last = first
    for h in heights {
      if let h { last = h }
      out.append(last)
    }
    return out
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

  /// The lowest value within `radius` samples: strips canopy and walls from a surface model.
  static func lowerEnvelope(_ v: [Double], radius: Int) -> [Double] {
    v.indices.map { i in v[max(0, i - radius)...min(v.count - 1, i + radius)].min() ?? v[i] }
  }
}

nonisolated private final class GPXReader: NSObject, XMLParserDelegate {
  var track: [GPXTrack.Point] = [], route: [GPXTrack.Point] = []
  var name: String?
  private var current: (lat: Double, lon: Double, inTrack: Bool)?
  private var elevation: Double?
  private var text = ""

  func parser(_ parser: XMLParser, didStartElement element: String, namespaceURI: String?, qualifiedName: String?,
              attributes: [String: String] = [:]) {
    text = ""
    let local = element.split(separator: ":").last.map(String.init) ?? element
    if local == "trkpt" || local == "rtept", let lat = attributes["lat"].flatMap(Double.init),
       let lon = attributes["lon"].flatMap(Double.init), (-90...90).contains(lat), (-180...180).contains(lon) {
      current = (lat, lon, local == "trkpt")
      elevation = nil
    }
  }

  func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

  func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
    let local = element.split(separator: ":").last.map(String.init) ?? element
    switch local {
    case "ele" where current != nil:
      elevation = Double(text.trimmingCharacters(in: .whitespacesAndNewlines))
    case "name" where current == nil && name == nil:
      name = text
    case "trkpt", "rtept":
      if let c = current {
        let p = GPXTrack.Point(lat: c.lat, lon: c.lon, elevationM: elevation)
        if c.inTrack { track.append(p) } else { route.append(p) }
      }
      current = nil
    default: break
    }
    text = ""
  }
}

nonisolated extension String {
  var nilIfEmpty: String? { isEmpty ? nil : self }
}
