import Foundation

/// An activity's streams as chart lines: power, heart rate, cadence, speed and elevation, each averaged into at most a
/// few hundred points so a long ride draws quickly.
public enum ActivitySeries {
  public enum Kind: String, CaseIterable, Hashable, Sendable {
    case power, heartRate, cadence, speed, elevation

    public var title: String {
      switch self {
      case .power: "Power"
      case .heartRate: "Heart rate"
      case .cadence: "Cadence"
      case .speed: "Speed"
      case .elevation: "Elevation"
      }
    }

    public var unit: String {
      switch self {
      case .power: "W"
      case .heartRate: "bpm"
      case .cadence: "rpm"
      case .speed: "km/h"
      case .elevation: "m"
      }
    }
  }

  public struct Point: Hashable, Sendable {
    public let second: Int
    public let value: Double
  }

  public static let maxPoints = 300

  /// The kinds this activity has a stream for, in chart order.
  public static func kinds(in streams: ActivityStreams?) -> [Kind] {
    guard let streams else { return [] }
    return Kind.allCases.filter { !(values(of: $0, in: streams)?.isEmpty ?? true) }
  }

  public static func points(_ kind: Kind, in streams: ActivityStreams, maxPoints: Int = maxPoints) -> [Point] {
    guard let values = values(of: kind, in: streams), values.count == streams.time.count, !values.isEmpty else { return [] }
    let bin = max(1, Int((Double(values.count) / Double(max(maxPoints, 1))).rounded(.up)))
    return stride(from: 0, to: values.count, by: bin).map { start in
      let slice = values[start..<min(start + bin, values.count)]
      return Point(second: streams.time[start], value: slice.reduce(0, +) / Double(slice.count))
    }
  }

  /// Average and highest of a stream, leaving out zeros for cadence (coasting) and missing heart rate.
  public static func summary(_ kind: Kind, in streams: ActivityStreams) -> (average: Double, max: Double)? {
    guard var values = values(of: kind, in: streams), !values.isEmpty else { return nil }
    if kind == .cadence || kind == .heartRate { values = values.filter { $0 > 0 } }
    guard let top = values.max() else { return nil }
    return (values.reduce(0, +) / Double(values.count), top)
  }

  static func values(of kind: Kind, in streams: ActivityStreams) -> [Double]? {
    switch kind {
    case .power: streams.power
    case .heartRate: streams.heartRate
    case .cadence: streams.cadence
    case .elevation: streams.altitude
    case .speed: speed(streams)
    }
  }

  /// km/h over the last few seconds from the distance stream, or from the GPS track when there's no distance.
  static func speed(_ streams: ActivityStreams) -> [Double]? {
    let distance = streams.distance ?? cumulativeDistance(streams.latlng)
    guard let distance, distance.count == streams.time.count, distance.count > 1 else { return nil }
    let span = 5
    return distance.indices.map { k in
      let from = max(0, k - span)
      let seconds = Double(streams.time[k] - streams.time[from])
      return seconds > 0 ? max(0, distance[k] - distance[from]) / seconds * 3.6 : 0
    }
  }

  static func cumulativeDistance(_ latlng: [[Double]]?) -> [Double]? {
    guard let latlng, latlng.count > 1, latlng.allSatisfy({ $0.count == 2 }) else { return nil }
    var total = 0.0
    var out = [0.0]
    for k in 1..<latlng.count {
      total += haversine(latlng[k - 1], latlng[k])
      out.append(total)
    }
    return out
  }

  static func haversine(_ a: [Double], _ b: [Double]) -> Double {
    let r = 6_371_000.0
    let (lat1, lat2) = (a[0] * .pi / 180, b[0] * .pi / 180)
    let dLat = lat2 - lat1, dLon = (b[1] - a[1]) * .pi / 180
    let h = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
    return 2 * r * asin(min(1, sqrt(h)))
  }
}
