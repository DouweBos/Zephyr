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

  /// One world day per two hours of riding, the day (05:30–18:30) taking 96 minutes and the night 24, synced to the
  /// wall clock so every ride and every rider sees the same hour (convention: Zephyr, after Zwift's compressed day).
  public static let cycleSeconds = 7_200.0
  public static let cycleDaySeconds = 5_760.0
  public static let cycleDawn = 5.5
  public static let cycleDusk = 18.5

  /// The world's hour (0..<24, solar time) at `date`, and the day of the year its sun follows.
  public func hour(at date: Date, timeZone: TimeZone = .current) -> (hour: Double, dayOfYear: Int) {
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
      return (Self.cycleHour(at: date), Self.equinox)
    }
  }

  /// The compressed day's hour at `date`.
  public static func cycleHour(at date: Date) -> Double {
    let t = date.timeIntervalSince1970.truncatingRemainder(dividingBy: cycleSeconds)
    let dayHours = cycleDusk - cycleDawn
    if t < cycleDaySeconds { return cycleDawn + t / cycleDaySeconds * dayHours }
    let night = (t - cycleDaySeconds) / (cycleSeconds - cycleDaySeconds) * (24 - dayHours)
    return (cycleDusk + night).truncatingRemainder(dividingBy: 24)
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
