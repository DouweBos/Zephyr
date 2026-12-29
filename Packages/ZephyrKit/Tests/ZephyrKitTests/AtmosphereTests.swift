import Foundation
import Testing
@testable import ZephyrKit

struct AtmosphereTests {
  private func sun(_ clock: WorldClock) -> SkyPosition {
    let time = clock.hour(at: .now)
    return .sun(hour: time.hour, dayOfYear: time.dayOfYear)
  }

  @Test func theSunRisesInTheEastAndSetsInTheWestOnTheEquinox() {
    let rise = SkyPosition.sun(hour: 6, dayOfYear: WorldClock.equinox)
    let noon = SkyPosition.sun(hour: 12, dayOfYear: WorldClock.equinox)
    let set = SkyPosition.sun(hour: 18, dayOfYear: WorldClock.equinox)
    #expect(abs(rise.degrees) < 1.5 && abs(set.degrees) < 1.5)
    #expect(abs(rise.azimuth * 180 / .pi - 90) < 3 && abs(set.azimuth * 180 / .pi - 270) < 3)
    // 90° less the latitude at noon, due south.
    #expect(abs(noon.degrees - 46) < 1 && abs(noon.azimuth * 180 / .pi - 180) < 1)
    #expect(SkyPosition.sun(hour: 12, dayOfYear: 172).degrees > 68)
  }

  @Test func fixedHoursLookTheirPart() {
    #expect(sun(.dawn).degrees > 0 && sun(.dawn).degrees < 5)
    #expect(sun(.goldenHour).degrees > 4 && sun(.goldenHour).degrees < 12)
    #expect(sun(.afternoon).degrees > 15 && sun(.afternoon).degrees < 25)
    #expect(sun(.dusk).degrees < 0 && sun(.dusk).degrees > -6)
    #expect(sun(.night).degrees < -30)
    // The afternoon sun stands in the south-west, behind a rider heading north-east, as the world always lit it.
    #expect(sun(.afternoon).azimuth > .pi && sun(.afternoon).azimuth < 1.5 * .pi)
  }

  @Test func theDayCycleStartsEveryRideInDaylightWithAShortNight() {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    let director = AtmosphereDirector(clock: .cycle, weather: .clear, rideStart: start)
    #expect(director.atmosphere(at: start).hour == 14.5)
    #expect(director.atmosphere(at: start).daylight == 1)
    #expect(abs(WorldClock.cycleHour(elapsed: WorldClock.cycleSeconds) - 14.5) < 1e-9)
    // Night (sun 6° or more down) is about 11 minutes of the two hours; golden hour and dusk (sun 12° to -6°) far longer.
    var dark = 0, low = 0
    for second in stride(from: 0, to: Int(WorldClock.cycleSeconds), by: 10) {
      let degrees = SkyPosition.sun(hour: WorldClock.cycleHour(elapsed: Double(second)), dayOfYear: WorldClock.equinox).degrees
      if degrees < -6 { dark += 10 } else if degrees < 12 { low += 10 }
    }
    #expect(dark >= 600 && dark <= 720)
    #expect(low > 2 * dark)
    // The first hour of every ride is daylight, under an afternoon sun no higher than 36°.
    for minute in 0..<60 {
      let degrees = SkyPosition.sun(hour: WorldClock.cycleHour(elapsed: Double(minute) * 60), dayOfYear: WorldClock.equinox).degrees
      #expect(degrees > 10 && degrees < 36)
    }
  }

  @Test func realTimeFollowsTheClockInStandardTime() throws {
    let amsterdam = try #require(TimeZone(identifier: "Europe/Amsterdam"))
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = amsterdam
    // 14:00 summer time in July is 13:00 standard time.
    let july = try #require(calendar.date(from: DateComponents(year: 2026, month: 7, day: 1, hour: 14)))
    let time = WorldClock.realTime.hour(at: july, timeZone: amsterdam)
    #expect(abs(time.hour - 13) < 1e-6)
    #expect(time.dayOfYear == 182)
  }

