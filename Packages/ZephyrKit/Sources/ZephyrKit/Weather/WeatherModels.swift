import Foundation

/// The rider's limits for riding outside. Any one failing offers a swap.
public struct WeatherThresholds: Codable, Hashable, Sendable {
  /// 0–1.
  public var maxRainChance: Double
  public var maxWindKph: Double
  public var minTempC: Double
  public var maxTempC: Double

  public init(maxRainChance: Double = 0.5, maxWindKph: Double = 35, minTempC: Double = 2, maxTempC: Double = 32) {
    self.maxRainChance = maxRainChance
    self.maxWindKph = maxWindKph
    self.minTempC = minTempC
    self.maxTempC = maxTempC
  }
}

nonisolated public struct HourlyForecast: Codable, Hashable, Sendable, Identifiable {
  public var date: Date
  public var temperatureC: Double
  /// 0–1.
  public var precipitationChance: Double
  public var precipitationMM: Double
  public var windSpeedKph: Double
  public var windGustKph: Double
  /// An SF Symbol name for the condition.
  public var symbol: String
  public var condition: String

  public var id: Date { date }

  public init(
    date: Date, temperatureC: Double, precipitationChance: Double, precipitationMM: Double = 0, windSpeedKph: Double,
    windGustKph: Double? = nil, symbol: String, condition: String
  ) {
    self.date = date
    self.temperatureC = temperatureC
    self.precipitationChance = precipitationChance
    self.precipitationMM = precipitationMM
    self.windSpeedKph = windSpeedKph
    self.windGustKph = windGustKph ?? windSpeedKph * 1.4
    self.symbol = symbol
    self.condition = condition
  }
}

public enum WeatherIssue: Codable, Hashable, Sendable, Identifiable {
  case rain(chance: Double)
  case wind(kph: Double)
  case cold(celsius: Double)
  case heat(celsius: Double)

  public var id: String {
    switch self {
    case .rain: "rain"
    case .wind: "wind"
    case .cold: "cold"
    case .heat: "heat"
    }
  }

  private enum CodingKeys: String, CodingKey { case kind, chance, kph, celsius }

  /// The backend's `{kind, chance|kph|celsius}`.
  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    switch try c.decode(String.self, forKey: .kind) {
    case "rain": self = .rain(chance: try c.decode(Double.self, forKey: .chance))
    case "wind": self = .wind(kph: try c.decode(Double.self, forKey: .kph))
    case "cold": self = .cold(celsius: try c.decode(Double.self, forKey: .celsius))
    default: self = .heat(celsius: try c.decode(Double.self, forKey: .celsius))
    }
  }

  public func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encode(id, forKey: .kind)
    switch self {
    case .rain(let chance): try c.encode(chance, forKey: .chance)
    case .wind(let kph): try c.encode(kph, forKey: .kph)
    case .cold(let celsius), .heat(let celsius): try c.encode(celsius, forKey: .celsius)
    }
  }

  public var symbol: String {
    switch self {
    case .rain: "cloud.rain"
    case .wind: "wind"
    case .cold: "thermometer.snowflake"
    case .heat: "thermometer.sun"
    }
  }

  public var title: String {
    switch self {
    case .rain(let chance): "\(Int((chance * 100).rounded()))% chance of rain"
    case .wind(let kph): "Wind \(Int(kph.rounded())) km/h"
    case .cold(let celsius): "\(Int(celsius.rounded()))° and cold"
    case .heat(let celsius): "\(Int(celsius.rounded()))° and hot"
    }
  }
}

/// The forecast for one session's riding window and whether it's fit to ride.
public struct WeatherVerdict: Codable, Hashable, Sendable {
  public var issues: [WeatherIssue]
  public var hours: [HourlyForecast]

  public init(issues: [WeatherIssue], hours: [HourlyForecast]) {
    self.issues = issues
    self.hours = hours
  }

  public var passes: Bool { issues.isEmpty }
  public var minTemp: Double? { hours.map(\.temperatureC).min() }
  public var maxTemp: Double? { hours.map(\.temperatureC).max() }
  public var maxRainChance: Double? { hours.map(\.precipitationChance).max() }
  public var maxWind: Double? { hours.map(\.windSpeedKph).max() }
  /// The condition of the window's middle hour, for the card.
  public var headline: HourlyForecast? { hours.isEmpty ? nil : hours[hours.count / 2] }
}

/// Where forecasts come from: WeatherKit in the app, Open-Meteo as a fallback, fixtures in previews.
public protocol WeatherProviding: AnyObject {
  func hourlyForecast(latitude: Double, longitude: Double, from: Date, to: Date) async throws -> [HourlyForecast]
}
