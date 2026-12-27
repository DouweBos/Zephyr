import Foundation

/// The weather in the world: one of five skies, or today's weather where the rider lives. It's scenery: it never
/// changes the trainer's resistance or the rider's speed.
nonisolated public enum WorldWeather: String, Codable, CaseIterable, Sendable, Identifiable {
  case today, clear, cloudy, overcast, fog, rain

  public var id: String { rawValue }

  public var title: String {
    switch self {
    case .today: "Today's weather"
    case .clear: "Clear"
    case .cloudy: "Cloudy"
    case .overcast: "Overcast"
    case .fog: "Fog"
    case .rain: "Rain"
    }
  }

  public var symbol: String {
    switch self {
    case .today: "location"
    case .clear: "sun.max"
    case .cloudy: "cloud.sun"
    case .overcast: "cloud"
    case .fog: "cloud.fog"
    case .rain: "cloud.rain"
    }
  }

  /// The sky this setting asks for; Today's weather reads the forecast hour, and is clear without one.
  public func conditions(forecast: HourlyForecast?) -> WeatherConditions {
    switch self {
    case .today: forecast.map(WeatherConditions.init(forecast:)) ?? .clear
    case .clear: .clear
    case .cloudy: .cloudy
    case .overcast: .overcast
    case .fog: .fog
    case .rain: .rain
    }
  }
}

/// How cloudy, foggy, wet and windy the world is, each 0–1 but the wind (m/s, blowing from `windFrom`).
nonisolated public struct WeatherConditions: Hashable, Sendable {
  public var clouds: Double
  public var fog: Double
  public var rain: Double
  public var windSpeed: Double
  /// Radians clockwise from north; the island's prevailing wind is a south-westerly (convention: Zephyr).
  public var windFrom: Double

  public static let prevailingWind = 250 * Double.pi / 180

  public init(clouds: Double, fog: Double, rain: Double, windSpeed: Double, windFrom: Double = prevailingWind) {
    self.clouds = clouds
    self.fog = fog
    self.rain = rain
    self.windSpeed = windSpeed
    self.windFrom = windFrom
  }

  public static let clear = WeatherConditions(clouds: 0.12, fog: 0, rain: 0, windSpeed: 2.5)
  public static let cloudy = WeatherConditions(clouds: 0.5, fog: 0, rain: 0, windSpeed: 4)
  public static let overcast = WeatherConditions(clouds: 0.95, fog: 0.1, rain: 0, windSpeed: 5)
  public static let fog = WeatherConditions(clouds: 0.75, fog: 1, rain: 0, windSpeed: 1)
  public static let rain = WeatherConditions(clouds: 1, fog: 0.25, rain: 1, windSpeed: 7)

  /// A forecast hour as a sky, by its condition symbol (WeatherKit's and Open-Meteo's share SF Symbols): snow and
  /// sleet fall as rain (Aeolia has no snow); drizzle is light rain; heavier hours rain harder.
  public init(forecast hour: HourlyForecast) {
    let symbol = hour.symbol
    let wind = min(hour.windSpeedKph / 3.6, 15)
    let base: WeatherConditions
    if ["rain", "drizzle", "bolt", "snow", "sleet", "hail"].contains(where: symbol.contains) {
      base = .rain
      let light = symbol.contains("drizzle") || hour.precipitationMM < 0.5
      self.init(clouds: base.clouds, fog: base.fog, rain: light ? 0.45 : min(1, 0.6 + hour.precipitationMM / 5),
                windSpeed: wind)
      return
    } else if ["fog", "haze", "smoke", "dust"].contains(where: symbol.contains) {
      base = .fog
    } else if symbol.hasPrefix("wind") {
      base = .cloudy
    } else if symbol.contains("sun") || symbol.contains("moon") {
      base = symbol.hasPrefix("cloud") ? .cloudy : .clear
    } else {
      base = .overcast
    }
    self.init(clouds: base.clouds, fog: base.fog, rain: base.rain, windSpeed: wind)
  }
}

/// The weather as it eases from one sky to another, and the roads wetting in rain and drying after it.
nonisolated public struct WeatherState: Hashable, Sendable {
  public private(set) var now: WeatherConditions
  /// How wet the roads are, 0–1: soaked within a minute of rain, dry ten minutes after it stops (convention: Zephyr).
  public private(set) var wetness: Double

  /// Seconds for a change of sky to come most of the way (a time constant).
  public static let changeS = 20.0
  public static let wettingS = 60.0
  public static let dryingS = 600.0

  /// Starts as the sky asks, the roads already wet if it rains.
  public init(_ conditions: WeatherConditions) {
    now = conditions
    wetness = conditions.rain > 0 ? 1 : 0
  }

  public mutating func step(toward target: WeatherConditions, dt: Double) {
    let k = 1 - exp(-dt / Self.changeS)
    now.clouds += (target.clouds - now.clouds) * k
    now.fog += (target.fog - now.fog) * k
    now.rain += (target.rain - now.rain) * k
    now.windSpeed += (target.windSpeed - now.windSpeed) * k
    now.windFrom = target.windFrom
    if now.rain > 0.05 {
      wetness = min(1, wetness + dt / Self.wettingS * min(1, now.rain * 2))
    } else {
      wetness = max(0, wetness - dt / Self.dryingS)
    }
  }
}
