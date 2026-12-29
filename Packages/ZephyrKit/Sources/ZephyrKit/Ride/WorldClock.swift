import Foundation

/// The time of day in the world: the Mac's own clock, a fixed hour, or a compressed day that turns while you ride.
nonisolated public enum WorldClock: String, Codable, CaseIterable, Sendable, Identifiable {
  case cycle, realTime, dawn, morning, midday, afternoon, goldenHour, dusk, night

  public var id: String { rawValue }

  public var title: String {
    switch self {
    case .cycle: "Day cycle"
    case .realTime: "Real time"
    case .dawn: "Dawn"
    case .morning: "Morning"
    case .midday: "Midday"
    case .afternoon: "Afternoon"
    case .goldenHour: "Golden hour"
    case .dusk: "Dusk"
    case .night: "Night"
    }
  }

  public var symbol: String {
    switch self {
    case .cycle: "clock.arrow.2.circlepath"
    case .realTime: "clock"
    case .dawn: "sunrise"
    case .morning, .midday, .afternoon: "sun.max"
    case .goldenHour: "sun.haze"
    case .dusk: "sunset"
    case .night: "moon.stars"
    }
  }

  /// Fixed hours, solar time on the equinox (sunrise 06:00, sunset 18:00); Afternoon is the world's long-standing look.
  public var fixedHour: Double? {
    switch self {
    case .cycle, .realTime: nil
    case .dawn: 6.25
    case .morning: 9.0
    case .midday: 12.5
    case .afternoon: 16.0
    case .goldenHour: 17.2
    case .dusk: 18.35
    case .night: 23.0
    }
  }

  /// One world day per two hours of riding, counted from the ride's start so every ride sets off at 14:30: indoor rides
  /// are mostly on winter evenings, and a wall-clock cycle put many of them in the dark; the afternoon's lower sun
  /// (35° falling to 16° over the first hour) gives the long shadows and warm light the look is drawn for (convention:
  /// Zephyr).
  public static let cycleSeconds = 7_200.0
  /// The cycle's solar hours at its seconds: a long afternoon, a slow golden hour and dusk, 11 minutes of night (sun 6°
  /// or more down, 18:24 to 05:36) and a short dawn and morning, back to 14:30 (convention: Zephyr).
  public static let cycleKeys: [(seconds: Double, hour: Double)] = [
    (0, 14.5), (3_300, 16.6), (4_300, 18), (4_900, 18.4), (5_560, 29.6), (6_000, 30), (7_200, 38.5),
  ]

  /// The world's hour (0..<24, solar time) at `date`, and the day of the year its sun follows. Day cycle counts from
  /// `rideStart`.
  public func hour(at date: Date, rideStart: Date? = nil, timeZone: TimeZone = .current) -> (hour: Double, dayOfYear: Int) {
    if let fixedHour { return (fixedHour, Self.equinox) }
    switch self {
    case .realTime:
      // Standard time is close to solar time; summer time runs an hour ahead of the sun.
      let offset = Double(timeZone.secondsFromGMT(for: date)) - timeZone.daylightSavingTimeOffset(for: date)
      let local = date.timeIntervalSince1970 + offset
      let hour = local.truncatingRemainder(dividingBy: 86_400) / 3_600
      var calendar = Calendar(identifier: .gregorian)
      calendar.timeZone = timeZone
      return ((hour + 24).truncatingRemainder(dividingBy: 24), calendar.ordinality(of: .day, in: .year, for: date) ?? Self.equinox)
    default:
      return (Self.cycleHour(elapsed: date.timeIntervalSince(rideStart ?? date)), Self.equinox)
    }
  }

  /// The compressed day's hour `elapsed` seconds into a ride.
  public static func cycleHour(elapsed: Double) -> Double {
    let t = (elapsed.truncatingRemainder(dividingBy: cycleSeconds) + cycleSeconds).truncatingRemainder(dividingBy: cycleSeconds)
    let k = cycleKeys.indices.dropFirst().first { cycleKeys[$0].seconds >= t } ?? cycleKeys.count - 1
    let a = cycleKeys[k - 1], b = cycleKeys[k]
    let hour = a.hour + (b.hour - a.hour) * (t - a.seconds) / (b.seconds - a.seconds)
    return hour.truncatingRemainder(dividingBy: 24)
  }

  /// 21 March: the sun up at 06:00 and down at 18:00.
  public static let equinox = 80
}

/// Where the sun or moon stands over the island, for a solar hour and day of the year (the textbook declination and
/// hour-angle formulas, good to about a degree).
nonisolated public struct SkyPosition: Hashable, Sendable {
  /// Radians above the horizon (negative below it).
  public var elevation: Double
  /// Radians clockwise from north.
  public var azimuth: Double

  /// Aeolia lies at Provence's latitude, between the polders' North Sea light and the Ventoux's.
  public static let latitude = 44.0

  public init(elevation: Double, azimuth: Double) {
    self.elevation = elevation
    self.azimuth = azimuth
  }

  public static func sun(hour: Double, dayOfYear: Int, latitude: Double = latitude) -> SkyPosition {
    let declination = 23.44 * .pi / 180 * sin(2 * .pi * Double(284 + dayOfYear) / 365)
    return position(hourAngle: (hour - 12) * 15 * .pi / 180, declination: declination, latitude: latitude)
  }

  /// A full moon, opposite the sun: up all night, highest at midnight.
  public static func moon(hour: Double, dayOfYear: Int, latitude: Double = latitude) -> SkyPosition {
    let declination = -23.44 * .pi / 180 * sin(2 * .pi * Double(284 + dayOfYear) / 365)
    return position(hourAngle: (hour - 24) * 15 * .pi / 180, declination: declination, latitude: latitude)
  }

  private static func position(hourAngle h: Double, declination d: Double, latitude: Double) -> SkyPosition {
    let phi = latitude * .pi / 180
    let elevation = asin(sin(phi) * sin(d) + cos(phi) * cos(d) * cos(h))
    let east = -sin(h) * cos(d), north = sin(d) * cos(phi) - cos(d) * sin(phi) * cos(h)
    let azimuth = atan2(east, north)
    return SkyPosition(elevation: elevation, azimuth: azimuth < 0 ? azimuth + 2 * .pi : azimuth)
  }

  /// A unit vector toward it in the world's axes: x east, y up, z south (the renderers' right-handed space).
  public var direction: (x: Double, y: Double, z: Double) {
    (cos(elevation) * sin(azimuth), sin(elevation), -cos(elevation) * cos(azimuth))
  }

  public var degrees: Double { elevation * 180 / .pi }
}