  @Test func lightsComeOnAtDuskAndTheMoonTakesOverTheShadows() {
    let day = Atmosphere(hour: 12, dayOfYear: WorldClock.equinox, weather: .clear, wetness: 0)
    let golden = Atmosphere(hour: 17.2, dayOfYear: WorldClock.equinox, weather: .clear, wetness: 0)
    let night = Atmosphere(hour: 23, dayOfYear: WorldClock.equinox, weather: .clear, wetness: 0)
    #expect(day.lights == 0 && golden.lights == 0 && night.lights == 1)
    #expect(day.daylight == 1 && night.daylight == 0)
    #expect(!day.keyLight.isMoon && day.keyLight.strength > 0.9)
    #expect(night.keyLight.isMoon && night.keyLight.strength > 0.05 && night.keyLight.strength <= Atmosphere.moonlight)
    // Overcast dims the sun.
    let grey = Atmosphere(hour: 12, dayOfYear: WorldClock.equinox, weather: .overcast, wetness: 0)
    #expect(grey.keyLight.strength < 0.4)
  }

  @Test func theKeyLightFadesThroughZeroAtTheHandover() {
    var last = 1.0
    for step in 0...60 {
      let hour = 17.5 + Double(step) / 60
      let light = Atmosphere(hour: hour, dayOfYear: WorldClock.equinox, weather: .clear, wetness: 0).keyLight
      if !light.isMoon { #expect(light.strength <= last + 1e-9) }
      last = light.strength
    }
    let handover = Atmosphere(hour: 18.15, dayOfYear: WorldClock.equinox, weather: .clear, wetness: 0).keyLight
    #expect(handover.strength < 0.02)
  }

  @Test func forecastsBecomeSkies() {
    func hour(_ symbol: String, mm: Double = 0, wind: Double = 10) -> WeatherConditions {
      WeatherConditions(forecast: HourlyForecast(date: .now, temperatureC: 12, precipitationChance: 0.5, precipitationMM: mm,
                                                 windSpeedKph: wind, symbol: symbol, condition: ""))
    }
    #expect(hour("sun.max").clouds == WeatherConditions.clear.clouds)
    #expect(hour("cloud.sun").clouds == WeatherConditions.cloudy.clouds)
    #expect(hour("cloud").clouds == WeatherConditions.overcast.clouds)
    #expect(hour("cloud.fog").fog == 1)
    #expect(hour("cloud.drizzle", mm: 0.2).rain < 0.5)
    #expect(hour("cloud.heavyrain", mm: 4).rain > 0.9)
    #expect(hour("cloud.snow", mm: 1).rain > 0)
    #expect(abs(hour("sun.max", wind: 36).windSpeed - 10) < 1e-9)
    #expect(WorldWeather.today.conditions(forecast: nil) == .clear)
  }

  @Test func weatherEasesAndRoadsWetAndDry() {
    var state = WeatherState(.clear)
    #expect(state.wetness == 0)
    for _ in 0..<30 { state.step(toward: .rain, dt: 1) }
    #expect(state.now.rain > 0.7 && state.now.rain < 1)
    #expect(state.wetness > 0.2 && state.wetness < 1)
    for _ in 0..<60 { state.step(toward: .rain, dt: 1) }
    #expect(state.wetness == 1)
    for _ in 0..<120 { state.step(toward: .clear, dt: 1) }
    #expect(state.now.rain < 0.01)
    #expect(state.wetness > 0.7 && state.wetness < 1)
    for _ in 0..<600 { state.step(toward: .clear, dt: 1) }
    #expect(state.wetness == 0)
    #expect(WeatherState(.rain).wetness == 1)
  }

  @Test func theDirectorTakesTodaysForecastHour() {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let forecast = (-2...6).map { HourlyForecast(date: now.addingTimeInterval(Double($0) * 3600), temperatureC: 10,
                                                   precipitationChance: 0.9, precipitationMM: 3, windSpeedKph: 20,
                                                   symbol: $0 == 0 ? "cloud.rain" : "sun.max", condition: "") }
    let hour = AtmosphereDirector.hour(of: forecast, at: now.addingTimeInterval(600))
    #expect(hour?.symbol == "cloud.rain")
    #expect(AtmosphereDirector.hour(of: forecast, at: now.addingTimeInterval(-86_400)) == nil)
    let director = AtmosphereDirector(clock: .night, weather: .today, forecast: hour)
    let atmosphere = director.atmosphere(at: now)
    #expect(atmosphere.weather.rain > 0.9 && atmosphere.wetness == 1 && atmosphere.lights == 1)
  }
}
