// Ride/RideConditions.swift
// Zephyr
//
// A ride's time of day, weather and sound, as the rider set them in Settings or the ride's controls: kept between
// rides, changeable mid-ride, and never a change in resistance or speed.

import Foundation
import Observation
import ZephyrKit

@MainActor
@Observable
final class RideConditions {
    private(set) var clock: WorldClock
    private(set) var weather: WorldWeather
    /// 0 to 1, and muted on top of it.
    private(set) var volume: Double
    private(set) var isMuted: Bool
    @ObservationIgnored private var director: AtmosphereDirector
    @ObservationIgnored private let defaults: UserDefaults

    static let defaultClock = WorldClock.cycle
    static let defaultWeather = WorldWeather.clear
    static let defaultVolume = 0.7

    /// `forecast` is the hour of today's forecast nearest now, for Today's weather.
    init(forecast: HourlyForecast? = nil, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let clock = defaults.string(forKey: ZephyrPreferences.Key.worldClock).flatMap(WorldClock.init) ?? Self.defaultClock
        let weather = defaults.string(forKey: ZephyrPreferences.Key.worldWeather).flatMap(WorldWeather.init) ?? Self.defaultWeather
        self.clock = clock
        self.weather = weather
        volume = defaults.object(forKey: ZephyrPreferences.Key.rideVolume) as? Double ?? Self.defaultVolume
        isMuted = defaults.bool(forKey: ZephyrPreferences.Key.rideMuted)
        director = AtmosphereDirector(clock: clock, weather: weather, forecast: forecast)
    }

    var atmosphere: Atmosphere { director.atmosphere(at: .now) }
    /// What the speakers play at: nothing while muted.
    var loudness: Double { isMuted ? 0 : volume }

    func step(dt: Double) {
        director.step(dt: dt)
    }

    func setClock(_ clock: WorldClock) {
        self.clock = clock
        director.clock = clock
        defaults.set(clock.rawValue, forKey: ZephyrPreferences.Key.worldClock)
    }

    func setWeather(_ weather: WorldWeather) {
        self.weather = weather
        director.weather = weather
        defaults.set(weather.rawValue, forKey: ZephyrPreferences.Key.worldWeather)
    }

    func setVolume(_ volume: Double) {
        self.volume = min(1, max(0, volume))
        defaults.set(self.volume, forKey: ZephyrPreferences.Key.rideVolume)
    }

    func toggleMute() {
        isMuted.toggle()
        defaults.set(isMuted, forKey: ZephyrPreferences.Key.rideMuted)
    }
}
