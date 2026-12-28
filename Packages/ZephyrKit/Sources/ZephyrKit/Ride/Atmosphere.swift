import Foundation

/// What the world's sky and light look like at a moment: the hour, the sun and moon, how dark it is, the lights that
/// come on with it, and the weather. Both renderers draw from it; it never touches the ride's physics or the trainer.
nonisolated public struct Atmosphere: Hashable, Sendable {
  public var hour: Double
  public var sun: SkyPosition
  public var moon: SkyPosition
  public var weather: WeatherConditions
  public var wetness: Double

  public init(hour: Double, dayOfYear: Int, weather: WeatherConditions, wetness: Double) {
    self.hour = hour
    sun = .sun(hour: hour, dayOfYear: dayOfYear)
    moon = .moon(hour: hour, dayOfYear: dayOfYear)
    self.weather = weather
    self.wetness = wetness
  }

  /// The world's long-standing look: a clear late afternoon.
  public static let afternoon = Atmosphere(hour: WorldClock.afternoon.fixedHour ?? 16, dayOfYear: WorldClock.equinox,
                                           weather: .clear, wetness: 0)

  /// 1 in daylight, 0 in full night, crossing through civil twilight (sun 6° below to 6° above the horizon).
  public var daylight: Double { Self.smoothstep(-6, 6, sun.degrees) }

  /// Street lamps, lit windows and riders' lights: on from just before sunset (sun under 4°) until just after
  /// sunrise, fully on once the sun is down (convention: Zephyr, as photocells switch at dusk).
  public var lights: Double { 1 - Self.smoothstep(-1, 4, sun.degrees) }

  /// The light that casts the shadows: the sun by day, the moon by night, fading through zero as one hands over to the
  /// other, so shadows never jump across the road.
  public var keyLight: (position: SkyPosition, strength: Double, isMoon: Bool) {
    let shade = 1 - 0.8 * weather.clouds * weather.clouds - 0.4 * weather.fog
    if sun.degrees > -2 {
      return (sun, Self.smoothstep(-2, 3, sun.degrees) * max(0.1, shade), false)
    }
    let rise = Self.smoothstep(-2, -8, sun.degrees) * Self.smoothstep(0, 10, moon.degrees)
    // Cloud spreads the moonlight more than it hides it: a cloudy night is dim, not black.
    return (moon, Self.moonlight * rise * max(0.35, shade), true)
  }

  /// The full moon's light beside the sun's: far brighter than the real one (a 400,000th), so night roads read on a
  /// screen, as night scenes are lit in film (convention: Zephyr).
  public static let moonlight = 0.15

  static func smoothstep(_ edge0: Double, _ edge1: Double, _ x: Double) -> Double {
    let t = min(max((x - edge0) / (edge1 - edge0), 0), 1)
    return t * t * (3 - 2 * t)
  }
}

/// Keeps a ride's atmosphere: the clock and weather the rider picked (changeable mid-ride), the weather easing
/// between them, and today's forecast for Today's weather.
nonisolated public struct AtmosphereDirector: Hashable, Sendable {
  public var clock: WorldClock
  public var weather: WorldWeather {
    didSet { target = weather.conditions(forecast: forecast) }
  }
  public var forecast: HourlyForecast? {
    didSet { target = weather.conditions(forecast: forecast) }
  }
  public private(set) var state: WeatherState
  private var target: WeatherConditions
  /// When the ride began: Day cycle counts its hours from here.
  public let rideStart: Date

  public init(clock: WorldClock, weather: WorldWeather, forecast: HourlyForecast? = nil, rideStart: Date = .now) {
    self.clock = clock
    self.rideStart = rideStart
    self.weather = weather
    self.forecast = forecast
    target = weather.conditions(forecast: forecast)
    state = WeatherState(target)
  }

  public mutating func step(dt: Double) {
    state.step(toward: target, dt: dt)
  }

  public func atmosphere(at date: Date, timeZone: TimeZone = .current) -> Atmosphere {
    let time = clock.hour(at: date, rideStart: rideStart, timeZone: timeZone)
    return Atmosphere(hour: time.hour, dayOfYear: time.dayOfYear, weather: state.now, wetness: state.wetness)
  }

  /// The forecast hour nearest `date`, for Today's weather.
  public static func hour(of forecast: [HourlyForecast], at date: Date) -> HourlyForecast? {
    forecast.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
      .flatMap { abs($0.date.timeIntervalSince(date)) <= 3 * 3_600 ? $0 : nil }
  }
}
